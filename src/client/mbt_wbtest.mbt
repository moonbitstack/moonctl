///|
test "client generates MoonBit and Python typed clients" {
  let src =
    #|type Req {
    #|  id: int64 `path:"id"`
    #|}
    #|type Resp {
    #|  ok: bool
    #|}
    #|service demo {
    #|  @handler get_item
    #|  get /items/:id (Req) returns (Resp)
    #|}
  let spec = @api.parse(src)
  let mbt = generate_client(spec, MoonBit)
  assert_true(mbt.contains("@moonfetch.HttpTransport"))
  assert_true(mbt.contains("pub async fn DemoClient::get_item("))
  let py = generate_client(spec, Python)
  assert_true(py.contains("@dataclass"))
  assert_true(py.contains("class DemoClient:"))
  assert_eq(client_file_name(MoonBit, "demo"), "demo_client.mbt")
  assert_eq(client_file_name(Python, "demo"), "demo_client.py")
}
