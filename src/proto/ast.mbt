///|
/// Join `parts` with `", "` — the codegen workhorse for column/argument lists.
pub fn commas(parts : Array[String]) -> String {
  let mut out = ""
  for i = 0; i < parts.length(); i = i + 1 {
    if i > 0 {
      out = out + ", "
    }
    out = out + parts[i]
  }
  out
}

///|
/// Map a protobuf scalar type onto its MoonBit spelling (proto3 scalar set). An
/// unrecognised name is a message/enum reference; a qualified reference
/// (`Outer.Inner`, `pkg.Message`) resolves to its last segment — the simple name
/// nested types are hoisted under and top-level types are generated as.
fn map_proto_type(raw : String) -> String {
  match raw {
    "double" => "Double"
    "float" => "Float"
    "int32" | "sint32" | "sfixed32" => "Int32"
    "int64" | "sint64" | "sfixed64" => "Int64"
    "uint32" | "fixed32" => "UInt32"
    "uint64" | "fixed64" => "UInt64"
    "bool" => "Bool"
    "string" => "String"
    "bytes" => "Bytes"
    _ => last_segment(raw)
  }
}

///|
/// The part of a dotted name after its last `.` (`Outer.Inner` -> `Inner`); the
/// whole string when there is no `.`.
fn last_segment(s : String) -> String {
  let mut idx = -1
  for i = 0; i < s.length(); i = i + 1 {
    if s[i] == '.' {
      idx = i
    }
  }
  if idx >= 0 {
    s[idx + 1:].to_owned()
  } else {
    s
  }
}

///|
/// Whether a field holds one value, a list, or a map with proto key and value
/// types.
#derive(Eq, Debug)
pub(all) enum Label {
  Single
  Repeated
  MapOf(key~ : String, value~ : String)
}

///|
pub extend Label with Debug::{to_repr}

///|
pub extend Label with Eq::{not_equal, equal}

///|
/// One field of a protobuf `message`: its name, its MoonBit type (`repeated` is
/// `Array[T]`, `map<K, V>` is `Map[K, V]`), its proto element type as written,
/// its label and its wire number.
pub(all) struct ProtoField {
  name : String
  type_ : String
  proto : String
  label : Label
  number : Int32
}

///|
/// A protobuf `oneof` group: its name and the members (exactly one may be set).
/// Generated into a MoonBit enum — the faithful equivalent of the "exactly one"
/// invariant, which flattening to optional fields would lose.
pub(all) struct ProtoOneof {
  name : String
  variants : Array[ProtoField]
}

///|
/// A protobuf `message` declaration, generated into a MoonBit struct. `oneof`
/// groups are lifted out of `fields` into `oneofs`; `reserved` field numbers and
/// names are recorded so a reused one can be caught.
pub(all) struct ProtoMessage {
  name : String
  fields : Array[ProtoField]
  oneofs : Array[ProtoOneof]
  reserved_numbers : Array[Int32]
  reserved_names : Array[String]
}

///|
/// Capitalise the first letter (a protobuf `field_name` becomes a MoonBit enum
/// variant `Field_name`, which must start uppercase).
fn cap_first(s : String) -> String {
  if s.length() == 0 {
    return s
  }
  let c = s[0].to_int()
  if c >= 0x61 && c <= 0x7A {
    (c - 0x20).to_byte().to_char().to_string() + s[1:].to_owned()
  } else {
    s
  }
}

///|
/// One value of a protobuf `enum`: its name and its integer number.
pub(all) struct ProtoEnumValue {
  name : String
  number : Int32
}

///|
/// A protobuf `enum` declaration, generated into a MoonBit enum plus an integer
/// mapping (proto3 enums are int-backed, and the value numbered `0` is the
/// default).
pub(all) struct ProtoEnum {
  name : String
  values : Array[ProtoEnumValue]
}

///|
/// One `rpc` method of a service: its name, request and response message names,
/// and whether either side is a `stream` (client/server/bidi streaming).
pub(all) struct Rpc {
  name : String
  request : String
  response : String
  client_streaming : Bool
  server_streaming : Bool
}

///|
/// A protobuf `service` declaration and its RPC methods.
pub(all) struct ProtoService {
  name : String
  rpcs : Array[Rpc]
}

///|
/// A parsed `.proto` file: its `package` (empty when none) and the services and
/// messages it declares.
pub(all) struct Proto {
  package_ : String
  services : Array[ProtoService]
  messages : Array[ProtoMessage]
  enums : Array[ProtoEnum]
}

///|
/// Tokenise a `.proto` source: whitespace-separated words plus the single-char
/// punctuation `{ } ( ) < > ; = ,` as their own tokens, with `//` line comments
/// and `/* … */` block comments stripped and `"…"` string literals kept whole.
fn proto_tokens(src : String) -> Array[String] {
  let out : Array[String] = []
  let n = src.length()
  let mut i = 0
  while i < n {
    let c = src[i]
    if @text.is_ws(c) {
      i = i + 1
      continue
    }
    if c == '/' && i + 1 < n && src[i + 1] == '/' {
      while i < n && src[i] != '\n' {
        i = i + 1
      }
      continue
    }
    if c == '/' && i + 1 < n && src[i + 1] == '*' {
      i = i + 2
      while i + 1 < n && !(src[i] == '*' && src[i + 1] == '/') {
        i = i + 1
      }
      i = i + 2
      continue
    }
    if c == '"' {
      let start = i
      i = i + 1
      while i < n && src[i] != '"' {
        i = i + 1
      }
      i = i + 1
      out.push(src[start:i].to_owned())
      continue
    }
    if c == '{' ||
      c == '}' ||
      c == '(' ||
      c == ')' ||
      c == '<' ||
      c == '>' ||
      c == ';' ||
      c == '=' ||
      c == ',' {
      out.push(src[i:i + 1].to_owned())
      i = i + 1
      continue
    }
    let start = i
    while i < n {
      let d = src[i]
      if @text.is_ws(d) ||
        d == '{' ||
        d == '}' ||
        d == '(' ||
        d == ')' ||
        d == '<' ||
        d == '>' ||
        d == ';' ||
        d == '=' ||
        d == ',' ||
        d == '"' {
        break
      }
      i = i + 1
    }
    out.push(src[start:i].to_owned())
  }
  out
}
