///|
struct CountEmitter {}

///|
impl TargetEmitter for CountEmitter with fn emit_from_ir(_self, ir) {
  [("summary.txt", ir.service + ":" + ir.operations.length().to_string())]
}

///|
test "hub compile_ir decouples frontend and emitter" {
  let src =
    #|service greet {
    #|  @handler ping
    #|  get /ping
    #|}
  let files = compile_ir(ApiFrontend::{ }, CountEmitter::{ }, src)
  assert_eq(files.length(), 1)
  assert_eq(files[0].1, "greet:1")
}
