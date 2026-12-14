///|
priv struct MustacheLikeEngine {}

///|
impl @pug_spec.TemplateEngine for MustacheLikeEngine with fn has_template(
  _self,
  name,
) {
  name == "banner"
}

///|
impl @pug_spec.TemplateEngine for MustacheLikeEngine with fn render_source(
  _self,
  source,
  ctx,
) {
  let name = match ctx.get("name") {
    Some(Text(s)) => s
    _ => "world"
  }
  source.to_owned().replace(old="{{name}}", new=name)
}

///|
impl @pug_spec.TemplateEngine for MustacheLikeEngine with fn render_values(
  self,
  name,
  ctx,
) {
  if name == "banner" {
    @pug_spec.TemplateEngine::render_source(self, "== {{name}} ==", ctx)
  } else {
    raise @pug_spec.unknown("template", name)
  }
}

///|
test "TemplateLibrary and custom TemplateEngine work through unified contract" {
  let lib = TemplateLibrary::new(templates=Map([("greet", "hello {{.name}}")]))
  let out1 = render_with_engine(
    lib,
    "greet",
    Dict(Map([("name", Str("moonctl"))])),
  )
  assert_eq(out1, "hello moonctl")

  let custom : MustacheLikeEngine = MustacheLikeEngine::{ }
  let out2 = render_with_engine(
    custom,
    "banner",
    Dict(Map([("name", Str("custom"))])),
  )
  assert_eq(out2, "== custom ==")
}
