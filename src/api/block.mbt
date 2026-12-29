///|
/// Read the body of an `@server( … )` block into a `Group`. Each body line arrives
/// with its own number, so a complaint names the entry that caused it rather than
/// the line the block opened on. Entries separate on commas as well as newlines, so
/// both goctl's one-per-line layout and the compact `@server(group: user, prefix:
/// /api/v1)` form parse. A comma-separated fragment carrying no `key:` continues the
/// previous entry — that is how `middleware: Log,Trace` reads on a single line.
fn read_group(
  body : Array[(Int32, String)],
  issues : Array[(Int32, String)],
) -> Group {
  let entries : Array[(Int32, String, String)] = []
  for chunk in body {
    for piece in split_commas(chunk.1) {
      let frag = @text.trim(piece)
      if frag == "" {
        continue
      }
      let colon = index_of(frag, ':', 0)
      if colon <= 0 {
        if entries.length() == 0 {
          issues.push(
            (chunk.0, "@server entry \"" + frag + "\" is not `key: value`"),
          )
        } else {
          let last = entries.length() - 1
          let e = entries[last]
          entries[last] = (e.0, e.1, e.2 + "," + frag)
        }
        continue
      }
      entries.push(
        (
          chunk.0,
          @text.trim(frag[0:colon].to_owned()),
          unquote(@text.trim(frag[colon + 1:].to_owned())),
        ),
      )
    }
  }
  let mut name = ""
  let mut prefix = ""
  let mut jwt = ""
  let middleware : Array[String] = []
  let mut max_bytes = 0L
  let mut timeout = ""
  let mut signature = false
  let extra : Array[(String, String)] = []
  for kv in entries {
    match kv.1 {
      "group" => name = kv.2
      "prefix" => prefix = kv.2
      "jwt" => jwt = kv.2
      "middleware" =>
        for m in @text.split_char(kv.2, ',') {
          let one = @text.trim(m)
          if one != "" {
            middleware.push(one)
          }
        }
      "maxBytes" =>
        match to_i64(kv.2) {
          Some(v) => max_bytes = v
          None =>
            issues.push(
              (kv.0, "maxBytes: expected a number, got \"" + kv.2 + "\""),
            )
        }
      "timeout" => timeout = kv.2
      "signature" =>
        match kv.2 {
          "true" => signature = true
          "false" => signature = false
          _ =>
            issues.push(
              (kv.0, "signature: expected true or false, got \"" + kv.2 + "\""),
            )
        }
      _ => extra.push((kv.1, kv.2))
    }
  }
  { name, prefix, jwt, middleware, max_bytes, timeout, signature, extra, }
}

///|
/// Close every `type` block still open, innermost first, complaining about each at
/// the line it opened on. The blocks are already in `Spec.types`, so what they did
/// declare survives a missing brace.
fn unwind(
  open : Array[(TypeDef, Int32)],
  issues : Array[(Int32, String)],
) -> Unit {
  while open.length() > 0 {
    match open.pop() {
      Some(f) =>
        issues.push((f.1, "type " + f.0.name + " is missing its closing `}`"))
      None => ()
    }
  }
}

///|
/// Read the body of a `@doc( … )` block into the route summary. goctl documents
/// `summary`, and `description` stands in for it when a block carries only that;
/// any other key is a typo worth naming, since a silently dropped one would leave
/// the route undocumented.
fn read_doc(
  body : Array[(Int32, String)],
  issues : Array[(Int32, String)],
) -> String {
  let mut summary = ""
  let mut description = ""
  for chunk in body {
    let frag = @text.trim(chunk.1)
    if frag == "" {
      continue
    }
    let colon = index_of(frag, ':', 0)
    if colon <= 0 {
      issues.push((chunk.0, "@doc entry \"" + frag + "\" is not `key: value`"))
      continue
    }
    let key = @text.trim(frag[0:colon].to_owned())
    let value = unquote(@text.trim(frag[colon + 1:].to_owned()))
    match key {
      "summary" => summary = value
      "description" => description = value
      _ =>
        issues.push(
          (chunk.0, "@doc entry \"" + key + "\" is not summary or description"),
        )
    }
  }
  if summary == "" {
    description
  } else {
    summary
  }
}

///|
/// A handler name for a route that named none: the verb and the path's own
/// segments. A spec that forgot several `@handler`s still describes several
/// distinct handlers, so `parse_lenient` generates functions that differ rather
/// than one name declared twice; `parse` reports the omission either way.
fn fallback_handler(verb : String, path : String) -> String {
  let mut out = verb
  for seg in @text.path_segments(path) {
    let mut word = ""
    for i = 0; i < seg.length(); i = i + 1 {
      let c = seg[i]
      if (c >= 'a' && c <= 'z') ||
        (c >= 'A' && c <= 'Z') ||
        (c >= '0' && c <= '9') ||
        c == '_' {
        word = word + seg[i:i + 1].to_owned()
      }
    }
    if word != "" {
      out = out + "_" + word
    }
  }
  @text.to_snake(out + "_handler")
}

///|
/// Whether `s` opens with the annotation `name` itself rather than merely starting
/// with its letters: `@docs` is an annotation of its own, not a misspelt `@doc`, and
/// reading it as one would attach its text to the next route.
fn is_annot(s : String, name : String) -> Bool {
  if @text.starts_with(s, name) == false {
    return false
  }
  let n = name.length()
  s.length() == n || @text.is_ws(s[n]) || s[n] == '(' || s[n] == '"'
}

///|
/// The `"…"`-quoted paths in `s`, in the order they appear.
fn quoted_paths(s : String) -> Array[String] {
  let out : Array[String] = []
  let n = s.length()
  let mut i = 0
  while i < n {
    if s[i] == '"' {
      let start = i + 1
      let mut j = start
      while j < n && s[j] != '"' {
        j = j + 1
      }
      out.push(s[start:j].to_owned())
      i = j + 1
    } else {
      i = i + 1
    }
  }
  out
}

///|
/// Parse one route line or report why the line is invalid; returns true when a
/// route was added and pending `@handler`/`@doc` annotations should be cleared.
fn parse_route_line(
  no : Int32,
  s : String,
  in_service : Bool,
  service : String,
  services : Array[Service],
  active : Service?,
  group : Group?,
  pending_handler : String,
  pending_doc : String,
  routes : Array[Route],
  issues : Array[(Int32, String)],
) -> Bool {
  let toks = tokens(s)
  if toks.length() >= 2 && is_http_verb(toks[0]) {
    let rest = rest_after(s, 2)
    let mut req = ""
    let mut resp = ""
    let mut handler = pending_handler
    let mut summary = pending_doc
    if @text.starts_with(rest, "(") {
      let rp = index_of(rest, ')', 1)
      if rp > 1 {
        req = @text.trim(rest[1:rp].to_owned())
      }
      if rp >= 0 {
        let tail = @text.trim(rest[rp + 1:].to_owned())
        if @text.starts_with(tail, "returns") {
          resp = paren_body(tail)
        }
      }
    } else if @text.starts_with(rest, "returns") {
      resp = paren_body(rest)
    } else if rest != "" {
      let lt = tokens(rest)
      if lt.length() >= 1 {
        handler = lt[0]
      }
      if lt.length() >= 2 {
        summary = lt[1]
      }
    }
    let verb = toks[0].to_lower()
    let (event, stream) = split_stream(resp)
    if stream {
      if event == "" {
        issues.push((no, "`returns (stream)` needs the type of one event"))
      }
      if verb != "get" {
        issues.push(
          (no, "only a get route streams: " + verb + " " + toks[1] + " cannot"),
        )
      }
    }
    if handler == "" {
      issues.push(
        (
          no,
          "route " +
          verb +
          " " +
          toks[1] +
          " has no handler; name one with `@handler`",
        ),
      )
      handler = fallback_handler(verb, toks[1])
    }
    let prefix = match group {
      Some(g) => g.prefix
      None => ""
    }
    let route = {
      verb,
      path: join_path(prefix, toks[1]),
      handler,
      summary,
      req,
      resp: event,
      group,
      stream,
    }
    routes.push(route)
    let owner = match active {
      Some(s) => s
      None => service_entry(services, service)
    }
    owner.routes.push(route)
    true
  } else if is_http_verb(toks[0]) {
    issues.push((no, "route " + toks[0] + " needs a path"))
    false
  } else if in_service ||
    (toks.length() >= 2 && @text.starts_with(toks[1], "/")) {
    issues.push((no, "unknown verb \"" + toks[0] + "\""))
    false
  } else {
    issues.push((no, "unknown statement \"" + toks[0] + "\""))
    false
  }
}
