// `api validate`: the checks a `.api` spec has to pass before it is worth
// generating from (← goctl's `goctl api validate`). The parser already refuses a
// line it cannot read; what is left are the mistakes a parser cannot see — a route
// pointing at a type nobody declared, two handlers under one name, a `:id` segment
// with no field to fill it. Each finding names the rule that caught it, so a
// toolchain can turn one class of finding off without turning the rest off.

///|
/// How bad a finding is: `Error` means the generated code would not compile or
/// would not match the spec, `Warning` means it would compile but probably is not
/// what the author meant.
#derive(Eq)
pub(all) enum Severity {
  Error
  Warning
}

///|
pub extend Severity with Eq::{equal, not_equal}

///|
/// One finding of `validate`: how bad it is, the `rule` that produced it, the
/// `at` — the route, type or field it is about — and a sentence saying what is
/// wrong.
pub(all) struct Diagnostic {
  severity : Severity
  rule : String
  at : String
  message : String
}

///|
pub impl Show for Diagnostic with fn output(self, logger) {
  logger.write_string(
    match self.severity {
      Error => "error"
      Warning => "warning"
    },
  )
  logger.write_string(" [" + self.rule + "] " + self.at + ": " + self.message)
}

///|
/// `to_string` is how a report line is built, so it is spelled out rather than left
/// to the implicit promotion the compiler now warns about.
pub extend Diagnostic with Show::{to_string, output}

///|
/// Whether any finding is an `Error` — what makes `mctl api validate` exit non-zero.
pub fn has_errors(diagnostics : Array[Diagnostic]) -> Bool {
  for d in diagnostics {
    if d.severity == Error {
      return true
    }
  }
  false
}

///|
/// The names MoonBit will not take as an identifier. A handler named one of these
/// compiles into a function whose name the language rejects, so it is an error and
/// not a warning.
fn is_keyword(name : String) -> Bool {
  match name {
    "as"
    | "async"
    | "break"
    | "catch"
    | "const"
    | "continue"
    | "deriving"
    | "else"
    | "enum"
    | "extern"
    | "false"
    | "fn"
    | "for"
    | "guard"
    | "if"
    | "impl"
    | "in"
    | "init"
    | "is"
    | "let"
    | "main"
    | "match"
    | "mut"
    | "not"
    | "open"
    | "panic"
    | "priv"
    | "pub"
    | "raise"
    | "return"
    | "self"
    | "struct"
    | "test"
    | "trait"
    | "true"
    | "try"
    | "type"
    | "while"
    | "with" => true
    _ => false
  }
}

///|
/// The scalar spellings a field type may end at without naming another `type`
/// block. Anything else is a reference, and `validate` insists it is declared.
fn is_scalar(t : String) -> Bool {
  match t {
    "String"
    | "Bool"
    | "Int"
    | "Int32"
    | "Int64"
    | "UInt"
    | "UInt32"
    | "UInt64"
    | "Byte"
    | "Bytes"
    | "Double"
    | "Float"
    | "Unit"
    | "Json" => true
    _ => false
  }
}

///|
/// The index of the `", "` between a `Map[K, V]`'s two halves, or `-1`.
fn top_comma(s : String) -> Int32 {
  let mut depth = 0
  for i = 0; i < s.length(); i = i + 1 {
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
/// Collect the `type` blocks a MoonBit type spelling refers to: `User` names one,
/// `Array[User]` and `Map[String, User]` name the same one, `String` names none.
fn collect_refs(t : String, out : Array[String]) -> Unit {
  let s = @text.trim(t)
  if s == "" {
    return
  }
  if @text.ends_with(s, "?") {
    collect_refs(s[0:s.length() - 1].to_owned(), out)
    return
  }
  if @text.starts_with(s, "Array[") && @text.ends_with(s, "]") {
    collect_refs(s[6:s.length() - 1].to_owned(), out)
    return
  }
  if @text.starts_with(s, "Map[") && @text.ends_with(s, "]") {
    let body = s[4:s.length() - 1].to_owned()
    let comma = top_comma(body)
    if comma >= 0 {
      collect_refs(body[0:comma].to_owned(), out)
      collect_refs(body[comma + 1:].to_owned(), out)
    }
    return
  }
  let mapped = map_type(s)
  if is_scalar(mapped) == false {
    out.push(mapped)
  }
}

///|
/// Whether `types` declares `name`.
fn declares(types : Array[TypeDef], name : String) -> Bool {
  for t in types {
    if t.name == name {
      return true
    }
  }
  false
}

///|
/// The `:name` segments of a route path, in order.
fn path_params(path : String) -> Array[String] {
  let out : Array[String] = []
  for seg in @text.path_segments(path) {
    if seg.length() > 0 && seg[0] == ':' {
      out.push(seg[1:].to_owned())
    }
  }
  out
}

///|
/// The fields a route request type carries, resolving an embedded type; empty when
/// the route names no request type or names one the spec does not declare.
fn request_fields(spec : Spec, route : Route) -> Array[Field] {
  if route.req == "" {
    return []
  }
  match find_type(spec.types, route.req) {
    None => []
    Some(t) => flat_fields(t, spec.types)
  }
}

///|
/// A finding, built once so every rule reports in the same shape.
fn finding(
  severity : Severity,
  rule : String,
  at : String,
  message : String,
) -> Diagnostic {
  { severity, rule, at, message, }
}
