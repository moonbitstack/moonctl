///|
fn emit_decode(e : Emit, m : ProtoMessage, enums : Array[String]) -> Unit {
  e.line("///|")
  e.open(
    "pub fn " +
    m.name +
    "::decode(bytes : Bytes) -> " +
    m.name +
    " raise @wire.Refused {",
  )
  e.line("let r = @wire.Reader::new(bytes)")
  for f in m.fields {
    let (binding, init) = match f.label {
      Single => ("let mut ", zero_of(wire_of(f.proto, enums)))
      Repeated => ("let ", "[]")
      MapOf(..) => ("let ", "Map([])")
    }
    e.line(binding + f.name + " : " + field_type(f, enums) + " = " + init)
  }
  for o in m.oneofs {
    e.line(
      "let mut " + o.name + " : " + m.name + cap_first(o.name) + "? = None",
    )
  }
  e.open("while !r.eof() {")
  e.line("let (field, wt) = r.read_tag()")
  e.open("match field {")
  for f in m.fields {
    let n = f.number.to_string()
    let wire = wire_of(f.proto, enums)
    match f.label {
      Single =>
        match wire {
          MessageOf(_) =>
            e.line(
              n + " => " + f.name + " = Some(" + read_expr(wire, "r") + ")",
            )
          _ => e.line(n + " => " + f.name + " = " + read_expr(wire, "r"))
        }
      Repeated =>
        if raw_stmt(wire, "x", "w") is Some(_) {
          e.open(n + " =>")
          e.open("if wt is LengthDelimited {")
          e.line("let packed = @wire.Reader::new(r.read_len_delim())")
          e.open("while !packed.eof() {")
          e.line(f.name + ".push(" + read_expr(wire, "packed") + ")")
          e.close("}")
          e.close("} else {")
          e.depth += 1
          e.line(f.name + ".push(" + read_expr(wire, "r") + ")")
          e.close("}")
          e.depth -= 1
        } else {
          e.line(n + " => " + f.name + ".push(" + read_expr(wire, "r") + ")")
        }
      MapOf(key~, value~) => {
        let kw = wire_of(key, enums)
        let vw = wire_of(value, enums)
        let vzero = match vw {
          MessageOf(name) => name + "::decode(b\"\")"
          _ => zero_of(vw)
        }
        e.open(n + " => {")
        e.line("let entry = @wire.Reader::new(r.read_len_delim())")
        e.line("let mut k = " + zero_of(kw))
        e.line("let mut x = " + vzero)
        e.open("while !entry.eof() {")
        e.open("match entry.read_tag() {")
        e.line("(1, _) => k = " + read_expr(kw, "entry"))
        e.line("(2, _) => x = " + read_expr(vw, "entry"))
        e.line("(_, other) => entry.skip(other)")
        e.close("}")
        e.close("}")
        e.line(f.name + "[k] = x")
        e.close("}")
      }
    }
  }
  for o in m.oneofs {
    let ename = m.name + cap_first(o.name)
    for variant in o.variants {
      let value = read_expr(wire_of(variant.proto, enums), "r")
      e.line(
        variant.number.to_string() +
        " => " +
        o.name +
        " = Some(" +
        ename +
        "::" +
        cap_first(variant.name) +
        "(" +
        value +
        "))",
      )
    }
  }
  e.line("_ => r.skip(wt)")
  e.close("}")
  e.close("}")
  let names = m.fields.map(f => f.name)
  for o in m.oneofs {
    names.push(o.name)
  }
  e.line(m.name + "::{ " + names.join(", ") + " }")
  e.close("}")
  e.line("")
}

///|
/// One `@moonrpc.Handler` for `r`, decoding requests and encoding replies around
/// the typed handler; a request that fails to decode ends the call with
/// `InvalidArgument`.
fn emit_handler(e : Emit, path : String, r : Rpc) -> Unit {
  let call = "(self." + @text.to_snake(r.name) + ")"
  let fail = "ctx.fail(status.code(), status.name())"
  let bad = "ctx.fail(@moonrpc.Status::InvalidArgument.code(), err.to_string())"
  let decode = r.request + "::decode(raw)"
  let reply = if r.server_streaming {
    "replies.map(reply => reply.encode())"
  } else {
    "reply.encode()"
  }
  let ok = if r.server_streaming { "Ok(replies)" } else { "Ok(reply)" }
  let none = if r.server_streaming { "[]" } else { "b\"\"" }
  let key = "handlers[" + @text.quote(path) + "] = "
  match (r.client_streaming, r.server_streaming) {
    (false, _) => {
      let kind = if r.server_streaming { "ServerStreaming" } else { "Unary" }
      e.open(key + kind + "((ctx, raw) => {")
      e.line(
        "let req = " +
        decode +
        " catch { err => { " +
        bad +
        "; return " +
        none +
        " } }",
      )
      e.open("match " + call + "(req) {")
      e.line(ok + " => " + reply)
      e.line("Err(status) => { " + fail + "; " + none + " }")
      e.close("}")
      e.close("})")
    }
    (true, false) => {
      e.open(key + "ClientStreaming((ctx, raws) => {")
      e.line("let reqs : Array[" + r.request + "] = []")
      e.open("for raw in raws {")
      e.line(
        "reqs.push(" +
        decode +
        " catch { err => { " +
        bad +
        "; return b\"\" } })",
      )
      e.close("}")
      e.open("match " + call + "(reqs) {")
      e.line("Ok(reply) => reply.encode()")
      e.line("Err(status) => { " + fail + "; b\"\" }")
      e.close("}")
      e.close("})")
    }
    (true, true) => {
      e.open(key + "Bidi(ctx => {")
      e.line("let reqs : Array[" + r.request + "] = []")
      e.line("let mut broken = false")
      e.open("{")
      e.open("on_message: raw => {")
      e.line("if broken { return [] }")
      e.line(
        "reqs.push(" +
        decode +
        " catch { err => { broken = true; " +
        bad +
        "; return [] } })",
      )
      e.line("[]")
      e.close("},")
      e.open("on_end: () => {")
      e.line("if broken { return [] }")
      e.open("match " + call + "(reqs) {")
      e.line("Ok(replies) => replies.map(reply => reply.encode())")
      e.line("Err(status) => { " + fail + "; [] }")
      e.close("}")
      e.close("},")
      e.close("}")
      e.close("})")
    }
  }
}

///|
fn emit_handlers(e : Emit, full : String, s : ProtoService) -> Unit {
  e.line("///|")
  e.line(
    "/// Every RPC of `" +
    full +
    "` keyed by its `:path`, ready for `GrpcServer`.",
  )
  e.open(
    "pub fn " +
    s.name +
    "Server::handlers(self : " +
    s.name +
    "Server) -> Map[String, @moonrpc.Handler] {",
  )
  e.line("let handlers : Map[String, @moonrpc.Handler] = Map([])")
  for r in s.rpcs {
    emit_handler(e, "/" + full + "/" + r.name, r)
  }
  e.line("handlers")
  e.close("}")
  e.line("")
}

///|
/// The MoonBit type a field is declared with: a singular message is optional.
fn field_type(f : ProtoField, enums : Array[String]) -> String {
  match (f.label, wire_of(f.proto, enums)) {
    (Single, MessageOf(name)) => name + "?"
    _ => f.type_
  }
}

///|
/// Encoders and decoders for every message in `proto`, and a handler table per
/// service.
fn codecs(proto : Proto) -> String {
  let enums = proto.enums.map(x => x.name)
  let e = Emit::new()
  for m in proto.messages {
    emit_encode(e, m, enums)
    emit_decode(e, m, enums)
  }
  for s in proto.services {
    let full = if proto.package_ == "" {
      s.name
    } else {
      proto.package_ + "." + s.name
    }
    emit_handlers(e, full, s)
  }
  e.out.to_string()
}
