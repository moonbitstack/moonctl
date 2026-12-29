///|
/// Unified multi-spec intermediate representation (`M + N` compiler hub).
/// Every input IDL (`.api`, `.proto`, OpenAPI 3.1, GraphQL SDL, SQL DDL) maps
/// into `ServiceIr`, and every emitter consumes `ServiceIr` without knowing
/// which frontend produced it.
#derive(Eq, Debug)
pub(all) struct IrOperation {
  name : String
  verb : String
  path : String
  input : String
  output : String
  stream : Bool
  summary : String
}

///|
/// A normalized field inside `IrType`.
#derive(Eq, Debug)
pub(all) struct IrField {
  name : String
  type_ : String
  tag : String
}

///|
/// A normalized message/struct definition inside `ServiceIr`.
#derive(Eq, Debug)
pub(all) struct IrType {
  name : String
  fields : Array[IrField]
}

///|
/// Normalized service contract shared across all frontends and emitters.
#derive(Eq, Debug)
pub(all) struct ServiceIr {
  service : String
  types : Array[IrType]
  operations : Array[IrOperation]
}

///|
/// Open frontend extension point: convert any external IDL source into `ServiceIr`.
pub(open) trait SpecFrontend {
  fn parse_to_ir(Self, String) -> ServiceIr
}

///|
/// Open backend extension point: emit files `(path, content)` from `ServiceIr`.
pub(open) trait TargetEmitter {
  fn emit_from_ir(Self, ServiceIr) -> Array[(String, String)]
}

///|
/// Compile an arbitrary input specification through any `SpecFrontend` and
/// `TargetEmitter` pair without coupling the two.
pub fn compile_ir(
  frontend : &SpecFrontend,
  emitter : &TargetEmitter,
  source : String,
) -> Array[(String, String)] {
  emitter.emit_from_ir(frontend.parse_to_ir(source))
}

///|
/// Lift an `@api.Spec` into the normalized `ServiceIr`.
pub fn ir_from_spec(spec : @api.Spec) -> ServiceIr {
  let types : Array[IrType] = []
  for t in spec.types {
    let fields : Array[IrField] = []
    for f in t.fields {
      fields.push({ name: f.name, type_: f.type_, tag: f.tag, })
    }
    types.push({ name: t.name, fields, })
  }
  let operations : Array[IrOperation] = []
  for r in spec.routes {
    operations.push({
      name: r.handler,
      verb: r.verb,
      path: r.path,
      input: r.req,
      output: r.resp,
      stream: r.stream,
      summary: r.summary,
    })
  }
  { service: spec.service, types, operations, }
}

///|
/// Built-in `SpecFrontend` adapter for `.api` DSL specs.
#derive(Default, Eq, Debug)
pub(all) struct ApiFrontend {}

///|
pub impl SpecFrontend for ApiFrontend with fn parse_to_ir(_self, source) {
  ir_from_spec(@api.parse_lenient(source))
}
