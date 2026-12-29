///|
fn arg_at(xs : Array[Value], i : Int32, name : String) -> Value raise Refused {
  if i >= xs.length() {
    raise ExecError(name + ": missing argument")
  }
  xs[i]
}

///|
fn str_contains(hay : String, needle : String) -> Bool {
  let hn = hay.length()
  let nn = needle.length()
  if nn == 0 {
    return true
  }
  for i = 0; i + nn <= hn; i = i + 1 {
    let mut ok = true
    for j = 0; j < nn; j = j + 1 {
      if hay[i + j] != needle[j] {
        ok = false
        break
      }
    }
    if ok {
      return true
    }
  }
  false
}

///|
fn str_replace(s : String, old : String, new_ : String) -> String {
  if old.length() == 0 {
    return s
  }
  let sb = StringBuilder()
  let sn = s.length()
  let on = old.length()
  let mut i = 0
  while i < sn {
    if i + on <= sn {
      let mut ok = true
      for j = 0; j < on; j = j + 1 {
        if s[i + j] != old[j] {
          ok = false
          break
        }
      }
      if ok {
        sb.write_string(new_)
        i += on
        continue
      }
    }
    sb.write_char(s[i].to_int().unsafe_to_char())
    i += 1
  }
  sb.to_string()
}

///|
fn join_strings(parts : Array[String], sep : String) -> String {
  let sb = StringBuilder()
  for i = 0; i < parts.length(); i = i + 1 {
    if i > 0 {
      sb.write_string(sep)
    }
    sb.write_string(parts[i])
  }
  sb.to_string()
}

///|
fn title_case(s : String) -> String {
  let words = @text.split_char(s, ' ')
  let out : Array[String] = []
  for w in words {
    if w.length() == 0 {
      out.push(w)
    } else {
      out.push(w[0:1].to_owned().to_upper() + w[1:].to_owned().to_lower())
    }
  }
  join_strings(out, " ")
}

///|
fn val_num(v : Value) -> Double? {
  match v {
    Int(n) => Some(n.to_double())
    Float(f) => Some(f)
    _ => None
  }
}

///|
fn val_eq(a : Value, b : Value) -> Bool {
  match (a, b) {
    (Null, Null) => true
    (Bool(x), Bool(y)) => x == y
    (Str(x), Str(y)) => x == y
    (Int(x), Int(y)) => x == y
    (Float(x), Float(y)) => x == y
    (Int(x), Float(y)) => x.to_double() == y
    (Float(x), Int(y)) => x == y.to_double()
    _ => false
  }
}

///|
fn val_cmp(a : Value, b : Value) -> Int32 raise Refused {
  match (a, b) {
    (Str(x), Str(y)) => str_cmp(x, y)
    _ =>
      match (val_num(a), val_num(b)) {
        (Some(x), Some(y)) => if x < y { -1 } else if x > y { 1 } else { 0 }
        _ =>
          raise ExecError(
            "comparison requires two numbers or two strings of the same kind",
          )
      }
  }
}

///|
fn sprintf(fmt : String, args : Array[Value], start : Int32) -> String {
  let sb = StringBuilder()
  let mut ai = start
  let n = fmt.length()
  let mut i = 0
  while i < n {
    let c = fmt[i]
    if c == '%' && i + 1 < n {
      let v = fmt[i + 1]
      if v == '%' {
        sb.write_char('%')
        i += 2
      } else {
        let a = if ai < args.length() { args[ai] } else { Null }
        match v {
          's' | 'v' | 'd' => sb.write_string(to_output(a))
          't' =>
            sb.write_string(
              match a {
                Bool(b) => if b { "true" } else { "false" }
                _ => to_output(a)
              },
            )
          'q' => sb.write_string("\"" + to_output(a) + "\"")
          _ => {
            sb.write_char('%')
            sb.write_char(v.to_int().unsafe_to_char())
            ai -= 1
          }
        }
        ai += 1
        i += 2
      }
    } else {
      sb.write_char(c.to_int().unsafe_to_char())
      i += 1
    }
  }
  sb.to_string()
}

///|
/// The default function library: string helpers (`upper`, `lower`, `title`,
/// `trim`, `trimPrefix`, `trimSuffix`, `hasPrefix`, `hasSuffix`, `contains`,
/// `replace`), comparisons (`eq`, `ne`, `lt`, `le`, `gt`, `ge`), logic (`and`,
/// `or`, `not`), and `len`, `index`, `default`, `printf`, `print`, `println`.
/// String helpers put the operated-on value last so `{{.Name | trimPrefix "Get"}}`
/// pipelines read naturally.
fn default_funcs() -> Map[String, FuncFn] {
  let m : Map[String, FuncFn] = Map([])
  m["upper"] = xs => Str(to_output(arg_at(xs, 0, "upper")).to_upper())
  m["lower"] = xs => Str(to_output(arg_at(xs, 0, "lower")).to_lower())
  m["title"] = xs => Str(title_case(to_output(arg_at(xs, 0, "title"))))
  m["trim"] = xs => Str(@text.trim(to_output(arg_at(xs, 0, "trim"))))
  m["trimPrefix"] = xs => {
    let prefix = to_output(arg_at(xs, 0, "trimPrefix"))
    let s = to_output(arg_at(xs, 1, "trimPrefix"))
    Str(
      if @text.starts_with(s, prefix) {
        s[prefix.length():].to_owned()
      } else {
        s
      },
    )
  }
  m["trimSuffix"] = xs => {
    let suffix = to_output(arg_at(xs, 0, "trimSuffix"))
    let s = to_output(arg_at(xs, 1, "trimSuffix"))
    Str(
      if @text.ends_with(s, suffix) {
        s[0:s.length() - suffix.length()].to_owned()
      } else {
        s
      },
    )
  }
  m["hasPrefix"] = xs => {
    Bool(
      @text.starts_with(
        to_output(arg_at(xs, 1, "hasPrefix")),
        to_output(arg_at(xs, 0, "hasPrefix")),
      ),
    )
  }
  m["hasSuffix"] = xs => {
    Bool(
      @text.ends_with(
        to_output(arg_at(xs, 1, "hasSuffix")),
        to_output(arg_at(xs, 0, "hasSuffix")),
      ),
    )
  }
  m["contains"] = xs => {
    Bool(
      str_contains(
        to_output(arg_at(xs, 1, "contains")),
        to_output(arg_at(xs, 0, "contains")),
      ),
    )
  }
  m["replace"] = xs => {
    Str(
      str_replace(
        to_output(arg_at(xs, 2, "replace")),
        to_output(arg_at(xs, 0, "replace")),
        to_output(arg_at(xs, 1, "replace")),
      ),
    )
  }
  m["eq"] = xs => {
    if xs.length() < 2 {
      raise ExecError("eq: needs at least two arguments")
    }
    let a = xs[0]
    let mut found = false
    for i = 1; i < xs.length(); i = i + 1 {
      if val_eq(a, xs[i]) {
        found = true
      }
    }
    Bool(found)
  }
  m["ne"] = xs => Bool(!val_eq(arg_at(xs, 0, "ne"), arg_at(xs, 1, "ne")))
  m["lt"] = xs => Bool(val_cmp(arg_at(xs, 0, "lt"), arg_at(xs, 1, "lt")) < 0)
  m["le"] = xs => Bool(val_cmp(arg_at(xs, 0, "le"), arg_at(xs, 1, "le")) <= 0)
  m["gt"] = xs => Bool(val_cmp(arg_at(xs, 0, "gt"), arg_at(xs, 1, "gt")) > 0)
  m["ge"] = xs => Bool(val_cmp(arg_at(xs, 0, "ge"), arg_at(xs, 1, "ge")) >= 0)
  m["and"] = xs => {
    if xs.length() == 0 {
      raise ExecError("and: needs at least one argument")
    }
    let mut result = xs[0]
    let mut done = false
    for x in xs {
      if !done {
        result = x
        if !truthy(x) {
          done = true
        }
      }
    }
    result
  }
  m["or"] = xs => {
    if xs.length() == 0 {
      raise ExecError("or: needs at least one argument")
    }
    let mut result = xs[0]
    let mut done = false
    for x in xs {
      if !done {
        result = x
        if truthy(x) {
          done = true
        }
      }
    }
    result
  }
  m["not"] = xs => Bool(!truthy(arg_at(xs, 0, "not")))
  m["len"] = xs => {
    let v = arg_at(xs, 0, "len")
    let n = match v {
      Str(s) => s.length()
      List(l) => l.length()
      Dict(d) => d.length()
      Null => 0
      _ => raise ExecError("len: value has no length")
    }
    Int(n.to_int64())
  }
  m["index"] = xs => {
    if xs.length() < 1 {
      raise ExecError("index: needs at least one argument")
    }
    let mut cur = xs[0]
    for i = 1; i < xs.length(); i = i + 1 {
      let k = xs[i]
      cur = match cur {
        List(l) =>
          match k {
            Int(n) =>
              if n >= 0L && n < l.length().to_int64() {
                l[n.to_int()]
              } else {
                Null
              }
            _ => raise ExecError("index: list index must be an integer")
          }
        Dict(d) =>
          match k {
            Str(s) =>
              match d.get(s) {
                Some(x) => x
                None => Null
              }
            _ => raise ExecError("index: map key must be a string")
          }
        _ => raise ExecError("index: value cannot be indexed")
      }
    }
    cur
  }
  m["default"] = xs => {
    let d = arg_at(xs, 0, "default")
    let v = arg_at(xs, 1, "default")
    if truthy(v) {
      v
    } else {
      d
    }
  }
  m["printf"] = xs => Str(sprintf(to_output(arg_at(xs, 0, "printf")), xs, 1))
  m["print"] = xs => {
    let sb = StringBuilder()
    for x in xs {
      sb.write_string(to_output(x))
    }
    Str(sb.to_string())
  }
  m["println"] = xs => {
    let sb = StringBuilder()
    for x in xs {
      sb.write_string(to_output(x))
    }
    sb.write_string("\n")
    Str(sb.to_string())
  }
  m
}

// ── Public API ───────────────────────────────────────────────────────────────
