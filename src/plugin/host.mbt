///|
/// Reconstruct a `Spec` from the request JSON — the reader a plugin written in
/// MoonBit uses on its stdin. The whole request (`{Api, ApiFilePath, Style, Dir}`)
/// and a bare spec are both accepted, so a plugin that wants nothing but the routes
/// need not unwrap the envelope. Missing or mistyped members degrade to empty
/// rather than raising, so a partial request still parses.
pub fn spec_from_json(j : Json) -> @api.Spec {
  let j = match j {
    Object(m) =>
      match m.get("Api") {
        Some(api) => api
        None => j
      }
    _ => j
  }
  let service = match j {
    Object(m) =>
      match m.get("service") {
        Some(String(s)) => s
        _ => "app"
      }
    _ => "app"
  }
  let routes : Array[@api.Route] = []
  let services : Array[@api.Service] = []
  let types : Array[@api.TypeDef] = []
  let info : Array[(String, String)] = []
  let groups : Array[@api.Group] = []
  match j {
    Object(m) => {
      match m.get("groups") {
        Some(Array(arr)) =>
          for item in arr {
            match group_from_json(Some(item)) {
              Some(g) => groups.push(g)
              None => ()
            }
          }
        _ => ()
      }
      match m.get("routes") {
        Some(Array(arr)) =>
          for item in arr {
            match item {
              Object(rm) =>
                routes.push({
                  verb: json_str(rm, "verb"),
                  path: json_str(rm, "path"),
                  handler: json_str(rm, "handler"),
                  summary: json_str(rm, "summary"),
                  req: json_str(rm, "req"),
                  resp: json_str(rm, "resp"),
                  group: group_from_json(rm.get("group")),
                  stream: match rm.get("stream") {
                    Some(True) => true
                    _ => false
                  },
                })
              _ => ()
            }
          }
        _ => ()
      }
      match m.get("services") {
        Some(Array(arr)) =>
          for item in arr {
            match item {
              Object(sm) => {
                let name = json_str(sm, "name")
                let mine : Array[@api.Route] = []
                match sm.get("handlers") {
                  Some(Array(hs)) =>
                    for h in hs {
                      match h {
                        String(handler) =>
                          for r in routes {
                            if r.handler == handler {
                              mine.push(r)
                            }
                          }
                        _ => ()
                      }
                    }
                  _ => ()
                }
                services.push({ name, routes: mine, })
              }
              _ => ()
            }
          }
        _ => ()
      }
      match m.get("types") {
        Some(Array(arr)) =>
          for item in arr {
            match item {
              Object(tm) => {
                let fields : Array[@api.Field] = []
                match tm.get("fields") {
                  Some(Array(fa)) =>
                    for f in fa {
                      match f {
                        Object(fm) =>
                          fields.push({
                            name: json_str(fm, "name"),
                            type_: json_str(fm, "type"),
                            tag: json_str(fm, "tag"),
                          })
                        _ => ()
                      }
                    }
                  _ => ()
                }
                let embeds : Array[String] = []
                match tm.get("embeds") {
                  Some(Array(ea)) =>
                    for e in ea {
                      match e {
                        String(s) => embeds.push(s)
                        _ => ()
                      }
                    }
                  _ => ()
                }
                types.push({ name: json_str(tm, "name"), fields, embeds, })
              }
              _ => ()
            }
          }
        _ => ()
      }
      match m.get("info") {
        Some(Array(arr)) =>
          for item in arr {
            match item {
              Object(im) =>
                info.push((json_str(im, "name"), json_str(im, "value")))
              _ => ()
            }
          }
        _ => ()
      }
    }
    _ => ()
  }
  // A plugin is handed a spec whose imports have already been merged in, so the
  // request carries no import list to read back.
  // A plugin request written before `services` existed carries only the flattened
  // routes: they are one service, named as the request says.
  if services.length() == 0 {
    services.push({ name: service, routes, })
  }
  { service, routes, services, types, info, groups, imports: [], }
}

///|
/// Read a string member of a JSON object, or `""` if absent or non-string.
fn json_str(m : Map[String, Json], key : String) -> String {
  match m.get(key) {
    Some(String(s)) => s
    _ => ""
  }
}

///|
/// Parse a plugin's stdout into the files to write. Two shapes are accepted: a bare
/// array `[{path, content}, …]`, or an object `{"files": [ … ]}` (goctl-style
/// envelope). An element missing `path` or `content` is skipped. The list preserves
/// the plugin's order.
pub fn parse_gen_files(j : Json) -> Array[GenFile] {
  let out : Array[GenFile] = []
  let arr = match j {
    Array(a) => a
    Object(m) =>
      match m.get("files") {
        Some(Array(a)) => a
        _ => []
      }
    _ => []
  }
  for item in arr {
    match item {
      Object(fm) => {
        let path = json_str(fm, "path")
        let content = json_str(fm, "content")
        if path != "" {
          out.push({ path, content, })
        }
      }
      _ => ()
    }
  }
  out
}

///|
/// Serialise a list of generated files into the plugin-reply JSON — the writer a
/// MoonBit plugin uses on its stdout. Emits the `{"files": [...]}` envelope.
pub fn gen_files_to_json(files : Array[GenFile]) -> Json {
  let arr : Array[Json] = []
  for f in files {
    let m : Map[String, Json] = Map([
      ("path", Json(f.path)),
      ("content", Json(f.content)),
    ])
    arr.push(Json(m))
  }
  let doc : Map[String, Json] = Map([("files", Json(arr))])
  Json(doc)
}

///|
/// Whether a path a plugin supplies lands inside the directory mctl writes to. A
/// plugin runs as its own process and its reply is arbitrary text, so the one thing
/// mctl must not do is believe it: `../../.ssh/authorized_keys`, `/etc/passwd` and
/// `C:/Windows/system32/…` are all accepted by a naive writer, and all three write
/// where a code generator has no business writing. Only a relative path with no `..`
/// segment is allowed; a path with one is refused and named in the run's report.
pub fn safe_path(path : String) -> Bool {
  let p = @text.trim(path)
  if p == "" {
    return false
  }
  let parsed = @globpath.FsPath::parse(p, flavor=@globpath.Flavor::Windows) catch {
    _ => return false
  }
  if parsed.is_abs() || parsed.root() != @globpath.Root::None {
    return false
  }
  for seg in parsed.segments() {
    if seg == ".." {
      return false
    }
  }
  try {
    let _ = @globpath.jail_resolve(".", p, flavor=@globpath.Flavor::Windows)
    true
  } catch {
    _ => false
  }
}

///|
/// What a plugin run will actually write: the files whose path is safe, and a note
/// per file that was refused or superseded. A later file for a path an earlier one
/// already claimed is refused rather than silently overwriting it — a plugin that
/// emits the same file twice has a bug, and the report should say so rather than
/// leave a coin-flip in the output.
pub fn plugin_plan(files : Array[GenFile]) -> (Array[GenFile], Array[String]) {
  let kept : Array[GenFile] = []
  let refused : Array[String] = []
  let seen : Map[String, Bool] = Map([])
  for f in files {
    if safe_path(f.path) == false {
      refused.push(
        "refused " +
        f.path +
        ": a plugin may only write inside the output directory",
      )
      continue
    }
    if seen.contains(f.path) {
      refused.push("refused " + f.path + ": the plugin wrote it twice")
      continue
    }
    seen[f.path] = true
    kept.push(f)
  }
  (kept, refused)
}
