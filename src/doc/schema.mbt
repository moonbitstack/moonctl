///|
/// Target OpenAPI / Swagger document version. mctl emits every mainstream version
/// from one `.api` spec — the same shape moonapi's runtime emitter takes, so a
/// generated service and a hand-built moonapi app document the same way.
#derive(Eq)
pub(all) enum DocVersion {
  Swagger20
  OpenApi30
  OpenApi31
}

///|
pub extend DocVersion with Eq::{equal, not_equal}

///|
/// (root document key, version string) for a doc version.
fn doc_version_field(v : DocVersion) -> (String, String) {
  match v {
    Swagger20 => ("swagger", "2.0")
    OpenApi30 => ("openapi", "3.0.3")
    OpenApi31 => ("openapi", "3.1.0")
  }
}

///|
/// Rewrite an `.api` route path into OpenAPI form: a `:name` segment becomes
/// `{name}`, the notation both Swagger 2.0 and OpenAPI 3.x expect.
fn openapi_path(path : String) -> String {
  let mut out = "/"
  let segs = @text.path_segments(path)
  for i = 0; i < segs.length(); i = i + 1 {
    if i > 0 {
      out = out + "/"
    }
    let seg = segs[i]
    if seg.length() > 0 && seg[0] == ':' {
      out = out + "{" + seg[1:].to_owned() + "}"
    } else {
      out = out + seg
    }
  }
  out
}

///|
/// The top-level `", "` in a `Map[K, V]` type spelling, tracking `[` `]` depth so a
/// nested `Map[Int, Array[String]]` splits on its own comma, not an inner one.
/// Returns the index of the comma, or `-1` if there is none at depth 0.
fn top_comma(s : String) -> Int32 {
  let n = s.length()
  let mut depth = 0
  for i = 0; i < n; i = i + 1 {
    let c = s[i]
    if c == '[' {
      depth = depth + 1
    } else if c == ']' {
      depth = depth - 1
    } else if c == ',' && depth == 0 {
      return i
    }
  }
  -1
}

///|
/// The `$ref` prefix for a component schema: `#/definitions/` in Swagger 2.0,
/// `#/components/schemas/` in OpenAPI 3.x.
fn ref_prefix(v : DocVersion) -> String {
  match v {
    Swagger20 => "#/definitions/"
    _ => "#/components/schemas/"
  }
}

///|
/// The JSON Schema for a MoonBit-spelled field type. Scalars carry an OpenAPI
/// `format` where one applies (`int64`, `double`, …); `Array[T]` becomes an array
/// with typed `items`; `Map[K, V]` an object with typed `additionalProperties`; an
/// unrecognised name is treated as another `type` block and emitted as a `$ref`.
fn type_schema(type_ : String, v : DocVersion) -> Json {
  let t = @text.trim(type_)
  if @text.starts_with(t, "Array[") && t[t.length() - 1] == ']' {
    let inner = t[6:t.length() - 1].to_owned()
    let schema : Map[String, Json] = Map([
      ("type", Json("array")),
      ("items", type_schema(inner, v)),
    ])
    return Json(schema)
  }
  if @text.starts_with(t, "Map[") && t[t.length() - 1] == ']' {
    let body = t[4:t.length() - 1].to_owned()
    let comma = top_comma(body)
    let value = if comma >= 0 {
      @text.trim(body[comma + 1:].to_owned())
    } else {
      "String"
    }
    let schema : Map[String, Json] = Map([
      ("type", Json("object")),
      ("additionalProperties", type_schema(value, v)),
    ])
    return Json(schema)
  }
  match t {
    "String" => Json((Map([("type", Json("string"))]) : Map[String, Json]))
    "Bool" => Json((Map([("type", Json("boolean"))]) : Map[String, Json]))
    "Int32" | "UInt32" =>
      Json(
        (
          Map([("type", Json("integer")), ("format", Json("int32"))]) :
          Map[String, Json]),
      )
    "Int64" | "UInt64" =>
      Json(
        (
          Map([("type", Json("integer")), ("format", Json("int64"))]) :
          Map[String, Json]),
      )
    "Double" =>
      Json(
        (
          Map([("type", Json("number")), ("format", Json("double"))]) :
          Map[String, Json]),
      )
    "Float" =>
      Json(
        (
          Map([("type", Json("number")), ("format", Json("float"))]) :
          Map[String, Json]),
      )
    "Byte" | "Bytes" =>
      Json((Map([("type", Json("string"))]) : Map[String, Json]))
    _ => Json((Map([("$ref", Json(ref_prefix(v) + t))]) : Map[String, Json]))
  }
}

///|
/// An OpenAPI parameter object. Swagger 2.0 puts the type inline; OpenAPI 3.x nests
/// it under `schema` — the one structural difference between the two.
fn param_object(
  name : String,
  in_ : String,
  required : Bool,
  schema : Json,
  v : DocVersion,
) -> Json {
  let param : Map[String, Json] = Map([
    ("name", Json(name)),
    ("in", Json(in_)),
    ("required", Json(required)),
  ])
  match v {
    Swagger20 =>
      match schema {
        Object(m) =>
          for kv in m {
            param[kv.0] = kv.1
          }
        _ => param["type"] = Json("string")
      }
    _ => param["schema"] = schema
  }
  Json(param)
}

///|
/// A `:name` path parameter as an OpenAPI parameter object.
fn path_param(name : String, v : DocVersion) -> Json {
  param_object(
    name,
    "path",
    true,
    Json((Map([("type", Json("string"))]) : Map[String, Json])),
    v,
  )
}

///|
/// Where a non-body field appears in an OpenAPI operation.
fn bind_in(b : @api.Bind) -> String {
  match b {
    Query => "query"
    Path => "path"
    Header => "header"
    Body => "body"
  }
}

///|
/// The parameters a request type declares through its tags: a `form:` field is a
/// query parameter, a `path:` field a path parameter under the name its tag gives,
/// a `header:` field a header. A path parameter is always required; the others
/// follow the field's `optional`.
fn type_params(
  t : @api.TypeDef,
  types : Array[@api.TypeDef],
  v : DocVersion,
) -> Array[Json] {
  let out : Array[Json] = []
  for f in @api.flat_fields(t, types) {
    let b = f.bind()
    if b == Body {
      continue
    }
    out.push(
      param_object(
        f.json_name(),
        bind_in(b),
        b == Path || f.optional() == false,
        field_schema(f, v),
        v,
      ),
    )
  }
  out
}

///|
/// The parameters of a route: the ones its request type's tags declare, then a path
/// parameter for every `:name` segment the type did not already name.
fn route_params(
  r : @api.Route,
  types : Array[@api.TypeDef],
  v : DocVersion,
) -> Array[Json] {
  let out : Array[Json] = []
  let named : Array[String] = []
  match @api.find_type(types, r.req) {
    Some(t) => {
      for f in @api.flat_fields(t, types) {
        if f.bind() != Body {
          named.push(f.json_name())
        }
      }
      for p in type_params(t, types, v) {
        out.push(p)
      }
    }
    None => ()
  }
  for seg in @text.path_segments(r.path) {
    if seg.length() > 0 && seg[0] == ':' {
      let name = seg[1:].to_owned()
      if named.contains(name) == false {
        out.push(path_param(name, v))
      }
    }
  }
  out
}

///|
/// The JSON literal of a `default=` / `options=` value, typed by the field it
/// constrains: a number for a numeric field, a boolean for a `Bool`, a string
/// otherwise.
fn literal_json(type_ : String, raw : String) -> Json {
  match type_ {
    "Bool" => if raw == "true" { Json(true) } else { Json(false) }
    "Int32" | "Int64" | "UInt32" | "UInt64" | "Double" | "Float" =>
      @gen.number_json(raw)
    _ => Json(raw)
  }
}

///|
/// The schema of one field: its type, plus whatever its tag constrained — the
/// `default=`, the `options=` as an `enum`, and the `range=` as bounds. 3.1 spells
/// an exclusive bound as the number itself, 2.0 and 3.0 as a flag beside an
/// inclusive one.
fn field_schema(f : @api.Field, v : DocVersion) -> Json {
  let m = match type_schema(f.type_, v) {
    Object(m) => m
    other => return other
  }
  // A `$ref` may not be qualified by siblings, so a nested message carries nothing.
  if m.contains("$ref") {
    return Json(m)
  }
  match f.default_() {
    Some(d) => m["default"] = literal_json(f.type_, d)
    None => ()
  }
  let allowed = f.options()
  if allowed.length() > 0 {
    let vals : Array[Json] = []
    for one in allowed {
      vals.push(literal_json(f.type_, one))
    }
    m["enum"] = Json(vals)
  }
  match f.range() {
    Some(r) => {
      if r.lo != "" {
        let lo = literal_json(f.type_, r.lo)
        if r.lo_inc {
          m["minimum"] = lo
        } else {
          match v {
            OpenApi31 => m["exclusiveMinimum"] = lo
            _ => {
              m["minimum"] = lo
              m["exclusiveMinimum"] = Json(true)
            }
          }
        }
      }
      if r.hi != "" {
        let hi = literal_json(f.type_, r.hi)
        if r.hi_inc {
          m["maximum"] = hi
        } else {
          match v {
            OpenApi31 => m["exclusiveMaximum"] = hi
            _ => {
              m["maximum"] = hi
              m["exclusiveMaximum"] = Json(true)
            }
          }
        }
      }
    }
    None => ()
  }
  Json(m)
}
