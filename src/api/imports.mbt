// Multi-file specs. goctl lets a `.api` pull in others — `import "user.api"`, or a
// grouped `import ( … )` — and every path is relative to the file that wrote it, so
// resolving one takes both. Reading files is not this package's job (it stays pure
// and all-backend), so the split is: `deps` tells a caller which files a source
// needs, and `parse_all` merges the sources it collected into one `Spec` — imports
// first, in the order they were declared.

///|
/// An `import` path resolved against the file that declared it: taken relative to
/// that file's directory, with `.`/`..` folded away. An already-absolute path is
/// left where it points.
pub fn resolve_import(from : String, path : String) -> String {
  let target = @globpath.FsPath::parse(path, flavor=@globpath.Flavor::Windows) catch {
    _ => return path
  }
  if target.is_abs() {
    return target.normalize().to_posix_string()
  }
  let base = if from == "" {
    None
  } else {
    let parsed = @globpath.FsPath::parse(from, flavor=@globpath.Flavor::Windows) catch {
      _ => return target.normalize().to_posix_string()
    }
    parsed.parent()
  }
  match base {
    Some(dir) => dir.join(target).normalize().to_posix_string()
    None => target.normalize().to_posix_string()
  }
}

///|
/// The files `source` imports, each resolved against `from` — the path `source`
/// itself was read from. A caller that can read files walks a multi-file spec with
/// this: read a file, follow its `deps`, and hand everything it collected to
/// `parse_all`.
pub fn deps(source : String, from~ : String = "") -> Array[String] {
  let out : Array[String] = []
  for raw in parse_lenient(source).imports {
    out.push(resolve_import(from, raw))
  }
  out
}

///|
/// One file of the import graph, scanned.
priv struct Scan {
  path : String
  spec : Spec
  issues : Array[(Int32, String)]
}

///|
/// Scan `source` and everything it imports, depth-first and each file once, so an
/// imported file lands in `out` before the file that imported it.
fn walk(
  path : String,
  source : String,
  files : Map[String, String],
  seen : Map[String, Bool],
  out : Array[Scan],
) -> Unit raise Refused {
  seen[path] = true
  let (spec, issues) = read(source)
  for raw in spec.imports {
    let next = resolve_import(path, raw)
    if seen.contains(next) {
      continue
    }
    match files.get(next) {
      Some(src) => walk(next, src, files, seen, out)
      None => raise Missing(file=path, path=raw)
    }
  }
  out.push({ path, spec, issues, })
}

///|
/// Parse `source` — the spec at `from` — together with everything it imports, taken
/// from `files` (a map from resolved path to source, the shape `deps` resolves to).
/// What the imports describe is merged in first, in the order they were declared,
/// then the importing file's own: types, routes and `@server` groups all end up in
/// one `Spec`. A file is scanned once however many times it is imported, so a cycle
/// terminates.
///
/// The service name is the one the importing file declares, or else the last one its
/// imports declared, so a spec that does nothing but import still takes the name
/// from what it imported.
///
/// An `import` naming a file that is not in `files` raises `Missing`; a file that
/// does not parse raises its first complaint the way `parse` does, with the file it
/// came from named alongside the line.
pub fn parse_all(
  source : String,
  files : Map[String, String],
  from~ : String = "",
) -> Spec raise Refused {
  let units : Array[Scan] = []
  walk(from, source, files, Map([]), units)
  for u in units {
    if u.issues.length() > 0 {
      let mut first = u.issues[0]
      for it in u.issues {
        if it.0 < first.0 {
          first = it
        }
      }
      let msg = if u.path == from { first.1 } else { u.path + ": " + first.1 }
      raise Syntax(line=first.0, msg~)
    }
  }
  let mut service = "app"
  let routes : Array[Route] = []
  let services : Array[Service] = []
  let types : Array[TypeDef] = []
  let info : Array[(String, String)] = []
  let groups : Array[Group] = []
  let imports : Array[String] = []
  for u in units {
    if u.spec.service != "app" {
      service = u.spec.service
    }
    for r in u.spec.routes {
      routes.push(r)
    }
    // A file may name a service another file already named: the two blocks are one
    // service, so its routes gather under the entry that is already there.
    for s in u.spec.services {
      let entry = service_entry(services, s.name)
      for r in s.routes {
        entry.routes.push(r)
      }
    }
    for t in u.spec.types {
      types.push(t)
    }
    for kv in u.spec.info {
      info.push(kv)
    }
    for g in u.spec.groups {
      groups.push(g)
    }
    if u.path != from {
      imports.push(u.path)
    }
  }
  { service, routes, services, types, info, groups, imports, }
}

///|
/// The `service` block called `name`, adding one when this is the first block to
/// declare it. The returned record shares its `routes` with the one in `services`,
/// so a route pushed onto either is seen by both.
fn service_entry(services : Array[Service], name : String) -> Service {
  for s in services {
    if s.name == name {
      return s
    }
  }
  let s : Service = { name, routes: [], }
  services.push(s)
  s
}

///|
/// goctl only reads a line as a route when it opens with an HTTP verb; anything
/// else at that nesting level is an annotation or a brace.
fn is_http_verb(t : String) -> Bool {
  match t.to_lower() {
    "get"
    | "head"
    | "post"
    | "put"
    | "patch"
    | "delete"
    | "options"
    | "connect"
    | "trace" => true
    _ => false
  }
}

///|
/// What is left of `s` after its first `n` whitespace-separated tokens.
fn rest_after(s : String, n : Int32) -> String {
  let len = s.length()
  let mut i = 0
  let mut seen = 0
  while seen < n && i < len {
    while i < len && @text.is_ws(s[i]) {
      i = i + 1
    }
    while i < len && @text.is_ws(s[i]) == false {
      i = i + 1
    }
    seen = seen + 1
  }
  @text.trim(s[i:].to_owned())
}

///|
/// The text inside the first `( … )` pair of `s`, or "" when there is none.
fn paren_body(s : String) -> String {
  let lp = index_of(s, '(', 0)
  if lp < 0 {
    return ""
  }
  let rp = index_of(s, ')', lp + 1)
  if rp <= lp + 1 {
    return ""
  }
  @text.trim(s[lp + 1:rp].to_owned())
}

///|
/// Split a `returns (…)` body into the type it names and whether that type is one
/// event of a sequence: `stream Event` is a route whose reply never ends in one
/// body, `Event` the whole reply.
fn split_stream(resp : String) -> (String, Bool) {
  let toks = tokens(resp)
  if toks.length() >= 1 && toks[0].to_lower() == "stream" {
    (@text.trim(resp[toks[0].length():].to_owned()), true)
  } else {
    (resp, false)
  }
}

///|
/// Whether `s` spells a name: a letter or `_` first, then letters, digits, `_` and
/// the `.` a qualified type carries. What tells goctl's inline `Base` member from a
/// line that is simply missing its type.
fn is_name(s : String) -> Bool {
  let n = s.length()
  if n == 0 {
    return false
  }
  for i = 0; i < n; i = i + 1 {
    let c = s[i]
    let alpha = (c >= 'a' && c <= 'z') || (c >= 'A' && c <= 'Z') || c == '_'
    let ok = alpha || (i > 0 && ((c >= '0' && c <= '9') || c == '.'))
    if ok == false {
      return false
    }
  }
  true
}

///|
/// What a line inside a `type` block turned out to declare.
priv enum Member {
  /// An ordinary `name: type` / `Name Type` field.
  Plain(Field)
  /// goctl's inline member — a bare type name, whose own fields belong to the
  /// block that embedded it.
  Inline(String)
  /// `Name {`, an anonymous nested struct, with the tag the line carried.
  Nest(String, String)
}

///|
/// A field name with its trailing `?` taken off, and whether it carried one:
/// `note?` is the field `note`, declared optional.
fn split_optional(name : String) -> (String, Bool) {
  let n = name.length()
  if n > 0 && name[n - 1] == '?' {
    (@text.trim(name[0:n - 1].to_owned()), true)
  } else {
    (name, false)
  }
}

///|
/// `type_` made optional when `optional` says the field was declared with a `?`,
/// or when the type already spells it so.
fn as_optional(type_ : String, optional : Bool) -> String {
  if optional && @text.ends_with(type_, "?") == false {
    type_ + "?"
  } else {
    type_
  }
}

///|
/// Read one `type`-block line. Accepts goctl's Go-struct field `Name Type` and
/// moonctl's colon form `name: type` (each with an optional back-tick tag), a bare
/// type name as an inline embed, and `Name {` as an anonymous nested struct.
/// Returns `None` for a line that is none of those, which the caller reports.
fn read_member(line : String) -> Member? {
  let mut decl = line
  let mut tag = ""
  let bt = index_of(line, '`', 0)
  if bt >= 0 {
    let close = index_of(line, '`', bt + 1)
    if close > bt {
      tag = line[bt + 1:close].to_owned()
      decl = @text.trim(
        line[0:bt].to_owned() + " " + line[close + 1:].to_owned(),
      )
    }
  }
  if decl.length() > 0 && decl[decl.length() - 1] == '{' {
    let head = @text.trim(decl[0:decl.length() - 1].to_owned())
    return if is_name(head) { Some(Nest(head, tag)) } else { None }
  }
  let colon = index_of(decl, ':', 0)
  if colon > 0 {
    let (name, optional) = split_optional(@text.trim(decl[0:colon].to_owned()))
    let raw = map_type(decl[colon + 1:].to_owned())
    if raw == "" {
      return None
    }
    return Some(Plain({ name, type_: as_optional(raw, optional), tag, }))
  }
  let toks = tokens(decl)
  if toks.length() >= 2 {
    let (name, optional) = split_optional(toks[0])
    return Some(
      Plain({ name, type_: as_optional(map_type(toks[1]), optional), tag, }),
    )
  }
  if toks.length() == 1 && is_name(toks[0]) {
    return Some(Inline(toks[0]))
  }
  None
}

///|
/// Split on the commas outside a `"…"`, so a quoted value keeps the commas it
/// contains while `group: user, prefix: /api/v1` still separates.
fn split_commas(s : String) -> Array[String] {
  let out : Array[String] = []
  let n = s.length()
  let mut start = 0
  let mut in_str = false
  for i = 0; i < n; i = i + 1 {
    if s[i] == '"' {
      in_str = in_str == false
    } else if s[i] == ',' && in_str == false {
      out.push(s[start:i].to_owned())
      start = i + 1
    }
  }
  out.push(s[start:n].to_owned())
  out
}
