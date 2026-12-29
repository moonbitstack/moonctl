///|
/// Index just past the next `;` at or after `i` (used to skip a statement).
fn skip_to_semi(toks : Array[String], i : Int32) -> Int32 {
  let n = toks.length()
  let mut j = i
  while j < n && toks[j] != ";" {
    j = j + 1
  }
  j + 1
}

///|
/// Given `toks[i] == "{"`, index just past its matching `}` (brace-balanced).
fn skip_braced(toks : Array[String], i : Int32) -> Int32 {
  let n = toks.length()
  let mut depth = 0
  let mut j = i
  while j < n {
    if toks[j] == "{" {
      depth = depth + 1
    } else if toks[j] == "}" {
      depth = depth - 1
      if depth == 0 {
        return j + 1
      }
    }
    j = j + 1
  }
  j
}

///|
/// Parse a `message` block starting at `toks[start] == "message"`. Returns the
/// message and the index just past its closing `}`. Handles scalar/message
/// fields, `repeated`, `map<K, V>`, `optional`/`required`, and lifts each `oneof`
/// group into `oneofs`. Nested `message` / `enum` declarations are hoisted into
/// `out_messages` / `out_enums` (MoonBit has no nested types), by their simple
/// names; `reserved` and `option` lines are skipped.
fn parse_message(
  toks : Array[String],
  start : Int32,
  out_messages : Array[ProtoMessage],
  out_enums : Array[ProtoEnum],
) -> (ProtoMessage, Int32) {
  let n = toks.length()
  let name = if start + 1 < n { toks[start + 1] } else { "Unnamed" }
  let fields : Array[ProtoField] = []
  let oneofs : Array[ProtoOneof] = []
  let reserved_numbers : Array[Int32] = []
  let reserved_names : Array[String] = []
  let mut i = start + 2
  if i < n && toks[i] == "{" {
    i = i + 1
  }
  while i < n && toks[i] != "}" {
    let t = toks[i]
    if t == "option" {
      i = skip_to_semi(toks, i)
      continue
    }
    if t == "reserved" {
      let (nums, names, ni) = parse_reserved(toks, i)
      for v in nums {
        reserved_numbers.push(v)
      }
      for nm in names {
        reserved_names.push(nm)
      }
      i = ni
      continue
    }
    if t == "message" {
      let (nested, ni) = parse_message(toks, i, out_messages, out_enums)
      out_messages.push(nested)
      i = ni
      continue
    }
    if t == "enum" {
      let (nested, ni) = parse_enum(toks, i)
      out_enums.push(nested)
      i = ni
      continue
    }
    if t == "oneof" {
      let oneof_name = if i + 1 < n { toks[i + 1] } else { "oneof" }
      i = i + 2
      if i < n && toks[i] == "{" {
        i = i + 1
      }
      let variants : Array[ProtoField] = []
      while i < n && toks[i] != "}" {
        let (f, ni) = parse_field(toks, i)
        match f {
          Some(field) => variants.push(field)
          None => ()
        }
        i = ni
      }
      i = i + 1
      oneofs.push({ name: oneof_name, variants, })
      continue
    }
    let (f, ni) = parse_field(toks, i)
    match f {
      Some(field) => fields.push(field)
      None => ()
    }
    i = ni
  }
  i = i + 1
  ({ name, fields, oneofs, reserved_numbers, reserved_names, }, i)
}

///|
/// The names of `m`'s fields (oneof members included) that reuse a `reserved`
/// field number or name — protobuf forbids reusing either, and this surfaces an
/// accidental reuse. Empty when the message is clean.
pub fn proto_reserved_conflicts(m : ProtoMessage) -> Array[String] {
  let out : Array[String] = []
  fn check(f : ProtoField) -> Unit {
    if m.reserved_numbers.contains(f.number) ||
      m.reserved_names.contains(f.name) {
      out.push(f.name)
    }
  }

  for f in m.fields {
    check(f)
  }
  for o in m.oneofs {
    for v in o.variants {
      check(v)
    }
  }
  out
}

///|
/// Parse a single message field statement (`[repeated] Type name = N ;` or
/// `map<K, V> name = N ;`) starting at `i`; returns the field (or `None` if the
/// line is not a field) and the index just past its `;`.
fn parse_field(toks : Array[String], i : Int32) -> (ProtoField?, Int32) {
  let n = toks.length()
  if i >= n {
    return (None, n)
  }
  if toks[i] == "map" {
    let mut j = i + 1
    if j < n && toks[j] == "<" {
      j = j + 1
    }
    let k = if j < n { toks[j] } else { "string" }
    j = j + 1
    if j < n && toks[j] == "," {
      j = j + 1
    }
    let v = if j < n { toks[j] } else { "string" }
    j = j + 1
    if j < n && toks[j] == ">" {
      j = j + 1
    }
    let fname = if j < n { toks[j] } else { "field" }
    let number = if j + 2 < n && toks[j + 1] == "=" {
      proto_int(toks[j + 2])
    } else {
      0
    }
    let end = skip_to_semi(toks, j)
    let type_ = "Map[" + map_proto_type(k) + ", " + map_proto_type(v) + "]"
    let label = MapOf(key=k, value=v)
    return (Some({ name: fname, type_, proto: v, label, number, }), end)
  }
  let mut j = i
  let mut repeated = false
  if toks[j] == "repeated" {
    repeated = true
    j = j + 1
  } else if toks[j] == "optional" || toks[j] == "required" {
    j = j + 1
  }
  if j + 1 >= n {
    return (None, skip_to_semi(toks, i))
  }
  let ptype = toks[j]
  let fname = toks[j + 1]
  let number = if j + 3 < n && toks[j + 2] == "=" {
    proto_int(toks[j + 3])
  } else {
    0
  }
  let end = skip_to_semi(toks, j + 1)
  let mapped = map_proto_type(ptype)
  let type_ = if repeated { "Array[" + mapped + "]" } else { mapped }
  let label = if repeated { Repeated } else { Single }
  (Some({ name: fname, type_, proto: ptype, label, number, }), end)
}

///|
/// Parse a `service` block starting at `toks[start] == "service"`. Returns the
/// service and the index just past its closing `}`.
fn parse_service(toks : Array[String], start : Int32) -> (ProtoService, Int32) {
  let n = toks.length()
  let name = if start + 1 < n { toks[start + 1] } else { "Unnamed" }
  let rpcs : Array[Rpc] = []
  let mut i = start + 2
  if i < n && toks[i] == "{" {
    i = i + 1
  }
  while i < n && toks[i] != "}" {
    if toks[i] == "rpc" {
      let mname = if i + 1 < n { toks[i + 1] } else { "Unnamed" }
      let mut j = i + 2
      if j < n && toks[j] == "(" {
        j = j + 1
      }
      let mut client_streaming = false
      if j < n && toks[j] == "stream" {
        client_streaming = true
        j = j + 1
      }
      let request = if j < n { last_segment(toks[j]) } else { "Unit" }
      j = j + 1
      if j < n && toks[j] == ")" {
        j = j + 1
      }
      if j < n && toks[j] == "returns" {
        j = j + 1
      }
      if j < n && toks[j] == "(" {
        j = j + 1
      }
      let mut server_streaming = false
      if j < n && toks[j] == "stream" {
        server_streaming = true
        j = j + 1
      }
      let response = if j < n { last_segment(toks[j]) } else { "Unit" }
      j = j + 1
      if j < n && toks[j] == ")" {
        j = j + 1
      }
      rpcs.push({
        name: mname,
        request,
        response,
        client_streaming,
        server_streaming,
      })
      i = if j < n && toks[j] == "{" {
        skip_braced(toks, j)
      } else {
        skip_to_semi(toks, j)
      }
    } else if toks[i] == "option" {
      i = skip_to_semi(toks, i)
    } else {
      i = i + 1
    }
  }
  i = i + 1
  ({ name, rpcs, }, i)
}

///|
/// Parse a leading-digit integer token (an enum value's number), stopping at the
/// first non-digit; `0` when there are no digits. Handles a leading `-`.
fn proto_int(s : String) -> Int32 {
  let mut acc = 0
  let mut neg = false
  let mut k = 0
  if s.length() > 0 && s[0] == '-' {
    neg = true
    k = 1
  }
  while k < s.length() {
    let c = s[k].to_int()
    if c < 0x30 || c > 0x39 {
      break
    }
    acc = acc * 10 + (c - 0x30)
    k = k + 1
  }
  if neg {
    -acc
  } else {
    acc
  }
}

///|
/// Parse an `enum` block starting at `toks[start] == "enum"`. Returns the enum and
/// the index just past its closing `}`. Each `NAME = NUMBER ;` becomes a value;
/// `option` and `reserved` lines inside the block are skipped.
fn parse_enum(toks : Array[String], start : Int32) -> (ProtoEnum, Int32) {
  let n = toks.length()
  let name = if start + 1 < n { toks[start + 1] } else { "Unnamed" }
  let values : Array[ProtoEnumValue] = []
  let mut i = start + 2
  if i < n && toks[i] == "{" {
    i = i + 1
  }
  while i < n && toks[i] != "}" {
    let t = toks[i]
    if t == "option" || t == "reserved" {
      i = skip_to_semi(toks, i)
      continue
    }
    let mut j = i + 1
    if j < n && toks[j] == "=" {
      j = j + 1
    }
    let number = if j < n { proto_int(toks[j]) } else { 0 }
    values.push({ name: t, number, })
    i = skip_to_semi(toks, i)
  }
  i = i + 1
  ({ name, values, }, i)
}

///|
/// Parse a `reserved` statement starting at `toks[start] == "reserved"`: a list of
/// field numbers, `N to M` ranges (expanded), and quoted field names. Returns the
/// reserved numbers, the reserved names, and the index just past the `;`.
fn parse_reserved(
  toks : Array[String],
  start : Int32,
) -> (Array[Int32], Array[String], Int32) {
  let n = toks.length()
  let nums : Array[Int32] = []
  let names : Array[String] = []
  let mut i = start + 1
  while i < n && toks[i] != ";" {
    let t = toks[i]
    if t == "," {
      i = i + 1
      continue
    }
    if t.length() >= 2 && t[0] == '"' {
      names.push(t[1:t.length() - 1].to_owned())
      i = i + 1
      continue
    }
    let lo = proto_int(t)
    if i + 2 < n && toks[i + 1] == "to" {
      let hi = proto_int(toks[i + 2])
      for v = lo; v <= hi; v = v + 1 {
        nums.push(v)
      }
      i = i + 3
    } else {
      nums.push(lo)
      i = i + 1
    }
  }
  (nums, names, i + 1)
}
