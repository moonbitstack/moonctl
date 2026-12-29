///|
/// A spec the parser could not read: `Syntax` is the 1-based `line` and what went
/// wrong there, `Missing` an `import` whose `path` was not among the files handed to
/// `parse_all`.
pub(all) suberror Refused {
  Syntax(line~ : Int32, msg~ : String)
  Missing(file~ : String, path~ : String)
}

///|
impl Show for Refused with fn output(self, logger) {
  match self {
    Syntax(line~, msg~) =>
      logger.write_string("line " + line.to_string() + ": " + msg)
    Missing(file~, path~) =>
      logger.write_string(file + ": cannot read import \"" + path + "\"")
  }
}

///|
/// The `@server( … )` annotations governing a block of routes (← goctl's route
/// group): the `name` under which its routes are grouped, the path `prefix`
/// already folded into their paths, the `jwt` claim type, the `middleware` chain,
/// the `max_bytes` request cap (`0` when unset), the request `timeout`, and
/// whether the group's requests are signed. `extra` keeps every other annotation
/// the block carried, in order — goctl lets a spec invent its own, and dropping
/// them would lose what the author wrote.
pub(all) struct Group {
  name : String
  prefix : String
  jwt : String
  middleware : Array[String]
  max_bytes : Int64
  timeout : String
  signature : Bool
  extra : Array[(String, String)]
}

///|
/// One route in a service spec: HTTP verb (lower-cased), path pattern (with its
/// group's prefix applied), handler name, an optional summary, and the `@server`
/// group it was declared under. A modern goctl route (`verb /path (Req) returns
/// (Resp)`) also carries its request/response type names (its `@doc` fills
/// `summary`); both are empty for the legacy inline form (`verb /path handler
/// "summary"`).
///
/// `stream` marks a route whose reply never ends in one body — `returns (stream
/// T)` — so the reply type is one event of the sequence rather than the whole
/// answer. Only a `get` route may stream: the server-sent-event transport is a GET
/// with a body that stays open, and there is no other shape a browser reads.
pub(all) struct Route {
  verb : String
  path : String
  handler : String
  summary : String
  req : String
  resp : String
  group : Group?
  stream : Bool
}

///|
/// One field of a `type` block: its name, the (already MoonBit-mapped) type, and
/// the raw back-tick struct tag (`json:"…"`/`path`/`form`/`header`, empty when
/// absent) that carries the wire name and binding location.
pub(all) struct Field {
  name : String
  type_ : String
  tag : String
}

///|
/// A named message schema declared by a `type Name { field: Type … }` block,
/// generated into a MoonBit struct (goctl's request/response types). `embeds`
/// names the blocks it inlined — a bare `Base` line — whose fields belong to it as
/// if they had been written out; an anonymous nested block instead becomes a
/// `TypeDef` of its own, named after the two blocks, with a field pointing at it.
pub(all) struct TypeDef {
  name : String
  fields : Array[Field]
  embeds : Array[String]
}

///|
/// One `service` block: the name it declares and the routes it holds, in the
/// order they were written. Blocks that repeat a name are one service — a spec
/// may split a service across several blocks to give each its own `@server`
/// annotations — so a name appears at most once, at the place it first did.
pub(all) struct Service {
  name : String
  routes : Array[Route]
}

///|
/// A parsed `.api` service specification. `groups` lists the `@server( … )` blocks
/// in the order they were declared; each route also points at the one it belongs
/// to. `services` keeps the `service` blocks apart — one entry per name — while
/// `routes` is the same routes flattened in file order. `imports` holds the
/// `import` paths exactly as the file wrote them — relative to the file itself,
/// so resolving one needs the path it was read from; `deps` and `parse_all` do
/// that.
pub(all) struct Spec {
  service : String
  routes : Array[Route]
  services : Array[Service]
  types : Array[TypeDef]
  info : Array[(String, String)]
  groups : Array[Group]
  imports : Array[String]
}

///|
/// `parse` without the diagnostics: a line the parser cannot read is skipped and
/// whatever the spec does describe is returned. For a caller that generates from a
/// half-written spec on every keystroke; anything that reports to a user should
/// call `parse`.
pub fn parse_lenient(source : String) -> Spec {
  read(source).0
}

///|
/// The `TypeDef` named `name`, or `None` when the spec declared no such block.
pub fn find_type(types : Array[TypeDef], name : String) -> TypeDef? {
  for t in types {
    if t.name == name {
      return Some(t)
    }
  }
  None
}

///|
/// Every field a `type` block carries with its inline embeds folded in first,
/// which is both the shape an embedded Go struct serialises to and the only one
/// MoonBit can spell — a MoonBit struct has no embedding. An embed naming a block
/// that is not in `types`, and one that leads back to a block already folded in,
/// contribute nothing.
pub fn flat_fields(t : TypeDef, types : Array[TypeDef]) -> Array[Field] {
  let out : Array[Field] = []
  let seen : Array[String] = [t.name]
  fn walk(td : TypeDef) -> Unit {
    for name in td.embeds {
      if seen.contains(name) {
        continue
      }
      seen.push(name)
      match find_type(types, name) {
        Some(base) => walk(base)
        None => ()
      }
    }
    for f in td.fields {
      out.push(f)
    }
  }

  walk(t)
  out
}

///|
/// Read a goctl-style `.api` description into a `Spec`. Grammar (one statement per
/// line):
///
/// ```
/// syntax = "v1"
///
/// info (
///   title:   "greet"
///   version: "v2"
/// )
///
/// type LoginReq {
///   name: string
/// }
///
/// @server (
///   group:      user
///   prefix:     /api/v1
///   middleware: Log
/// )
/// service greet {
///   @doc "health check"
///   @handler ping
///   get /ping
///
///   @handler login
///   post /login (LoginReq) returns (LoginResp)
///
///   get /legacy legacy_handler "the inline form"
/// }
/// ```
///
/// A `type` block declares a message schema (its fields become a MoonBit struct);
/// field types use goctl's Go spellings (`string`, `int64`, `[]T`, `map[K]V`, …).
/// An `@server( … )` block annotates every route of the service block that follows
/// it: the routes carry its `prefix` in their paths and its `Group` on their
/// `group`. Verbs are lower-cased, blank lines and `//` comments are dropped.
///
/// Any other line raises a `Refused` naming it — a misspelt verb or a missing
/// brace would otherwise generate a quietly truncated program. Use `parse_lenient`
/// for a best-effort read of a spec that is still being written.
pub fn parse(source : String) -> Spec raise Refused {
  let (spec, issues) = read(source)
  if issues.length() > 0 {
    let mut first = issues[0]
    for it in issues {
      if it.0 < first.0 {
        first = it
      }
    }
    raise Syntax(line=first.0, msg=first.1)
  }
  spec
}
