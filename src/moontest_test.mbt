///|
test "moonctl scaffold tree and moondi/moontest integration" {
  let k_tpl : @moondi.Key[String] = @moondi.key("tpl-svc")
  let m = @moondi.di_module().provide(k_tpl, _s => "svc-demo")
  let c = @moondi.Container::of([m])
  let ctx = @moontest.TestCtx::new(name="moonctl-di", container=c)
  @moontest.expect(ctx[k_tpl]).to_eq("svc-demo")
  ctx.close()
}
