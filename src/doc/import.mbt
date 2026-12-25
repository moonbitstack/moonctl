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
/// Convert a parsed OpenAPI 3.0/3.1 or Swagger 2.0 JSON document into `@api.Spec`.
/// Raises `@api.Refused::Syntax` when the document is not a valid OpenAPI/Swagger
/// root object (missing `openapi`/`swagger` or `paths`).
pub fn parse_openapi(doc : Json) -> @api.Spec raise @api.Refused {
  let root = match doc {
    Object(m) => m
    _ =>
      raise @api.Refused::Syntax(
        line=1,
        msg="OpenAPI document must be a JSON object",
      )
  }
  let is_v2 = obj_str(root, "swagger") != ""
  let is_v3 = obj_str(root, "openapi") != ""
  if is_v2 == false && is_v3 == false {
    raise @api.Refused::Syntax(
      line=1,
      msg="missing 'openapi' or 'swagger' version field",
    )
  }
  let paths_map = match obj_map(root, "paths") {
    Some(p) => p
    None =>
      raise @api.Refused::Syntax(
        line=1,
        msg="missing 'paths' object in OpenAPI document",
      )
  }

  let info : Array[(String, String)] = []
  let mut service = "api"
  match obj_map(root, "info") {
    Some(im) => {
      let title = obj_str(im, "title")
      if title != "" {
        service = @text.to_snake(title)
        info.push(("title", title))
      }
      let desc = obj_str(im, "description")
      if desc != "" {
        info.push(("desc", desc))
      }
      let ver = obj_str(im, "version")
      if ver != "" {
        info.push(("version", ver))
      }
    }
    None => ()
  }

  let types : Array[@api.TypeDef] = []
  let schemas_map : Map[String, Json]? = if is_v2 {
    obj_map(root, "definitions")
  } else {
    match obj_map(root, "components") {
      Some(comp) => obj_map(comp, "schemas")
      None => None
    }
  }
  match schemas_map {
    Some(sm) =>
      sm.each((name, def_json) => {
        match def_json {
          Object(dm) => {
            let fields : Array[@api.Field] = []
            let embeds : Array[String] = []
            parse_object_fields(dm, fields, embeds)
            types.push({ name, fields, embeds, })
          }
          _ => ()
        }
      })
    None => ()
  }

  let groups : Array[@api.Group] = []
  let group_by_name : Map[String, @api.Group] = Map([])
  for tag_json in obj_arr(root, "tags") {
    if tag_json is Object(tm) {
      let name = obj_str(tm, "name")
      if name != "" && group_by_name.get(name) is None {
        let g : @api.Group = {
          name,
          prefix: "",
          jwt: "",
          middleware: [],
          max_bytes: 0L,
          timeout: "",
          signature: false,
          extra: [],
        }
        groups.push(g)
        group_by_name[name] = g
      }
    }
  }

  let routes : Array[@api.Route] = []
  paths_map.each((raw_path, item_json) => {
    let item = match item_json {
      Object(m) => m
      _ => return
    }
    let path = api_path_of(raw_path)
    item.each((verb_raw, op_json) => {
      if is_http_verb(verb_raw) == false {
        return
      }
      let op = match op_json {
        Object(m) => m
        _ => return
      }
      let verb = verb_raw.to_upper()
      let summary = obj_str(op, "summary")
      let mut handler = obj_str(op, "operationId")
      if handler == "" {
        let p = @text.to_pascal(verb_raw + "_" + path.replace(old="/", new="_"))
        handler = if p.length() > 0 {
          p[0:1].to_owned().to_lower() + p[1:].to_owned()
        } else {
          verb_raw.to_lower()
        }
      }
      let mut group : @api.Group? = None
      let op_tags = obj_arr(op, "tags")
      if op_tags.length() > 0 && op_tags[0] is String(tname) && tname != "" {
        match group_by_name.get(tname) {
          Some(g) => group = Some(g)
          None => {
            let g : @api.Group = {
              name: tname,
              prefix: "",
              jwt: "",
              middleware: [],
              max_bytes: 0L,
              timeout: "",
              signature: false,
              extra: [],
            }
            groups.push(g)
            group_by_name[tname] = g
            group = Some(g)
          }
        }
      }

      // Extract request type from OpenAPI 3 requestBody or Swagger 2 body parameter.
      let mut req = ""
      match obj_map(op, "requestBody") {
        Some(rb) =>
          match obj_map(rb, "content") {
            Some(content) =>
              content.each((_ct, media_json) => {
                if req == "" && media_json is Object(mm) {
                  match obj_map(mm, "schema") {
                    Some(sm) => {
                      let r = obj_str(sm, "$ref")
                      if r != "" {
                        req = ref_name(r)
                      }
                    }
                    None => ()
                  }
                }
              })
            None => ()
          }
        None => ()
      }
      if req == "" {
        for p_json in obj_arr(op, "parameters") {
          if p_json is Object(pm) && obj_str(pm, "in") == "body" {
            match obj_map(pm, "schema") {
              Some(sm) => {
                let r = obj_str(sm, "$ref")
                if r != "" {
                  req = ref_name(r)
                }
              }
              None => ()
            }
          }
        }
      }

      // Extract response type and streaming flag from 200 / 201 / default response.
      let mut resp = ""
      let mut stream = false
      for p in obj_arr(op, "produces") {
        if p is String(ct) && ct == "text/event-stream" {
          stream = true
        }
      }
      match obj_map(op, "responses") {
        Some(resps) => {
          let chosen = match obj_map(resps, "200") {
            Some(r) => Some(r)
            None =>
              match obj_map(resps, "201") {
                Some(r) => Some(r)
                None => obj_map(resps, "default")
              }
          }
          match chosen {
            Some(rm) => {
              // Swagger 2.0 direct `schema`
              match obj_map(rm, "schema") {
                Some(sm) => {
                  let r = obj_str(sm, "$ref")
                  if r != "" {
                    resp = ref_name(r)
                  }
                }
                None => ()
              }
              // OpenAPI 3.x `content`
              match obj_map(rm, "content") {
                Some(content) =>
                  content.each((ct, media_json) => {
                    if ct == "text/event-stream" {
                      stream = true
                    }
                    if resp == "" && media_json is Object(mm) {
                      match obj_map(mm, "schema") {
                        Some(sm) => {
                          let r = obj_str(sm, "$ref")
                          if r != "" {
                            resp = ref_name(r)
                          }
                        }
                        None => ()
                      }
                    }
                  })
                None => ()
              }
            }
            None => ()
          }
        }
        None => ()
      }

      routes.push({ verb, path, handler, summary, req, resp, group, stream, })
    })
  })

  {
    service,
    routes,
    services: [{ name: service, routes, }],
    types,
    info,
    groups,
    imports: [],
  }
}

///|
/// Render a `@api.Spec` back into canonical `.api` source text.
pub fn spec_to_api(spec : @api.Spec) -> String {
  let out = StringBuilder()
  if spec.info.length() > 0 {
    out.write_string("info (\n")
    for kv in spec.info {
      out.write_string("  " + kv.0 + ": " + @text.quote(kv.1) + "\n")
    }
    out.write_string(")\n\n")
  }
  for t in spec.types {
    out.write_string("type " + t.name + " {\n")
    for emb in t.embeds {
      out.write_string("  " + emb + "\n")
    }
    for f in t.fields {
      out.write_string("  " + f.name + " " + f.type_)
      if f.tag != "" {
        out.write_string(" " + f.tag)
      }
      out.write_string("\n")
    }
    out.write_string("}\n\n")
  }
  if spec.routes.length() > 0 {
    out.write_string("service " + spec.service + " {\n")
    for r in spec.routes {
      if r.summary != "" {
        out.write_string("  @doc " + @text.quote(r.summary) + "\n")
      }
      out.write_string("  @handler " + r.handler + "\n")
      let mut line = "  " + r.verb.to_lower() + " " + r.path
      if r.req != "" {
        line = line + " (" + r.req + ")"
      }
      if r.resp != "" {
        if r.stream {
          line = line + " returns (stream " + r.resp + ")"
        } else {
          line = line + " returns (" + r.resp + ")"
        }
      }
      out.write_string(line + "\n")
    }
    out.write_string("}\n")
  }
  @api.format(out.to_string())
}

///|
/// Parse an OpenAPI 3.0/3.1 or Swagger 2.0 JSON or YAML string and return
/// canonical `.api` source text.
pub fn import_openapi(text : String) -> String raise @api.Refused {
  let trimmed = @text.trim(text)
  if trimmed == "" {
    raise @api.Refused::Syntax(line=1, msg="empty OpenAPI input")
  }
  let doc : Json = if trimmed[0] == '{' {
    @json.loads(trimmed) catch {
      _ => raise @api.Refused::Syntax(line=1, msg="invalid OpenAPI JSON")
    }
  } else {
    @moonyaml.loads(trimmed[:]) catch {
      _ => raise @api.Refused::Syntax(line=1, msg="invalid OpenAPI YAML")
    }
  }
  spec_to_api(parse_openapi(doc))
}
