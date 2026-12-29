// The plugin protocol, spoken the way goctl speaks it. goctl runs the plugin as
// `<bin> <args…>` and writes it one JSON object on stdin — `{Api, ApiFilePath,
// Style, Dir}`: the parsed spec, the file it came from, the `--style` template and
// the output directory. A plugin needs all four; the spec alone cannot tell it
// where to write or how to spell what it writes. The reply is a JSON list of
// `{path, content}` files on stdout, which mctl writes out. The wire shapes and
// their (de)serialisers live here, in pure all-backend code; only the subprocess
// spawn (in the `mctl` binary) is native.

///|
/// One file a plugin asks mctl to write: a destination `path` (relative to the
/// output directory) and its full `content`.
pub(all) struct GenFile {
  path : String
  content : String
}

///|
/// What a plugin is handed on stdin (← goctl's `plugin.Plugin`): the parsed spec
/// under `api`, the `.api` file it was read from, the `--style` naming template,
/// and the directory the generated tree goes under.
pub(all) struct Plugin {
  api : @api.Spec
  api_file_path : String
  style : String
  dir : String
}

///|
/// Split a plugin invocation into the program to run and the arguments to run it
/// with, the way goctl reads its `-plugin` value: the first whitespace-separated
/// word is the executable, the rest are its argv. A quoted word keeps its spaces.
pub fn plugin_argv(invocation : String) -> (String, Array[String]) {
  let toks = @api.tokens(invocation)
  if toks.length() == 0 {
    return ("", [])
  }
  let args : Array[String] = []
  for i = 1; i < toks.length(); i = i + 1 {
    args.push(toks[i])
  }
  (toks[0], args)
}

///|
/// A `Group` as JSON: the `@server` annotations under goctl's own key names, with
/// the group name under `name`.
fn group_to_json(g : @api.Group) -> Json {
  let extra : Array[Json] = []
  for kv in g.extra {
    let m : Map[String, Json] = Map([
      ("name", Json(kv.0)),
      ("value", Json(kv.1)),
    ])
    extra.push(Json(m))
  }
  let m : Map[String, Json] = Map([
    ("name", Json(g.name)),
    ("prefix", Json(g.prefix)),
    ("jwt", Json(g.jwt)),
    ("middleware", Json(g.middleware)),
    ("maxBytes", Json(g.max_bytes.to_double())),
    ("timeout", Json(g.timeout)),
    ("signature", Json(g.signature)),
    ("extra", Json(extra)),
  ])
  Json(m)
}

///|
/// Serialise a `Spec` into the plugin request JSON. The shape mirrors the `Spec`
/// itself — `service`, `routes` (`verb`/`path`/`handler`/`summary`, plus the
/// `group` the route was declared under), `types` (`name` plus `fields` of
/// `name`/`type`) and `groups` — so a plugin in any language parses it with an
/// ordinary JSON reader. `type_` is written as `type`, the name a caller expects.
pub fn spec_to_json(spec : @api.Spec) -> Json {
  let routes : Array[Json] = []
  for r in spec.routes {
    let m : Map[String, Json] = Map([
      ("verb", Json(r.verb)),
      ("path", Json(r.path)),
      ("handler", Json(r.handler)),
      ("summary", Json(r.summary)),
      ("req", Json(r.req)),
      ("resp", Json(r.resp)),
    ])
    // Only a streaming route carries the key, so the shape a plugin has always
    // been handed does not change for the routes that are not one.
    if r.stream {
      m["stream"] = Json::boolean(true)
    }
    match r.group {
      Some(g) => m["group"] = group_to_json(g)
      None => ()
    }
    routes.push(Json(m))
  }
  let types : Array[Json] = []
  for t in spec.types {
    let fields : Array[Json] = []
    for f in t.fields {
      let fm : Map[String, Json] = Map([
        ("name", Json(f.name)),
        ("type", Json(f.type_)),
        ("tag", Json(f.tag)),
      ])
      fields.push(Json(fm))
    }
    let tm : Map[String, Json] = Map([
      ("name", Json(t.name)),
      ("fields", Json(fields)),
      ("embeds", Json(t.embeds)),
    ])
    types.push(Json(tm))
  }
  let info : Array[Json] = []
  for kv in spec.info {
    let m : Map[String, Json] = Map([
      ("name", Json(kv.0)),
      ("value", Json(kv.1)),
    ])
    info.push(Json(m))
  }
  let groups : Array[Json] = []
  for g in spec.groups {
    groups.push(group_to_json(g))
  }
  let services : Array[Json] = []
  for s in spec.services {
    let paths : Array[Json] = []
    for r in s.routes {
      paths.push(Json(r.handler))
    }
    let m : Map[String, Json] = Map([
      ("name", Json(s.name)),
      ("handlers", Json(paths)),
    ])
    services.push(Json(m))
  }
  let doc : Map[String, Json] = Map([
    ("service", Json(spec.service)),
    ("routes", Json(routes)),
    ("services", Json(services)),
    ("types", Json(types)),
    ("info", Json(info)),
    ("groups", Json(groups)),
  ])
  Json(doc)
}

///|
/// The plugin request as a two-space-indented JSON string, ready to write to the
/// plugin's stdin: goctl's four keys — the spec under `Api`, plus the file it was
/// read from, the `--style` template and the output directory, which is everything
/// a plugin needs to decide where its output goes and what to call it.
pub fn plugin_request(
  spec : @api.Spec,
  api_file_path~ : String = "",
  style~ : String = "gozero",
  dir~ : String = "",
) -> String {
  let doc : Map[String, Json] = Map([
    ("Api", spec_to_json(spec)),
    ("ApiFilePath", Json(api_file_path)),
    ("Style", Json(style)),
    ("Dir", Json(dir)),
  ])
  @json.dumps(Json(doc), indent=2)
}

///|
/// Read the request a plugin was handed on stdin. Missing members degrade to empty
/// rather than raising, so a hand-written request still parses.
pub fn plugin_from_json(j : Json) -> Plugin {
  let m = match j {
    Object(m) => m
    _ => Map([])
  }
  {
    api: spec_from_json(j),
    api_file_path: json_str(m, "ApiFilePath"),
    style: match json_str(m, "Style") {
      "" => "gozero"
      s => s
    },
    dir: json_str(m, "Dir"),
  }
}

///|
/// A `Group` read back from the request JSON, or `None` when the member is absent
/// or is not an object.
fn group_from_json(j : Json?) -> @api.Group? {
  let m = match j {
    Some(Object(m)) => m
    _ => return None
  }
  let middleware : Array[String] = []
  match m.get("middleware") {
    Some(Array(a)) =>
      for it in a {
        match it {
          String(s) => middleware.push(s)
          _ => ()
        }
      }
    _ => ()
  }
  let extra : Array[(String, String)] = []
  match m.get("extra") {
    Some(Array(a)) =>
      for it in a {
        match it {
          Object(em) =>
            extra.push((json_str(em, "name"), json_str(em, "value")))
          _ => ()
        }
      }
    _ => ()
  }
  let max_bytes = match m.get("maxBytes") {
    Some(Number(n, ..)) => n.to_int64()
    Some(String(s)) =>
      match @api.to_i64(s) {
        Some(v) => v
        None => 0L
      }
    _ => 0L
  }
  let signature = match m.get("signature") {
    Some(True) => true
    _ => false
  }
  Some({
    name: json_str(m, "name"),
    prefix: json_str(m, "prefix"),
    jwt: json_str(m, "jwt"),
    middleware,
    max_bytes,
    timeout: json_str(m, "timeout"),
    signature,
    extra,
  })
}
