// A runtime template engine — moonctl's faithful equivalent of goctl's
// `text/template`. It parses a template into a node tree once, then renders it
// against a dynamic `Value` (MoonBit has no reflection, so template data is an
// explicit tagged value the way `encoding/json` models it). Supports `{{.Field}}`
// interpolation, `{{if}}/{{else}}/{{range}}/{{with}}/{{end}}`, `$variable`
// assignment, `|` pipelines, parenthesised sub-pipelines, `{{- -}}` whitespace
// trimming, `{{/* comments */}}`, and a library of pipeline functions. Pure and
// all-backend.

///|
/// Dynamic template data. `.Field` lookups resolve against `Dict`; `range`
/// iterates `List` (index/element) or `Dict` (sorted key/value). This is the
/// explicit stand-in for the arbitrary Go values goctl reflects over.
pub(all) enum Value {
  Null
  /// A field the data does not have. Kept apart from `Null`, which is a value the
  /// data really holds: whether a missing field is nothing, the text `<no value>`
  /// or an error is the template's `missingkey` option, and only a value that
  /// knows it is missing can answer all three.
  Missing
  Bool(Bool)
  Int(Int64)
  Float(Double)
  Str(String)
  List(Array[Value])
  Dict(Map[String, Value])
}

///|
/// A template parse or execution failure, carrying a human-readable message.
pub(all) suberror Refused {
  ParseError(String)
  ExecError(String)
}

///|
impl Show for Refused with fn output(self, logger) {
  match self {
    ParseError(m) => logger.write_string("template parse error: " + m)
    ExecError(m) => logger.write_string("template exec error: " + m)
  }
}

///|
/// What a `{{.Field}}` that names no key does (Go's `missingkey` option).
pub(all) enum MissingKey {
  /// Nothing: the field renders as the empty string and tests false.
  Zero
  /// Go's own default: the text `<no value>`.
  Literal
  /// Stop the render, naming the field.
  Error
}

///|
/// Whether whitespace around an action is trimmed, beyond the `{{-` and `-}}`
/// markers the template writes.
pub(all) enum Trim {
  /// Only the markers trim, which is Go's behaviour.
  Markers
  /// Every action trims the whitespace on both sides, as if each carried `-`.
  Actions
  /// A line holding nothing but an action goes, with its indentation; spaces
  /// shared with other text stay.
  BlankLines
}

///|
/// The engine's behaviour switches: what a missing key does, and how much
/// whitespace an action takes with it.
pub(all) struct TemplateOptions {
  missing_key : MissingKey
  trim : Trim
}

///|
/// The options a template is built with when none are asked for: a missing key is
/// nothing, and only the markers trim — what this engine has always done, and what
/// a template ported from Go expects.
pub let default_options : TemplateOptions = {
  missing_key: Zero,
  trim: Markers,
}

///|
/// The options Go's `text/template` spells as strings, read the same way:
/// `missingkey=zero`, `missingkey=default` (or `invalid`), `missingkey=error`, and
/// `trim=markers`, `trim=actions`, `trim=blanklines`. An unknown name is refused
/// rather than silently taken for the default.
pub fn parse_option(text : String) -> TemplateOptions raise Refused {
  let mut opts = default_options
  for part in @text.split_char(text, ',') {
    let one = @text.trim(part)
    if one == "" {
      continue
    }
    match @text.index_of_str(one, "=") {
      -1 => raise ParseError("option \"" + one + "\" is not `name=value`")
      at => {
        let name = @text.trim(one[0:at].to_owned()).to_lower()
        let value = @text.trim(one[at + 1:].to_owned()).to_lower()
        match name {
          "missingkey" =>
            opts = {
              ..opts,
              missing_key: match value {
                "zero" => Zero
                "default" | "invalid" => Literal
                "error" => Error
                _ =>
                  raise ParseError(
                    "missingkey=\"" + value + "\" is not zero, default or error",
                  )
              },
            }
          "trim" =>
            opts = {
              ..opts,
              trim: match value {
                "markers" | "none" => Markers
                "actions" => Actions
                "blanklines" | "blank-lines" => BlankLines
                _ =>
                  raise ParseError(
                    "trim=\"" +
                    value +
                    "\" is not markers, actions or blanklines",
                  )
              },
            }
          other => raise ParseError("unknown template option \"" + other + "\"")
        }
      }
    }
  }
  opts
}

///|
/// A pipeline function: it receives the already-evaluated argument list (with the
/// piped-in value, if any, appended last, mirroring Go) and returns a `Value`.
pub type FuncFn = (Array[Value]) -> Value raise Refused

// ── AST ──────────────────────────────────────────────────────────────────────

///|
priv enum Arg {
  Dot
  Field(Array[String])
  Var(String, Array[String])
  StrLit(String)
  IntLit(Int64)
  FloatLit(Double)
  BoolLit(Bool)
  NilLit
  Sub(Array[Command])
}

///|
priv struct Command {
  fn_ : String?
  args : Array[Arg]
}

///|
priv enum Node {
  Text(String)
  Action(Array[Command])
  Assign(String, Array[Command])
  IfNode(Array[Command], Array[Node], Array[Node])
  RangeNode(Array[Command], String?, String?, Array[Node], Array[Node])
  WithNode(Array[Command], Array[Node], Array[Node])
}

// ── Lexing: raw source → text / action pieces ────────────────────────────────

///|
priv enum Piece {
  PText(String)
  PAction(String)
}

///|
/// True when `w` is a value token (field, variable, literal, number) rather than
/// a bare function-name identifier.
fn is_value_word(w : String) -> Bool {
  if w.length() == 0 {
    return false
  }
  let c0 = w[0]
  if c0 == '.' || c0 == '$' {
    return true
  }
  if w == "true" || w == "false" || w == "nil" {
    return true
  }
  if @text.is_digit(c0) {
    return true
  }
  if (c0 == '-' || c0 == '+') && w.length() > 1 && @text.is_digit(w[1]) {
    return true
  }
  false
}

///|
fn parse_int_manual(w : String) -> Int64 raise Refused {
  let n = w.length()
  let mut i = 0
  let mut neg = false
  if n > 0 && (w[0] == '-' || w[0] == '+') {
    neg = w[0] == '-'
    i = 1
  }
  if i >= n {
    raise ParseError("malformed number '" + w + "'")
  }
  let mut v : Int64 = 0
  while i < n {
    let c = w[i]
    if !@text.is_digit(c) {
      raise ParseError("malformed integer '" + w + "'")
    }
    v = v * 10L + (c.to_int() - 48).to_int64()
    i += 1
  }
  if neg {
    -v
  } else {
    v
  }
}

///|
fn parse_double_manual(w : String) -> Double raise Refused {
  let n = w.length()
  let mut i = 0
  let mut neg = false
  if n > 0 && (w[0] == '-' || w[0] == '+') {
    neg = w[0] == '-'
    i = 1
  }
  let mut int_part = 0.0
  let mut saw_digit = false
  while i < n && @text.is_digit(w[i]) {
    int_part = int_part * 10.0 + (w[i].to_int() - 48).to_double()
    saw_digit = true
    i += 1
  }
  let mut frac = 0.0
  let mut scale = 1.0
  if i < n && w[i] == '.' {
    i += 1
    while i < n && @text.is_digit(w[i]) {
      scale = scale / 10.0
      frac = frac + (w[i].to_int() - 48).to_double() * scale
      saw_digit = true
      i += 1
    }
  }
  let mut value = int_part + frac
  if i < n && (w[i] == 'e' || w[i] == 'E') {
    i += 1
    let mut exp_neg = false
    if i < n && (w[i] == '-' || w[i] == '+') {
      exp_neg = w[i] == '-'
      i += 1
    }
    let mut exp = 0
    while i < n && @text.is_digit(w[i]) {
      exp = exp * 10 + (w[i].to_int() - 48)
      i += 1
    }
    let mut factor = 1.0
    for _k = 0; _k < exp; _k = _k + 1 {
      factor = factor * 10.0
    }
    value = if exp_neg { value / factor } else { value * factor }
  }
  if i != n || !saw_digit {
    raise ParseError("malformed number '" + w + "'")
  }
  if neg {
    -value
  } else {
    value
  }
}

///|
fn parse_number(w : String) -> Arg raise Refused {
  let mut is_float = false
  for i = 0; i < w.length(); i = i + 1 {
    let c = w[i]
    if c == '.' || c == 'e' || c == 'E' {
      is_float = true
    }
  }
  if is_float {
    FloatLit(parse_double_manual(w))
  } else {
    IntLit(parse_int_manual(w))
  }
}

///|
/// Classify a value word into an `Arg`; raises when it is actually a bare
/// function name (only valid as the first word of a command).
fn classify_value(w : String) -> Arg raise Refused {
  if w.length() == 0 {
    raise ParseError("empty token")
  }
  if w == "." {
    return Dot
  }
  let c0 = w[0]
  if c0 == '.' {
    let parts = @text.split_char(w[1:].to_owned(), '.')
    let chain : Array[String] = []
    for p in parts {
      if p != "" {
        chain.push(p)
      }
    }
    return Field(chain)
  }
  if w == "$" {
    return Var("", [])
  }
  if c0 == '$' {
    let parts = @text.split_char(w[1:].to_owned(), '.')
    let chain : Array[String] = []
    for i = 1; i < parts.length(); i = i + 1 {
      if parts[i] != "" {
        chain.push(parts[i])
      }
    }
    return Var(parts[0], chain)
  }
  if w == "true" {
    return BoolLit(true)
  }
  if w == "false" {
    return BoolLit(false)
  }
  if w == "nil" {
    return NilLit
  }
  if @text.is_digit(c0) ||
    ((c0 == '-' || c0 == '+') && w.length() > 1 && @text.is_digit(w[1])) {
    return parse_number(w)
  }
  raise ParseError(
    "unexpected identifier '" +
    w +
    "'; a function name is only valid as the first word of a command",
  )
}

///|
priv struct TokCursor {
  toks : Array[Tok]
  mut pos : Int32
}
