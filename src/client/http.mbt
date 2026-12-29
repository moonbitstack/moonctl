// The Java emitter. Java allows one public top-level type per file, so the whole
// client is one public class: the two ports, the exception, the models and the
// calls are nested inside it, and a caller names them `GreetClient.User`. That is
// the price of a single generated file that `javac` accepts as it stands; the
// alternative is one file per model, which buries the route table a reader came
// for.
//
// JSON is the caller's, as in Kotlin: a `Codec` port takes a value and returns
// text, so Jackson, Gson or a hand-rolled reader all fit and the generated client
// needs no dependency.

///|
/// The Java type a MoonBit one maps to. Every leaf is boxed: generics cannot hold a
/// primitive, and a boxed field is the one spelling that works in a field, in a
/// `List` and in a parameter alike.
fn java_ty(ty : Ty) -> String {
  match ty {
    Opt(t) => java_ty(t)
    List(t) => "List<" + java_ty(t) + ">"
    Dict(k, v) =>
      match k {
        Named(n) =>
          "Map<" +
          (if n == "String" { "String" } else { "Long" }) +
          ", " +
          java_ty(v) +
          ">"
        _ => "Map<String, " + java_ty(v) + ">"
      }
    Named(n) =>
      match n {
        "String" | "Bytes" => "String"
        "Bool" => "Boolean"
        "Int" | "Int32" | "UInt" | "UInt32" | "Byte" => "Integer"
        "Int64" | "UInt64" => "Long"
        "Float" => "Float"
        "Double" => "Double"
        "Json" | "Unit" => "Object"
        _ => pascal(n)
      }
  }
}

///|
/// The plain Java type of a parameter that cannot be left out: a `long` rather than
/// a `Long`, so a required argument is a required argument at the call site too.
fn java_param_ty(ty : Ty, required : Bool) -> String {
  if required == false {
    return java_ty(ty)
  }
  match ty {
    Named(n) =>
      match n {
        "Bool" => "boolean"
        "Int" | "Int32" | "UInt" | "UInt32" | "Byte" => "int"
        "Int64" | "UInt64" => "long"
        "Float" => "float"
        "Double" => "double"
        _ => java_ty(ty)
      }
    _ => java_ty(ty)
  }
}

///|
/// The expression that reads `expr` — an `Object` out of the codec — as one value of
/// `ty`. Containers are cast, not walked: their elements were already read by the
/// loop that called this.
fn java_atom(ty : Ty, expr : String) -> String {
  match ty {
    Opt(t) => java_atom(t, expr)
    List(_) | Dict(_, _) => "(" + java_ty(ty) + ") " + expr
    Named(n) =>
      match n {
        "String" | "Bytes" => "(String) " + expr
        "Bool" => "(Boolean) " + expr
        "Int" | "Int32" | "UInt" | "UInt32" | "Byte" =>
          "((Number) " + expr + ").intValue()"
        "Int64" | "UInt64" => "((Number) " + expr + ").longValue()"
        "Float" => "((Number) " + expr + ").floatValue()"
        "Double" => "((Number) " + expr + ").doubleValue()"
        "Json" | "Unit" => expr
        _ => pascal(n) + ".fromWire(asMap(" + expr + "))"
      }
  }
}

///|
/// The statements that fill one field of a model out of the wire map, walking a
/// list or a map element by element so the element type stays checked.
fn java_decode_field(f : @api.Field) -> Array[String] {
  let ty = field_ty(f)
  let key = "\"" + f.json_name() + "\""
  let field = camel(f.json_name())
  match ty {
    List(t) => {
      let out : Array[String] = []
      out.push("            if (m.get(" + key + ") != null) {")
      out.push("                for (Object e : asList(m.get(" + key + "))) {")
      out.push(
        "                    out." + field + ".add(" + java_atom(t, "e") + ");",
      )
      out.push("                }")
      out.push("            }")
      out
    }
    Dict(_, v) => {
      let out : Array[String] = []
      out.push("            if (m.get(" + key + ") != null) {")
      out.push(
        "                for (Map.Entry<String, Object> e : asMap(m.get(" +
        key +
        ")).entrySet()) {",
      )
      out.push(
        "                    out." +
        field +
        ".put(e.getKey(), " +
        java_atom(v, "e.getValue()") +
        ");",
      )
      out.push("                }")
      out.push("            }")
      out
    }
    _ => {
      let out : Array[String] = []
      out.push("            if (m.get(" + key + ") != null) {")
      out.push(
        "                out." +
        field +
        " = " +
        java_atom(ty, "m.get(" + key + ")") +
        ";",
      )
      out.push("            }")
      out
    }
  }
}

///|
/// One model: public fields, a `fromWire` that reads the codec's map, and the
/// imports a `List` or a `Map` field needs already initialised so a caller can add
/// to it without a null check.
fn java_type(t : @api.TypeDef, types : Array[@api.TypeDef]) -> Array[String] {
  let out : Array[String] = []
  let name = pascal(t.name)
  let fields = @api.flat_fields(t, types)
  out.push("    /** One `" + t.name + "` of the spec. */")
  out.push("    public static final class " + name + " {")
  for f in fields {
    let ty = field_ty(f)
    let init = match ty {
      List(_) => " = new ArrayList<>()"
      Dict(_, _) => " = new LinkedHashMap<>()"
      _ => ""
    }
    out.push(
      "        public " + java_ty(ty) + " " + camel(f.json_name()) + init + ";",
    )
  }
  out.push("")
  out.push(
    "        public static " + name + " fromWire(Map<String, Object> m) {",
  )
  if fields.length() == 0 {
    out.push("            return new " + name + "();")
  } else {
    out.push("            " + name + " out = new " + name + "();")
    for f in fields {
      for line in java_decode_field(f) {
        out.push(line)
      }
    }
    out.push("            return out;")
  }
  out.push("        }")
  out.push("    }")
  out.push("")
  out
}

///|
/// The path a method requests, as one Java string concatenation.
fn java_path(op : Op) -> String {
  let parts : Array[String] = []
  let mut lit = ""
  for seg in @text.path_segments(op.path) {
    if seg.length() > 0 && seg[0] == ':' {
      if lit != "" {
        parts.push("\"" + lit + "/\"")
        lit = ""
      }
      parts.push("enc(" + camel(seg[1:].to_owned()) + ")")
    } else {
      lit = lit + "/" + seg
    }
  }
  if lit != "" {
    parts.push("\"" + lit + "\"")
  }
  if parts.length() == 0 {
    return "\"/\""
  }
  parts.join(" + ")
}
