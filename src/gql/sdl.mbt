///|
/// Standalone GraphQL SDL AST for Schema-First services (`parse_sdl`).
#derive(Eq, Debug)
pub(all) enum SdlKind {
  Type
  Input
  Interface
  Enum
  Union
  Scalar
}

///|
/// One argument on a GraphQL field.
#derive(Eq, Debug)
pub(all) struct SdlArg {
  name : String
  type_ : String
}

///|
/// One field on a GraphQL `type`, `input`, or `interface`.
#derive(Eq, Debug)
pub(all) struct SdlField {
  name : String
  args : Array[SdlArg]
  type_ : String
  description : String
}

///|
/// One top-level SDL definition.
#derive(Eq, Debug)
pub(all) struct SdlDef {
  kind : SdlKind
  name : String
  implements : Array[String]
  fields : Array[SdlField]
  values : Array[String]
  description : String
}

///|
/// A parsed GraphQL SDL document.
#derive(Eq, Debug)
pub(all) struct SdlSchema {
  defs : Array[SdlDef]
}

///|
/// Parse error raised by `parse_sdl` when a block is malformed or unclosed.
#derive(Eq, Debug)
pub(all) suberror SdlError {
  Syntax(line~ : Int32, msg~ : String)
}

///|
fn sdl_strip_comment(line : String) -> String {
  let mut in_str = false
  for i = 0; i < line.length(); i = i + 1 {
    let c = line[i]
    if c == '"' {
      in_str = !in_str
    } else if c == '#' && !in_str {
      return line[0:i].to_owned()
    }
  }
  line
}

///|
fn sdl_parse_args(sig : String) -> Array[SdlArg] {
  let out : Array[SdlArg] = []
  let trimmed = @text.trim(sig)
  if trimmed == "" {
    return out
  }
  for part in @text.split_char(trimmed, ',') {
    let p = @text.trim(part)
    let mut colon : Int32 = -1
    for i = 0; i < p.length(); i = i + 1 {
      if p[i] == ':' {
        colon = i
        break
      }
    }
    if colon > 0 {
      let name = @text.trim(p[0:colon].to_owned())
      let ty = @text.trim(p[colon + 1:].to_owned())
      if name != "" && ty != "" {
        out.push({ name, type_: ty, })
      }
    }
  }
  out
}

///|
fn sdl_parse_field(line : String, desc : String) -> SdlField? {
  let s = @text.trim(line)
  if s == "" {
    return None
  }
  let mut lp : Int32 = -1
  let mut rp : Int32 = -1
  let mut colon : Int32 = -1
  let mut depth : Int32 = 0
  for i = 0; i < s.length(); i = i + 1 {
    let c = s[i]
    if c == '(' {
      if depth == 0 && lp < 0 {
        lp = i
      }
      depth = depth + 1
    } else if c == ')' {
      depth = depth - 1
      if depth == 0 && rp < 0 {
        rp = i
      }
    } else if c == ':' && depth == 0 {
      colon = i
      break
    }
  }
  if colon <= 0 {
    return None
  }
  let head = @text.trim(s[0:colon].to_owned())
  let raw_ty = @text.trim(s[colon + 1:].to_owned())
  let ty = @text.trim(@text.split_char(raw_ty, '@')[0])
  if lp >= 0 && rp > lp {
    let name = @text.trim(head[0:lp].to_owned())
    let args = sdl_parse_args(head[lp + 1:rp].to_owned())
    Some({ name, args, type_: ty, description: desc, })
  } else {
    Some({ name: head, args: [], type_: ty, description: desc, })
  }
}

///|
fn sdl_words(s : String) -> Array[String] {
  let out : Array[String] = []
  let mut i : Int32 = 0
  let n = s.length()
  while i < n {
    while i < n && @text.is_ws(s[i]) {
      i = i + 1
    }
    if i >= n {
      break
    }
    let start = i
    while i < n && !@text.is_ws(s[i]) && s[i] != '{' && s[i] != '}' {
      i = i + 1
    }
    if i > start {
      out.push(s[start:i].to_owned())
    } else {
      i = i + 1
    }
  }
  out
}

///|
/// Parse a `.graphql` SDL document into an `SdlSchema`.
pub fn parse_sdl(source : String) -> SdlSchema raise SdlError {
  let defs : Array[SdlDef] = []
  let lines = @text.split_char(source, '\n')
  let mut current : SdlDef? = None
  let mut open_line : Int32 = 0
  let mut pending_desc = ""
  for idx = 0; idx < lines.length(); idx = idx + 1 {
    let no : Int32 = idx + 1
    let raw = @text.trim(sdl_strip_comment(lines[idx]))
    if raw == "" {
      continue
    }
    if @text.starts_with(raw, "\"") &&
      @text.ends_with(raw, "\"") &&
      raw.length() >= 2 &&
      current is None {
      pending_desc = raw[1:raw.length() - 1].to_owned()
      continue
    }
    match current {
      Some(def) =>
        if raw == "}" {
          defs.push(def)
          current = None
          pending_desc = ""
        } else if def.kind == Enum {
          let val = @text.trim(@text.split_char(raw, '@')[0])
          if val != "" {
            def.values.push(val)
          }
        } else {
          match sdl_parse_field(raw, pending_desc) {
            Some(f) => {
              def.fields.push(f)
              pending_desc = ""
            }
            None =>
              raise Syntax(line=no, msg="malformed SDL field: \"" + raw + "\"")
          }
        }
      None => {
        let words = sdl_words(raw)
        if words.length() < 2 {
          raise Syntax(line=no, msg="expected SDL declaration: \"" + raw + "\"")
        }
        let kind = match words[0] {
          "type" => Type
          "input" => Input
          "interface" => Interface
          "enum" => Enum
          "union" => Union
          "scalar" => Scalar
          _ =>
            raise Syntax(
              line=no,
              msg="unsupported SDL keyword \"" + words[0] + "\"",
            )
        }
        let name = words[1]
        if kind == Scalar {
          defs.push({
            kind,
            name,
            implements: [],
            fields: [],
            values: [],
            description: pending_desc,
          })
          pending_desc = ""
          continue
        }
        if kind == Union {
          let eq_parts = @text.split_char(raw, '=')
          let members : Array[String] = []
          if eq_parts.length() >= 2 {
            for m in @text.split_char(eq_parts[1], '|') {
              let t = @text.trim(m)
              if t != "" {
                members.push(t)
              }
            }
          }
          defs.push({
            kind,
            name,
            implements: [],
            fields: [],
            values: members,
            description: pending_desc,
          })
          pending_desc = ""
          continue
        }
        let impls : Array[String] = []
        let mut seen_impl = false
        for j = 2; j < words.length(); j = j + 1 {
          if words[j] == "implements" {
            seen_impl = true
          } else if seen_impl && words[j] != "&" {
            impls.push(words[j])
          }
        }
        let def : SdlDef = {
          kind,
          name,
          implements: impls,
          fields: [],
          values: [],
          description: pending_desc,
        }
        pending_desc = ""
        if @text.ends_with(raw, "}") {
          defs.push(def)
        } else {
          current = Some(def)
          open_line = no
        }
      }
    }
  }
  if current is Some(def) {
    raise Syntax(line=open_line, msg="unclosed SDL block: " + def.name)
  }
  { defs, }
}

///|
/// Convert an `SdlSchema` into a `@api.Spec` so SDL feeds the same generators.
pub fn sdl_to_spec(
  schema : SdlSchema,
  service~ : String = "graphql",
) -> @api.Spec {
  let types : Array[@api.TypeDef] = []
  let routes : Array[@api.Route] = []
  for def in schema.defs {
    if def.name == "Query" || def.name == "Mutation" {
      let verb = if def.name == "Query" { "get" } else { "post" }
      for f in def.fields {
        routes.push({
          verb,
          path: "/" + @text.to_snake(f.name),
          handler: @text.to_snake(f.name),
          summary: f.description,
          req: if f.args.length() > 0 {
            @text.upper_first(f.name) + "Args"
          } else {
            ""
          },
          resp: f.type_,
          group: None,
          stream: false,
        })
      }
    } else if def.kind == Type || def.kind == Input {
      let fields : Array[@api.Field] = []
      for f in def.fields {
        fields.push({ name: f.name, type_: f.type_, tag: "", })
      }
      types.push({ name: def.name, fields, embeds: def.implements, })
    }
  }
  let services : Array[@api.Service] = [{ name: service, routes, }]
  { service, routes, services, types, info: [], groups: [], imports: [], }
}
