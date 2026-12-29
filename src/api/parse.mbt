///|
/// Scan a `.api` source into a `Spec` plus every line the parser could not read.
/// Scanning always runs to the end, so one typo does not hide the rest.
fn read(source : String) -> (Spec, Array[(Int32, String)]) {
  let issues : Array[(Int32, String)] = []
  let mut service = "app"
  let routes : Array[Route] = []
  let services : Array[Service] = []
  let mut active : Service? = None
  let types : Array[TypeDef] = []
  let info : Array[(String, String)] = []
  let groups : Array[Group] = []
  let imports : Array[String] = []
  let mut in_import = false
  let mut import_line = 0
  // The `type` blocks still open, outermost first: a nested block pushes onto it, a
  // `}` pops one, and whatever is left at the end was never closed.
  let open : Array[(TypeDef, Int32)] = []
  let mut in_info = false
  let mut info_line = 0
  let mut in_type_group = false
  let mut type_group_line = 0
  let mut in_server = false
  let mut server_line = 0
  let server_body : Array[(Int32, String)] = []
  let mut in_service = false
  let mut service_line = 0
  let mut group : Group? = None
  let mut pending_handler = ""
  let mut pending_doc = ""
  let mut in_doc = false
  let mut doc_line = 0
  let doc_body : Array[(Int32, String)] = []
  let src = lines(source)
  for i = 0; i < src.length(); i = i + 1 {
    let no = i + 1
    let s = @text.trim(strip_comment(src[i]))
    if s == "" {
      continue
    }
    if in_server {
      let close = index_of(s, ')', 0)
      let part = if close >= 0 { s[0:close].to_owned() } else { s }
      server_body.push((no, part))
      if close >= 0 {
        in_server = false
        let g = read_group(server_body, issues)
        groups.push(g)
        group = Some(g)
      }
      continue
    }
    if in_doc {
      let close = index_of(s, ')', 0)
      let part = if close >= 0 { s[0:close].to_owned() } else { s }
      doc_body.push((no, part))
      if close >= 0 {
        in_doc = false
        pending_doc = read_doc(doc_body, issues)
      }
      continue
    }
    // A grouped `import ( "a.api" "b.api" )` block: every quoted path in it is one
    // import, and the `)` closes the block.
    if in_import {
      let close = index_of(s, ')', 0)
      let part = @text.trim(if close >= 0 { s[0:close].to_owned() } else { s })
      let found = quoted_paths(part)
      for p in found {
        imports.push(p)
      }
      if part != "" && found.length() == 0 {
        issues.push(
          (
            no,
            "expected a quoted path in the import group, got \"" + part + "\"",
          ),
        )
      }
      if close >= 0 {
        in_import = false
      }
      continue
    }
    // An `info ( key: "value" … )` block (← goctl's `info(...)`): its members feed
    // the OpenAPI `info` object. `syntax = "v1"` is recorded and skipped so it is
    // not mistaken for a route.
    if in_info {
      if @text.starts_with(s, ")") {
        in_info = false
      } else {
        let colon = index_of(s, ':', 0)
        if colon > 0 {
          info.push(
            (
              @text.trim(s[0:colon].to_owned()),
              unquote(@text.trim(s[colon + 1:].to_owned())),
            ),
          )
        } else {
          issues.push((no, "info entry \"" + s + "\" is not `key: value`"))
        }
      }
      continue
    }
    if @text.starts_with(s, "syntax") {
      continue
    }
    if @text.starts_with(s, "info") && index_of(s, '(', 0) >= 0 {
      in_info = true
      info_line = no
      continue
    }
    // `Name Type` is a field, so an unterminated block would otherwise swallow the
    // rest of the file. A line that opens a top-level statement cannot be a field:
    // take it as the closing brace that was left out, then read it as the statement
    // it is.
    let statement = s == "service" ||
      @text.starts_with(s, "service ") ||
      @text.starts_with(s, "type ") ||
      @text.starts_with(s, "type(") ||
      @text.starts_with(s, "import") ||
      @text.starts_with(s, "@")
    if open.length() > 0 {
      let td = open[open.length() - 1].0
      if s == "}" {
        open.pop() |> ignore
        continue
      } else if statement {
        unwind(open, issues)
      } else {
        match read_member(s) {
          Some(Plain(f)) => td.fields.push(f)
          Some(Inline(name)) => td.embeds.push(name)
          Some(Nest(name, tag)) => {
            // MoonBit has no anonymous struct, so the nested block becomes a type of
            // its own named after the two, and the field points at it.
            let nested : TypeDef = {
              name: td.name + @text.upper_first(name),
              fields: [],
              embeds: [],
            }
            types.push(nested)
            td.fields.push({ name, type_: nested.name, tag, })
            open.push((nested, no))
          }
          None =>
            issues.push(
              (no, "field \"" + s + "\" in type " + td.name + " has no type"),
            )
        }
        continue
      }
    }
    // A grouped `type ( … )` block declares each member as a bare `Name {` line;
    // the single `type Name {` form is handled below.
    if in_type_group {
      if @text.starts_with(s, ")") {
        in_type_group = false
        continue
      } else if statement {
        in_type_group = false
        issues.push((type_group_line, "type group is missing its closing `)`"))
      } else if index_of(s, '{', 0) < 0 {
        issues.push(
          (no, "expected `Name {` in the type group, got \"" + s + "\""),
        )
        continue
      } else {
        let toks = tokens(s)
        if toks.length() >= 1 && toks[0] != "{" {
          let td : TypeDef = {
            name: drop_brace(toks[0]),
            fields: [],
            embeds: [],
          }
          types.push(td)
          open.push((td, no))
        }
        continue
      }
    }
    if @text.starts_with(s, "service ") || s == "service" {
      let toks = tokens(s)
      let name = if toks.length() >= 2 { drop_brace(toks[1]) } else { "" }
      if name == "" {
        issues.push((no, "service needs a name"))
      } else if service == "app" {
        service = name
      }
      if index_of(s, '{', 0) < 0 {
        issues.push((no, "expected `{` after the service name"))
      } else {
        in_service = true
        service_line = no
        // the block's own name, which the module name only follows the first time
        active = Some(
          service_entry(services, if name == "" { service } else { name }),
        )
      }
    } else if @text.starts_with(s, "type ") || @text.starts_with(s, "type(") {
      let toks = tokens(s)
      if @text.starts_with(@text.trim(s[4:].to_owned()), "(") {
        in_type_group = true
        type_group_line = no
      } else if toks.length() >= 2 && index_of(s, '{', 0) >= 0 {
        let td : TypeDef = {
          name: drop_brace(toks[1]),
          fields: [],
          embeds: [],
        }
        types.push(td)
        open.push((td, no))
      } else {
        issues.push(
          (no, "expected `type Name {` or `type (`, got \"" + s + "\""),
        )
      }
    } else if @text.starts_with(s, "import") {
      // Both `import "a.api"` and the grouped `import ( … )`; a path is resolved
      // against the file that wrote it, which only `deps`/`parse_all` can do.
      let rest = @text.trim(s[6:].to_owned())
      if @text.starts_with(rest, "(") {
        let body = @text.trim(rest[1:].to_owned())
        let close = index_of(body, ')', 0)
        for
          p in quoted_paths(
            if close >= 0 {
              body[0:close].to_owned()
            } else {
              body
            },
          ) {
          imports.push(p)
        }
        if close < 0 {
          in_import = true
          import_line = no
        }
      } else {
        let found = quoted_paths(rest)
        if found.length() == 0 {
          issues.push((no, "import needs a quoted path"))
        }
        for p in found {
          imports.push(p)
        }
      }
    } else if is_annot(s, "@doc") {
      // Three spellings: `@doc "text"`, `@doc("text")`, and goctl's block form
      // `@doc ( summary: "text" )`, which may run over several lines. The text is
      // whatever follows the name — `@doc("…")` carries no space to split on.
      let rest = @text.trim(s[4:].to_owned())
      if @text.starts_with(rest, "(") {
        let body = rest[1:].to_owned()
        let close = index_of(body, ')', 0)
        let inner = if close >= 0 { body[0:close].to_owned() } else { body }
        if @text.starts_with(@text.trim(inner), "\"") {
          pending_doc = unquote(@text.trim(inner))
        } else if close >= 0 {
          pending_doc = read_doc([(no, inner)], issues)
        } else {
          in_doc = true
          doc_line = no
          doc_body.clear()
          doc_body.push((no, inner))
        }
      } else if @text.starts_with(rest, "\"") {
        let close = index_of(rest, '"', 1)
        pending_doc = if close > 0 { rest[1:close].to_owned() } else { rest }
      } else {
        pending_doc = rest
      }
    } else if is_annot(s, "@handler") {
      let toks = tokens(s)
      if toks.length() >= 2 {
        pending_handler = toks[1]
      } else {
        issues.push((no, "@handler needs a name"))
      }
    } else if is_annot(s, "@server") {
      let lp = index_of(s, '(', 0)
      if lp < 0 {
        issues.push((no, "@server needs a `( … )` annotation list"))
      } else {
        let body = s[lp + 1:].to_owned()
        let close = index_of(body, ')', 0)
        if close >= 0 {
          let g = read_group([(no, body[0:close].to_owned())], issues)
          groups.push(g)
          group = Some(g)
        } else {
          in_server = true
          server_line = no
          server_body.clear()
          server_body.push((no, body))
        }
      }
    } else if @text.starts_with(s, "@") {
      issues.push((no, "unknown annotation \"" + tokens(s)[0] + "\""))
    } else if s == "}" {
      if in_service {
        if pending_handler != "" {
          issues.push((no, "@handler " + pending_handler + " has no route"))
        }
        in_service = false
        active = None
        group = None
        pending_handler = ""
        pending_doc = ""
      } else {
        issues.push((no, "unexpected `}`"))
      }
    } else if parse_route_line(
        no, s, in_service, service, services, active, group, pending_handler, pending_doc,
        routes, issues,
      ) {
      pending_handler = ""
      pending_doc = ""
    }
  }
  unwind(open, issues)
  if in_doc {
    issues.push((doc_line, "@doc block is missing its closing `)`"))
  }
  if in_import {
    issues.push((import_line, "import block is missing its closing `)`"))
  }
  if in_info {
    issues.push((info_line, "info block is missing its closing `)`"))
  }
  if in_type_group {
    issues.push((type_group_line, "type group is missing its closing `)`"))
  }
  if in_server {
    issues.push((server_line, "@server block is missing its closing `)`"))
  }
  if in_service {
    issues.push(
      (service_line, "service " + service + " is missing its closing `}`"),
    )
  }
  ({ service, routes, services, types, info, groups, imports, }, issues)
}
