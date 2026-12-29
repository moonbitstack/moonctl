///|
/// Check a parsed spec: the routes, the types and the places one names the other.
/// Findings come in spec order — routes first, then types — so a report reads the
/// way the file does.
pub fn validate(spec : Spec) -> Array[Diagnostic] {
  let out : Array[Diagnostic] = []
  let types = spec.types
  // routes: one handler per name, one handler per verb + path
  let handlers : Map[String, Bool] = Map([])
  let paths : Map[String, Bool] = Map([])
  for r in spec.routes {
    let at = r.verb + " " + r.path
    if handlers.contains(r.handler) {
      out.push(
        finding(
          Error,
          "duplicate-handler",
          at,
          "handler \"" + r.handler + "\" is declared by more than one route",
        ),
      )
    }
    handlers[r.handler] = true
    let key = r.verb + " " + r.path
    if paths.contains(key) {
      out.push(
        finding(
          Error,
          "duplicate-route",
          at,
          "the same verb and path is declared twice",
        ),
      )
    }
    paths[key] = true
    if is_keyword(r.handler) {
      out.push(
        finding(
          Error,
          "reserved-handler",
          at,
          "\"" +
          r.handler +
          "\" is a MoonBit keyword, so the generated function cannot carry it",
        ),
      )
    }
    if r.req != "" && declares(types, r.req) == false {
      out.push(
        finding(
          Error,
          "unknown-type",
          at,
          "request type \"" + r.req + "\" is not declared",
        ),
      )
    }
    if r.resp != "" && declares(types, r.resp) == false {
      out.push(
        finding(
          Error,
          "unknown-type",
          at,
          "response type \"" + r.resp + "\" is not declared",
        ),
      )
    }
    let fields = request_fields(spec, r)
    for param in path_params(r.path) {
      let mut bound = false
      for f in fields {
        if f.json_name() == param || f.mbt_name() == param {
          bound = true
        }
      }
      if r.req != "" && declares(types, r.req) && bound == false {
        out.push(
          finding(
            Warning,
            "path-param",
            at,
            "`:" +
            param +
            "` has no field named \"" +
            param +
            "\" in " +
            r.req +
            ", so nothing fills it",
          ),
        )
      }
    }
  }
  if spec.service != "" && spec.routes.length() == 0 {
    out.push(
      finding(
        Warning,
        "empty-service",
        "service " + spec.service,
        "the service declares no route",
      ),
    )
  }
  let used_groups : Map[String, Bool] = Map([])
  for r in spec.routes {
    match r.group {
      Some(g) => used_groups[g.name] = true
      None => ()
    }
  }
  for g in spec.groups {
    if used_groups.contains(g.name) == false {
      out.push(
        finding(
          Warning,
          "unused-group",
          "@server(" + g.name + ")",
          "the group annotates no route",
        ),
      )
    }
  }
  // types: one declaration per name, one field per name, every reference declared
  let declared : Map[String, Bool] = Map([])
  for t in types {
    if declared.contains(t.name) {
      out.push(
        finding(
          Error,
          "duplicate-type",
          "type " + t.name,
          "\"" + t.name + "\" is declared more than once",
        ),
      )
    }
    declared[t.name] = true
  }
  for t in types {
    // A bare `Base` line inlines another block: it names that block the same way a
    // field type does, so an undeclared embed is the same `unknown-type` finding.
    for e in t.embeds {
      if declared.contains(e) == false {
        out.push(
          finding(
            Error,
            "unknown-type",
            "type " + t.name,
            "embedded type \"" + e + "\" is not declared",
          ),
        )
      }
    }
    let fields = flat_fields(t, types)
    if fields.length() == 0 {
      out.push(
        finding(
          Warning,
          "empty-type",
          "type " + t.name,
          "the block declares no field",
        ),
      )
    }
    let names : Map[String, Bool] = Map([])
    for f in fields {
      let at = "type " + t.name + "." + f.name
      if names.contains(f.name) {
        out.push(
          finding(
            Error,
            "duplicate-field",
            at,
            "the field is declared twice in the same block",
          ),
        )
      }
      names[f.name] = true
      let refs : Array[String] = []
      collect_refs(f.type_, refs)
      for r in refs {
        if declared.contains(r) == false {
          out.push(
            finding(
              Error,
              "unknown-type",
              at,
              "field type \"" + r + "\" is not declared",
            ),
          )
        }
      }
    }
  }
  for t in types {
    let mut used = false
    for r in spec.routes {
      if r.req == t.name || r.resp == t.name {
        used = true
      }
    }
    for other in types {
      if other.name == t.name {
        continue
      }
      for e in other.embeds {
        if e == t.name {
          used = true
        }
      }
      for f in flat_fields(other, types) {
        let refs : Array[String] = []
        collect_refs(f.type_, refs)
        for r in refs {
          if r == t.name {
            used = true
          }
        }
      }
    }
    if used == false {
      out.push(
        finding(
          Warning,
          "unused-type",
          "type " + t.name,
          "no route and no other type refers to it",
        ),
      )
    }
  }
  out
}

///|
/// Validate a spec given as source. A spec the parser cannot read is reported as
/// the one finding it is — `syntax`, naming the line — rather than raising, so a
/// caller checks a file the same way whether it is broken or merely wrong.
pub fn validate_source(source : String) -> Array[Diagnostic] {
  let spec = parse(source) catch {
    Syntax(line~, msg~) =>
      return [finding(Error, "syntax", "line " + line.to_string(), msg)]
    Missing(file~, path~) =>
      return [
        finding(Error, "import", file, "cannot read import \"" + path + "\""),
      ]
  }
  validate(spec)
}

///|
/// Validate one file of a spec together with everything it imports, `files` being
/// every source the walk has read keyed by the path it was read from. Without this a
/// spec that embeds a type from another file is told that the type does not exist —
/// true of the file on its own, false of the spec it belongs to.
pub fn validate_files(
  source : String,
  files : Map[String, String],
  from~ : String = "",
) -> Array[Diagnostic] {
  let spec = parse_all(source, files, from~) catch {
    Syntax(line~, msg~) =>
      return [finding(Error, "syntax", "line " + line.to_string(), msg)]
    Missing(file~, path~) =>
      return [
        finding(Error, "import", file, "cannot read import \"" + path + "\""),
      ]
  }
  validate(spec)
}
