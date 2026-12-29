///|
fn pug_value_to_template(v : @pug_spec.Value) -> Value {
  match v {
    Null | Undefined(_) => Null
    Bool(b) => Bool(b)
    Int(n) => Int(n)
    Double(d) => Float(d)
    Text(s) | Markup(s) => Str(s)
    Seq(xs) | Tuple(xs) => List(xs.map(pug_value_to_template))
    Dict(m) => {
      let out : Map[String, Value] = Map([])
      for k, item in m {
        out[k] = pug_value_to_template(item)
      }
      Dict(out)
    }
    Object(obj) => Str(obj.show())
  }
}

///|
fn template_value_to_pug(v : Value) -> @pug_spec.Value {
  match v {
    Null | Missing => @pug_spec.Value::Null
    Bool(b) => @pug_spec.Value::Bool(b)
    Int(n) => @pug_spec.Value::Int(n)
    Float(d) => @pug_spec.Value::Double(d)
    Str(s) => @pug_spec.Value::Text(s)
    List(xs) => @pug_spec.Value::Seq(xs.map(template_value_to_pug))
    Dict(m) => {
      let out : Map[String, @pug_spec.Value] = Map([])
      for k, item in m {
        out[k] = template_value_to_pug(item)
      }
      @pug_spec.Value::Dict(out)
    }
  }
}

///|
fn pug_context_to_template(ctx : Map[String, @pug_spec.Value]) -> Value {
  let out : Map[String, Value] = Map([])
  for k, v in ctx {
    out[k] = pug_value_to_template(v)
  }
  Dict(out)
}

///|
fn template_context_to_pug(data : Value) -> Map[String, @pug_spec.Value] {
  let out : Map[String, @pug_spec.Value] = Map([])
  match data {
    Dict(m) =>
      for k, v in m {
        out[k] = template_value_to_pug(v)
      }
    other => out["value"] = template_value_to_pug(other)
  }
  out
}

///|
/// Named Go-template library implementing `@moonpug/spec.TemplateEngine` so
/// `moonctl` templates and user-supplied engines are interchangeable.
pub struct TemplateLibrary {
  templates : Map[String, String]
  options : TemplateOptions
  funcs : Map[String, FuncFn]
}

///|
pub fn TemplateLibrary::new(
  templates~ : Map[String, String] = Map([]),
  options~ : TemplateOptions = default_options,
  funcs~ : Map[String, FuncFn] = Map([]),
) -> TemplateLibrary {
  { templates, options, funcs, }
}

///|
pub fn TemplateLibrary::register(
  self : TemplateLibrary,
  name : String,
  source : String,
) -> Unit {
  self.templates[name] = source
}

///|
fn TemplateLibrary::compile(
  self : TemplateLibrary,
  source : String,
) -> Template raise @pug_spec.Refused {
  let mut tpl = Template::new().options(self.options)
  for k, f in self.funcs {
    tpl = tpl.func(k, f)
  }
  tpl.parse(source) catch {
    ParseError(msg) | ExecError(msg) =>
      raise @pug_spec.Refused::Syntax(template="", line=1, column=1, reason=msg)
  }
}

///|
pub impl @pug_spec.TemplateEngine for TemplateLibrary with fn has_template(
  self,
  name,
) {
  self.templates.contains(name)
}

///|
pub impl @pug_spec.TemplateEngine for TemplateLibrary with fn render_source(
  self,
  source,
  ctx,
) {
  let tpl = self.compile(source.to_owned())
  tpl.render(pug_context_to_template(ctx)) catch {
    ParseError(msg) | ExecError(msg) =>
      raise @pug_spec.Refused::Invalid(template="", line=1, reason=msg)
  }
}

///|
pub impl @pug_spec.TemplateEngine for TemplateLibrary with fn render_values(
  self,
  name,
  ctx,
) {
  guard self.templates.get(name) is Some(src) else {
    raise @pug_spec.unknown("template", name)
  }
  let tpl = self.compile(src)
  tpl.render(pug_context_to_template(ctx)) catch {
    ParseError(msg) | ExecError(msg) =>
      raise @pug_spec.Refused::Invalid(template=name, line=1, reason=msg)
  }
}

///|
/// Render a named template through any `@moonpug/spec.TemplateEngine`.
pub fn render_with_engine(
  engine : &@pug_spec.TemplateEngine,
  name : String,
  data : Value,
) -> String raise Refused {
  engine.render_values(name, template_context_to_pug(data)) catch {
    e => raise ExecError(e.to_string())
  }
}

///|
/// Render an inline template source through any `@moonpug/spec.TemplateEngine`.
pub fn render_source_with_engine(
  engine : &@pug_spec.TemplateEngine,
  source : StringView,
  data : Value,
) -> String raise Refused {
  engine.render_source(source, template_context_to_pug(data)) catch {
    e => raise ExecError(e.to_string())
  }
}

///|
/// A parsed, reusable template — moonctl's `text/template` equivalent. Build it
/// with `Template::new`, register extra functions with `func`, parse a source
/// with `parse`, then `render` it against a `Value` any number of times. The
/// parsed node tree stays private, captured inside `renderer`.
pub struct Template {
  mut renderer : (Value) -> String raise Refused
  funcs : Map[String, FuncFn]
  mut options : TemplateOptions
}

///|
/// A fresh template preloaded with the default function library. Rendering before
/// `parse` yields the empty string.
pub fn Template::new() -> Template {
  { renderer: _data => "", funcs: default_funcs(), options: default_options, }
}

///|
/// Set the behaviour switches — a missing key's fate, and how much whitespace an
/// action takes — returning `self` for chaining. Set them before `parse`: the
/// trimming happens while the source is being read.
pub fn Template::options(self : Template, opts : TemplateOptions) -> Template {
  self.options = opts
  self
}

///|
/// Register (or override) a pipeline function, returning `self` for chaining —
/// the analogue of Go's `Template.Funcs`. Register before `parse`.
pub fn Template::func(self : Template, name : String, f : FuncFn) -> Template {
  self.funcs[name] = f
  self
}

///|
/// Parse `source` into this template's node tree, returning `self` for chaining.
/// Raises `ParseError` on a syntax error (unclosed action, dangling `{{end}}`, …).
pub fn Template::parse(
  self : Template,
  source : String,
) -> Template raise Refused {
  let opts = self.options
  let parser : Parser = { pieces: scan_with(source, opts.trim), pos: 0, }
  let (nodes, term) = parser.parse_list()
  if term != "" {
    raise ParseError(
      "unexpected {{" + term + "}} with no matching block opener",
    )
  }
  let funcs = self.funcs
  self.renderer = data => {
    let env : Env = { root: data, funcs, missing_key: opts.missing_key, }
    let sb = StringBuilder()
    render_nodes(env, nodes, data, Map([]), sb)
    sb.to_string()
  }
  self
}

///|
/// Render the template against `data`, producing the output string. Raises
/// `ExecError` on an execution fault (undefined variable/function, bad range
/// target, …).
pub fn Template::render(self : Template, data : Value) -> String raise Refused {
  (self.renderer)(data)
}

///|
/// Parse and render `source` against `data` in one call, with the default
/// function library.
pub fn render(source : String, data : Value) -> String raise Refused {
  Template::new().parse(source).render(data)
}
