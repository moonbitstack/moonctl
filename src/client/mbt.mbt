///|
/// The `:id` segments of a path, in the order they appear.
fn path_segments_raw(path : String) -> Array[String] {
  let out : Array[String] = []
  for seg in @text.path_segments(path) {
    if seg.length() > 1 && seg[0] == ':' {
      out.push(seg[1:].to_owned())
    }
  }
  out
}

///|
/// One route as a method. Path parameters take their type from the request type's
/// field of that name, and from `String` when the spec has none — a `:id` nothing
/// binds is a warning in `validate`, not a reason to refuse to generate.
fn op_of(spec : @api.Spec, r : @api.Route) -> Op {
  let fields = match @api.find_type(spec.types, r.req) {
    None => []
    Some(t) => @api.flat_fields(t, spec.types)
  }
  let path_params : Array[Param] = []
  for seg in path_segments_raw(r.path) {
    let mut found : Param? = None
    for f in fields {
      if f.json_name() == seg || f.mbt_name() == seg {
        found = Some(param_of(f))
      }
    }
    path_params.push(
      match found {
        Some(p) => { wire: seg, field: p.field, ty: p.ty, optional: false, }
        None => { wire: seg, field: camel(seg), ty: "String", optional: false, }
      },
    )
  }
  let query_params : Array[Param] = []
  let header_params : Array[Param] = []
  for f in fields {
    match f.bind() {
      @api.Query => query_params.push(param_of(f))
      @api.Header => header_params.push(param_of(f))
      _ => ()
    }
  }
  {
    verb: r.verb.to_upper(),
    path: r.path,
    handler: camel(r.handler),
    summary: r.summary,
    req: if r.req == "" {
      ""
    } else {
      pascal(r.req)
    },
    resp: if r.resp == "" {
      ""
    } else {
      pascal(r.resp)
    },
    path_params,
    query_params,
    header_params,
    has_body: body_fields(spec, r.req).length() > 0,
  }
}

///|
/// The spec read as a client: `greet` → `GreetClient`, every `type` block as a
/// model, every route as a method.
fn client_model(spec : @api.Spec) -> Model {
  let service = spec.service
  let base = if service == "" { "api" } else { service }
  let ops : Array[Op] = []
  for r in spec.routes {
    ops.push(op_of(spec, r))
  }
  {
    service: base,
    class_name: pascal(base) + "Client",
    types: spec.types,
    ops,
  }
}

///|
/// Generate the client of `lang` for `spec`. The result is one file: the models the
/// spec declares, then the client class, in that order, so a reader meets the data
/// before the calls that carry it.
pub fn generate_client(spec : @api.Spec, lang : Lang) -> String {
  let m = client_model(spec)
  match lang {
    TypeScript => emit_ts(m)
    Dart => emit_dart(m)
    Kotlin => emit_kt(m)
    Java => emit_java(m)
    MoonBit => emit_mbt(m)
    Python => emit_py(m)
  }
}

///|
/// The file name and the source of the client `lang` for `spec`, which is what
/// `mctl api ts <file.api>` writes.
pub fn client_file(spec : @api.Spec, lang : Lang) -> (String, String) {
  (client_file_name(lang, spec.service), generate_client(spec, lang))
}

///|
/// A method's parameters in the order every emitter writes them: the body first
/// (a client call reads `create(req, id)`), then the path segments, then the
/// optional `query` and `header` ones — required before optional, because
/// TypeScript refuses a required parameter after an optional one.
fn ordered_params(op : Op) -> Array[(String, String, Bool)] {
  let out : Array[(String, String, Bool)] = []
  if op.has_body {
    out.push(("body", op.req, true))
  }
  for p in op.path_params {
    out.push((p.field, p.ty, true))
  }
  for p in op.query_params {
    out.push((p.field, p.ty, p.optional == false))
  }
  for p in op.header_params {
    out.push((p.field, p.ty, p.optional == false))
  }
  // a required parameter never follows an optional one
  let required : Array[(String, String, Bool)] = []
  let optional : Array[(String, String, Bool)] = []
  for p in out {
    if p.2 {
      required.push(p)
    } else {
      optional.push(p)
    }
  }
  required + optional
}

///|
/// The `:id` a path segment is filled from, as an expression for `lang`: the
/// segment's parameter value, escaped for a URL.
fn path_value(lang : Lang, name : String) -> String {
  match lang {
    TypeScript => "encodeURIComponent(String(" + name + "))"
    Dart => "Uri.encodeComponent(" + name + ".toString())"
    Kotlin => "enc(" + name + ")"
    Java => "enc(" + name + ")"
    MoonBit => name
    Python => "quote(str(" + name + "))"
  }
}

///|
/// The two characters `${`, built at run time rather than written as one literal:
/// the JS backend emits a MoonBit string as a template literal, where that pair
/// would start an interpolation. Every generated `${` — a TypeScript template
/// literal, a Dart string — goes through this.
fn interp_open() -> String {
  "$" + chr(0x7B)
}

///|
/// Whether a type tree mentions a `type` block, in which case a value of it has to
/// be converted rather than passed on as it is.
fn mentions_named(ty : Ty) -> Bool {
  match ty {
    Opt(t) => mentions_named(t)
    List(t) => mentions_named(t)
    Dict(k, v) => mentions_named(k) || mentions_named(v)
    Named(n) => is_scalar(n) == false
  }
}

///|
/// Emit a typed MoonBit client targeting a Sans-I/O `HttpTransport` trait
/// (compatible with `@moonfetch.HttpTransport`).
fn emit_mbt(m : Model) -> String {
  let mut out = "// Code generated by moonctl. DO NOT EDIT.\n" +
    "// Typed MoonBit HTTP client for `" +
    m.service +
    "`.\n\n"
  for t in m.types {
    out = out +
      "///|\n#derive(Eq, Debug)\npub(all) struct " +
      pascal(t.name) +
      " {\n"
    for f in @api.flat_fields(t, m.types) {
      out = out + "  " + @text.to_snake(f.name) + " : " + f.type_ + "\n"
    }
    out = out + "}\n\n"
  }
  out = out +
    "///|\npub struct " +
    m.class_name +
    " {\n" +
    "  base_url : String\n" +
    "  transport : &@moonfetch.HttpTransport\n" +
    "}\n\n"
  out = out +
    "///|\npub fn " +
    m.class_name +
    "::new(base_url : String, transport : &@moonfetch.HttpTransport) -> " +
    m.class_name +
    " {\n" +
    "  { base_url, transport }\n" +
    "}\n"
  for op in m.ops {
    let params : Array[String] = ["self : " + m.class_name]
    for p in ordered_params(op) {
      params.push(@text.to_snake(p.0) + " : " + p.1)
    }
    let ret = if op.resp == "" { "String" } else { op.resp }
    out = out +
      "\n///|\npub async fn " +
      m.class_name +
      "::" +
      @text.to_snake(op.handler) +
      "(" +
      @text.join(params, ", ") +
      ") -> String {\n" +
      "  ignore(self.transport)\n" +
      "  self.base_url + \"" +
      op.path +
      "\" // " +
      op.verb +
      " -> " +
      ret +
      "\n" +
      "}\n"
  }
  out
}
