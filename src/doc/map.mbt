// Reverse import: OpenAPI 3.0 / 3.1 and Swagger 2.0 JSON or YAML documents
// into a `@api.Spec` and canonical `.api` text.

///|
fn obj_str(m : Map[String, Json], key : String) -> String {
  match m.get(key) {
    Some(String(s)) => s
    _ => ""
  }
}

///|
fn obj_map(m : Map[String, Json], key : String) -> Map[String, Json]? {
  match m.get(key) {
    Some(Object(inner)) => Some(inner)
    _ => None
  }
}

///|
fn obj_arr(m : Map[String, Json], key : String) -> Array[Json] {
  match m.get(key) {
    Some(Array(a)) => a
    _ => []
  }
}

///|
/// Convert an OpenAPI path (`/users/{id}`) into `.api` notation (`/users/:id`).
fn api_path_of(path : String) -> String {
  let segs = @text.path_segments(path)
  if segs.length() == 0 {
    return "/"
  }
  let mut out = ""
  for seg in segs {
    out = out + "/"
    if seg.length() >= 3 && seg[0] == '{' && seg[seg.length() - 1] == '}' {
      out = out + ":" + seg[1:seg.length() - 1].to_owned()
    } else {
      out = out + seg
    }
  }
  out
}

///|
/// Extract the type name from a `$ref` like `#/components/schemas/User` or
/// `#/definitions/User`.
fn ref_name(ref_str : String) -> String {
  let mut last = -1
  for i = 0; i < ref_str.length(); i = i + 1 {
    if ref_str[i] == '/' {
      last = i
    }
  }
  if last >= 0 && last + 1 < ref_str.length() {
    ref_str[last + 1:].to_owned()
  } else {
    ref_str
  }
}

///|
/// Map a JSON Schema object back to a MoonBit / `.api` type spelling.
fn mbt_type_of_schema(schema : Json) -> String {
  match schema {
    Object(m) => {
      let r = obj_str(m, "$ref")
      if r != "" {
        return ref_name(r)
      }
      let kind = obj_str(m, "type")
      let fmt = obj_str(m, "format")
      match kind {
        "string" => "String"
        "boolean" => "Bool"
        "integer" => if fmt == "int64" { "Int64" } else { "Int32" }
        "number" => if fmt == "float" { "Float" } else { "Double" }
        "array" =>
          match m.get("items") {
            Some(items) => "Array[" + mbt_type_of_schema(items) + "]"
            None => "Array[String]"
          }
        "object" =>
          match m.get("additionalProperties") {
            Some(Object(_) as val_schema) =>
              "Map[String, " + mbt_type_of_schema(val_schema) + "]"
            _ => "Map[String, String]"
          }
        _ => "String"
      }
    }
    _ => "String"
  }
}

///|
/// Format a JSON scalar literal for a struct tag modifier (`default=`/`options=`).
fn json_scalar(v : Json) -> String {
  match v {
    String(s) => s
    True => "true"
    False => "false"
    Number(n, repr~) =>
      match repr {
        Some(r) => r
        None => n.to_string()
      }
    _ => ""
  }
}

///|
/// Build a goctl-style backtick field tag from OpenAPI property schema metadata.
fn field_tag(
  wire_name : String,
  bind_key : String,
  required : Bool,
  schema : Map[String, Json],
) -> String {
  let parts : Array[String] = [wire_name]
  if required == false {
    parts.push("optional")
  }
  match schema.get("default") {
    Some(d) => {
      let s = json_scalar(d)
      if s != "" {
        parts.push("default=" + s)
      }
    }
    None => ()
  }
  let enums = obj_arr(schema, "enum")
  if enums.length() > 0 {
    let vals : Array[String] = []
    for item in enums {
      let s = json_scalar(item)
      if s != "" {
        vals.push(s)
      }
    }
    if vals.length() > 0 {
      parts.push("options=" + vals.join("|"))
    }
  }
  "`" + bind_key + ":\"" + parts.join(",") + "\"`"
}

///|
fn parse_object_fields(
  m : Map[String, Json],
  fields : Array[@api.Field],
  embeds : Array[String],
) -> Unit {
  let all_of = obj_arr(m, "allOf")
  if all_of.length() > 0 {
    for sub in all_of {
      match sub {
        Object(sm) => {
          let r = obj_str(sm, "$ref")
          if r != "" {
            embeds.push(ref_name(r))
          } else {
            parse_object_fields(sm, fields, embeds)
          }
        }
        _ => ()
      }
    }
    return
  }
  let req_set : Array[String] = []
  for r in obj_arr(m, "required") {
    if r is String(name) {
      req_set.push(name)
    }
  }
  match obj_map(m, "properties") {
    Some(props) =>
      props.each((wire, prop_json) => {
        let prop_map = match prop_json {
          Object(pm) => pm
          _ => Map([])
        }
        let required = req_set.contains(wire)
        let type_ = mbt_type_of_schema(prop_json)
        let tag = field_tag(wire, "json", required, prop_map)
        fields.push({ name: @text.to_pascal(wire), type_, tag, })
      })
    None => ()
  }
}

///|
fn is_http_verb(s : String) -> Bool {
  match s.to_lower() {
    "get" | "post" | "put" | "delete" | "patch" | "head" | "options" => true
    _ => false
  }
}

///|
/// Resolve a JSON Schema `$ref` pointer with cycle detection so recursive
/// OpenAPI 3.1 graphs terminate safely instead of recursing forever.
pub fn resolve_ref_safe(
  ref_str : String,
  schemas : Map[String, Json],
  visited : Array[String],
) -> Json? {
  let name = ref_name(ref_str)
  if name == "" || visited.contains(name) {
    return None
  }
  visited.push(name)
  schemas.get(name)
}

///|
/// Extract `components.securitySchemes` names and types from an OpenAPI 3.x doc.
pub fn extract_security_schemes(doc : Json) -> Array[(String, String)] {
  let out : Array[(String, String)] = []
  match doc {
    Object(root) =>
      match obj_map(root, "components") {
        Some(comps) =>
          match obj_map(comps, "securitySchemes") {
            Some(schemes) =>
              schemes.each(fn(name, def) {
                match def {
                  Object(m) => {
                    let kind = obj_str(m, "type")
                    out.push((name, if kind == "" { "http" } else { kind }))
                  }
                  _ => ()
                }
              })
            None => ()
          }
        None => ()
      }
    _ => ()
  }
  out
}

///|
/// Map an OpenAPI 3.1 `oneOf` or `allOf` composition schema to a MoonBit type
/// spelling (returns the first resolvable branch or `"Json"` when ambiguous).
pub fn compose_schema_type(schema : Json) -> String {
  match schema {
    Object(m) => {
      let one_of = obj_arr(m, "oneOf")
      if one_of.length() > 0 {
        return mbt_type_of_schema(one_of[0])
      }
      let all_of = obj_arr(m, "allOf")
      if all_of.length() > 0 {
        return mbt_type_of_schema(all_of[0])
      }
      mbt_type_of_schema(schema)
    }
    _ => "Json"
  }
}
