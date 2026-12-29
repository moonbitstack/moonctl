///|
fn lines(s : String) -> Array[String] {
  let out : Array[String] = []
  let n = s.length()
  let mut start = 0
  for i = 0; i <= n; i = i + 1 {
    if i == n || s[i] == '\n' {
      out.push(s[start:i].to_owned())
      start = i + 1
    }
  }
  out
}

///|
/// Index of the first `ch` in `s` at or after `from`, or `-1` if absent.
pub fn index_of(s : String, ch : UInt16, from : Int32) -> Int32 {
  let n = s.length()
  for i = from; i < n; i = i + 1 {
    if s[i] == ch {
      return i
    }
  }
  -1
}

///|
/// `line` with any trailing `//` comment cut off. A `//` inside a quoted string or
/// a back-tick struct tag is left alone, so a route summary and a `json:"…"` tag
/// survive a commented line.
fn strip_comment(line : String) -> String {
  let n = line.length()
  let mut in_str = false
  let mut in_tag = false
  for i = 0; i < n; i = i + 1 {
    let c = line[i]
    if c == '"' && in_tag == false {
      in_str = in_str == false
    } else if c == '`' && in_str == false {
      in_tag = in_tag == false
    } else if c == '/' &&
      in_str == false &&
      in_tag == false &&
      i + 1 < n &&
      line[i + 1] == '/' {
      return line[0:i].to_owned()
    }
  }
  line
}

///|
/// `s` with one wrapping pair of double quotes removed.
fn unquote(s : String) -> String {
  let n = s.length()
  if n >= 2 && s[0] == '"' && s[n - 1] == '"' {
    s[1:n - 1].to_owned()
  } else {
    s
  }
}

///|
/// `s` without a trailing `{`, so `service greet{` names the service `greet`.
fn drop_brace(s : String) -> String {
  let n = s.length()
  if n > 0 && s[n - 1] == '{' {
    @text.trim(s[0:n - 1].to_owned())
  } else {
    s
  }
}

///|
/// `s` read as a non-negative decimal, or `None` when it is not one.
pub fn to_i64(s : String) -> Int64? {
  let n = s.length()
  if n == 0 {
    return None
  }
  let mut v : Int64 = 0
  for i = 0; i < n; i = i + 1 {
    if !@text.is_digit(s[i]) {
      return None
    }
    v = v * 10L + (s[i].to_int() - 48).to_int64()
  }
  Some(v)
}

///|
/// A group prefix joined onto a route path: `("/api/v1", "/ping")` → `/api/v1/ping`.
/// Surplus slashes on either side collapse, and an empty (or all-slash) prefix
/// leaves the path alone.
fn join_path(prefix : String, path : String) -> String {
  let mut end = prefix.length()
  while end > 0 && prefix[end - 1] == '/' {
    end = end - 1
  }
  let mut start = 0
  while start < end && prefix[start] == '/' {
    start = start + 1
  }
  if start >= end {
    return path
  }
  let head = "/" + prefix[start:end].to_owned()
  if path == "" || path == "/" {
    head
  } else if path[0] == '/' {
    head + path
  } else {
    head + "/" + path
  }
}

///|
/// Map a `.api` field type onto its MoonBit spelling (← goctl's Go type set):
/// scalars (`string`→`String`, `int`→`Int`, `int64`→`Int64`, …), slices
/// (`[]T`→`Array[T]`), and maps (`map[K]V`→`Map[K, V]`). An unrecognised name is
/// passed through verbatim, so a spec may already reference a MoonBit type or one
/// of its own `type` blocks.
fn map_type(raw : String) -> String {
  let t = @text.trim(raw)
  if @text.starts_with(t, "*") {
    return map_type(t[1:].to_owned()) + "?"
  }
  // a `?` a spec writes by hand — `string?` — marks the whole type optional, so it
  // is peeled off first and put back around whatever the type maps to
  if @text.ends_with(t, "?") && t.length() > 1 {
    return map_type(t[0:t.length() - 1].to_owned()) + "?"
  }
  if @text.starts_with(t, "[]") {
    return "Array[" + map_type(t[2:].to_owned()) + "]"
  }
  if @text.starts_with(t, "map[") {
    let close = index_of(t, ']', 4)
    if close > 4 {
      let key = t[4:close].to_owned()
      let value = t[close + 1:].to_owned()
      return "Map[" + map_type(key) + ", " + map_type(value) + "]"
    }
  }
  match t {
    "string" => "String"
    "bool" => "Bool"
    "int" | "int8" | "int16" | "int32" | "rune" => "Int32"
    "int64" => "Int64"
    "uint" | "uint8" | "uint16" | "uint32" => "UInt32"
    "uint64" => "UInt64"
    "byte" => "Byte"
    "bytes" => "Bytes"
    "float32" => "Float"
    "float" | "float64" | "double" => "Double"
    _ => t
  }
}

///|
/// Whitespace-split a line into tokens, keeping a `"quoted string"` as one token
/// (with the quotes stripped).
pub fn tokens(s : String) -> Array[String] {
  let out : Array[String] = []
  let n = s.length()
  let mut i = 0
  while i < n {
    while i < n && @text.is_ws(s[i]) {
      i = i + 1
    }
    if i >= n {
      break
    }
    if s[i] == '"' {
      let start = i + 1
      let mut j = start
      while j < n && s[j] != '"' {
        j = j + 1
      }
      out.push(s[start:j].to_owned())
      i = j + 1
    } else {
      let start = i
      while i < n && @text.is_ws(s[i]) == false {
        i = i + 1
      }
      out.push(s[start:i].to_owned())
    }
  }
  out
}
