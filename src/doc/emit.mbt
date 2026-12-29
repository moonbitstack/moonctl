///|
/// Whether a request type has anything left for the body once its `path:`, `form:`
/// and `header:` fields have gone to the parameters. A type the spec never declared
/// counts as a body, since nothing here can say otherwise.
fn has_body(t : @api.TypeDef?, types : Array[@api.TypeDef]) -> Bool {
  match t {
    None => true
    Some(td) => {
      for f in @api.flat_fields(td, types) {
        if f.bind() == Body {
          return true
        }
      }
      false
    }
  }
}

///|
/// The component schema of a `type` block: an object of its body-bound properties,
/// keyed by wire name, listing the ones no tag marked `optional` as `required`. A
/// block that inlined others is their `allOf` — the shape an embedded Go struct
/// serialises to. `path:`, `form:` and `header:` fields are not in the body, so they
/// are documented as parameters instead of properties.
fn component_schema(t : @api.TypeDef, v : DocVersion) -> Json {
  let props : Map[String, Json] = Map([])
  let required : Array[Json] = []
  for f in t.fields {
    if f.bind() != Body {
      continue
    }
    props[f.json_name()] = field_schema(f, v)
    if f.optional() == false {
      required.push(Json(f.json_name()))
    }
  }
  let own : Map[String, Json] = Map([
    ("type", Json("object")),
    ("properties", Json(props)),
  ])
  if required.length() > 0 {
    own["required"] = Json(required)
  }
  if t.embeds.length() == 0 {
    return Json(own)
  }
  let all : Array[Json] = []
  for name in t.embeds {
    all.push(
      Json((Map([("$ref", Json(ref_prefix(v) + name))]) : Map[String, Json])),
    )
  }
  if props.length() > 0 {
    all.push(Json(own))
  }
  Json((Map([("allOf", Json(all))]) : Map[String, Json]))
}

///|
/// The value of an `info(...)` member (← goctl's `info` block), or `None` if the
/// spec declared no such key.
fn info_get(spec : @api.Spec, key : String) -> String? {
  for kv in spec.info {
    if kv.0 == key {
      return Some(kv.1)
    }
  }
  None
}

///|
/// Build the OpenAPI / Swagger document for `spec` as a `Json` value. Routes fold
/// into `paths` → HTTP method → operation (with `operationId`, any `:name` path
/// parameters, and a 200 response); every `type` block becomes a component schema
/// (`definitions` in 2.0, `components/schemas` in 3.x). `version` selects the
/// document dialect; `title`/`api_version` fill the `info` block.
pub fn openapi_document(
  spec : @api.Spec,
  version~ : DocVersion = OpenApi31,
  title~ : String = "",
  api_version~ : String = "0.1.0",
) -> Json {
  let doc_title = if title != "" {
    title
  } else {
    match info_get(spec, "title") {
      Some(t) => t
      None => spec.service
    }
  }
  let paths : Map[String, Json] = Map([])
  for r in spec.routes {
    let op : Map[String, Json] = Map([("operationId", Json(r.handler))])
    if r.summary != "" {
      op["summary"] = Json(r.summary)
    }
    // A route's `@server` group is its OpenAPI tag — the same grouping goctl gives
    // handlers, and what a doc UI sections the operations by.
    match r.group {
      Some(g) => if g.name != "" { op["tags"] = Json([Json(g.name)]) }
      None => ()
    }
    let params = route_params(r, spec.types, version)
    // A modern route's `(Req)` becomes a typed request body (a 2.0 `in: body`
    // parameter / a 3.x `requestBody`); its `returns (Resp)` types the 200 response.
    // A request type whose fields all bind somewhere else — a query-only filter —
    // has no body to document.
    if r.req != "" && has_body(@api.find_type(spec.types, r.req), spec.types) {
      let schema : Map[String, Json] = Map([
        ("$ref", Json(ref_prefix(version) + r.req)),
      ])
      match version {
        Swagger20 =>
          params.push(
            Json(
              (
                Map([
                  ("in", Json("body")),
                  ("name", Json("body")),
                  ("required", Json(true)),
                  ("schema", Json(schema)),
                ]) : Map[String, Json]),
            ),
          )
        _ => {
          let media : Map[String, Json] = Map([("schema", Json(schema))])
          op["requestBody"] = Json(
            (
              Map([
                ("required", Json(true)),
                (
                  "content",
                  Json(
                    (
                      Map([("application/json", Json(media))]) :
                      Map[String, Json]),
                  ),
                ),
              ]) : Map[String, Json]),
          )
        }
      }
    }
    if params.length() > 0 {
      op["parameters"] = Json(params)
    }
    // A streaming route answers a `text/event-stream`, one event per frame, so the
    // document says so rather than calling the reply a JSON body.
    let media_type = if r.stream {
      "text/event-stream"
    } else {
      "application/json"
    }
    let ok : Map[String, Json] = Map([
      ("description", Json(if r.stream { "One event per frame" } else { "OK" })),
    ])
    if r.resp != "" {
      let schema : Map[String, Json] = Map([
        ("$ref", Json(ref_prefix(version) + r.resp)),
      ])
      match version {
        Swagger20 => ok["schema"] = Json(schema)
        _ => {
          let media : Map[String, Json] = Map([("schema", Json(schema))])
          ok["content"] = Json(
            (Map([(media_type, Json(media))]) : Map[String, Json]),
          )
        }
      }
    }
    if r.stream {
      match version {
        Swagger20 => op["produces"] = Json([Json("text/event-stream")])
        _ => ()
      }
    }
    op["responses"] = Json((Map([("200", Json(ok))]) : Map[String, Json]))
    let key = openapi_path(r.path)
    let item = match paths.get(key) {
      Some(Object(m)) => m
      _ => Map([])
    }
    item[r.verb.to_lower()] = Json(op)
    paths[key] = Json(item)
  }
  let defs : Map[String, Json] = Map([])
  for t in spec.types {
    defs[t.name] = component_schema(t, version)
  }
  let doc_version = match info_get(spec, "version") {
    Some(v) => v
    None => api_version
  }
  let info : Map[String, Json] = Map([
    ("title", Json(doc_title)),
    ("version", Json(doc_version)),
  ])
  match info_get(spec, "desc") {
    Some(d) => info["description"] = Json(d)
    None =>
      match info_get(spec, "description") {
        Some(d) => info["description"] = Json(d)
        None => ()
      }
  }
  let (root_key, version_str) = doc_version_field(version)
  let doc : Map[String, Json] = Map([
    (root_key, Json(version_str)),
    ("info", Json(info)),
    ("paths", Json(paths)),
  ])
  let tags : Array[Json] = []
  for g in spec.groups {
    if g.name != "" {
      tags.push(Json((Map([("name", Json(g.name))]) : Map[String, Json])))
    }
  }
  if tags.length() > 0 {
    doc["tags"] = Json(tags)
  }
  if not_empty(defs) {
    match version {
      Swagger20 => doc["definitions"] = Json(defs)
      _ =>
        doc["components"] = Json(
          (Map([("schemas", Json(defs))]) : Map[String, Json]),
        )
    }
  }
  Json(doc)
}

///|
/// Whether a `Map` has any entries. (`Map::is_empty` needs `Eq` on the value; a
/// direct length check does not.)
fn not_empty(m : Map[String, Json]) -> Bool {
  m.length() > 0
}

///|
/// Generate an OpenAPI / Swagger document from `spec`, stringified with two-space
/// indentation. `version` picks the dialect (Swagger 2.0 / OpenAPI 3.0 / 3.1).
pub fn generate_doc(
  spec : @api.Spec,
  version~ : DocVersion = OpenApi31,
  title~ : String = "",
  api_version~ : String = "0.1.0",
) -> String {
  @json.dumps(openapi_document(spec, version~, title~, api_version~), indent=2)
}

///|
/// A self-contained Swagger UI page for the document served at `spec_url`. The
/// same stub moonapi ships, so a generated service and a live app render alike.
pub fn swagger_ui_stub(
  spec_url~ : String = "/openapi.json",
  title~ : String = "API Docs",
) -> String {
  "<!doctype html>\n<html lang=\"en\">\n<head>\n<meta charset=\"utf-8\">\n<title>" +
  title +
  "</title>\n<link rel=\"stylesheet\" href=\"https://unpkg.com/swagger-ui-dist/swagger-ui.css\">\n</head>\n<body>\n<div id=\"swagger-ui\"></div>\n<script src=\"https://unpkg.com/swagger-ui-dist/swagger-ui-bundle.js\"></script>\n<script>\nwindow.onload = () => { window.ui = SwaggerUIBundle({ url: \"" +
  spec_url +
  "\", dom_id: \"#swagger-ui\" }); };\n</script>\n</body>\n</html>\n"
}
