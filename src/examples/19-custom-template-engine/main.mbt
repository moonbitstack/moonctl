///|
priv struct UpperBannerEngine {}

///|
impl @pug_spec.TemplateEngine for UpperBannerEngine with fn has_template(
  _self,
  name,
) {
  name == "header"
}

///|
impl @pug_spec.TemplateEngine for UpperBannerEngine with fn render_source(
  _self,
  source,
  ctx,
) {
  let svc = match ctx.get("service") {
    Some(Text(s)) => s
    _ => "app"
  }
  source.to_owned().replace(old="{{service}}", new=svc.to_upper())
}

///|
impl @pug_spec.TemplateEngine for UpperBannerEngine with fn render_values(
  self,
  name,
  ctx,
) {
  if name == "header" {
    @pug_spec.TemplateEngine::render_source(self, "// service={{service}}", ctx)
  } else {
    raise @pug_spec.unknown("template", name)
  }
}

///|
fn main {
  let lib = @template.TemplateLibrary::new(
    templates=Map([("header", "// goctl={{.service}}")]),
  )
  let data : @template.Value = Dict(Map([("service", Str("orders"))]))
  let a = try! @template.render_with_engine(lib, "header", data)
  let b = try! @template.render_with_engine(
    UpperBannerEngine::{ },
    "header",
    data,
  )
  println("moonctl 19-custom-template-engine: lib=[\{a}] custom=[\{b}]")
}
