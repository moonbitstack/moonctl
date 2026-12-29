///|
/// Whether a route in `group`'s package has a logic function that writes a
/// `Response` itself — one with no reply type: a route with one returns
/// `Result[T, String]` instead, so the package needs no response type for it.
fn logic_responds_in(
  spec : @api.Spec,
  st : @style.Style,
  group : String,
) -> Bool {
  for r in spec.routes {
    if route_dir(r, st) == group && r.stream == false {
      let has_resp = r.resp != "" && declares(spec, r.resp)
      if has_resp == false {
        return true
      }
    }
  }
  false
}

///|
/// Whether any route in `group`'s package answers a `Response` rather than a
/// `Stream`, which is what makes the package import `moonasgi`.
fn responds_in(spec : @api.Spec, st : @style.Style, group : String) -> Bool {
  for r in spec.routes {
    if route_dir(r, st) == group && r.stream == false {
      return true
    }
  }
  false
}

///|
/// Whether any route whose handler lives in `group`'s package (`""` for the routes
/// package itself) has a request type the handlers bind.
fn binds_in(spec : @api.Spec, st : @style.Style, group : String) -> Bool {
  for r in spec.routes {
    if route_dir(r, st) == group && r.req != "" && is_bound(spec, r.req) {
      return true
    }
  }
  false
}

///|
/// The handler of a streaming route: open a `text/event-stream` and hand the logic
/// a function that sends one event. The response stays open for as long as the
/// logic keeps sending, which is what makes it a stream rather than a body written
/// in one go — the seeded logic sends nothing and ends immediately.
fn stream_handler_src(
  r : @api.Route,
  name : String,
  logic : String,
  event : String,
) -> String {
  let send = if event == "" {
    "@sse.Event::of(" + @text.quote("TODO: " + r.handler) + ")"
  } else {
    "@sse.Event::of(@json.dumps(ToJson::to_json(event)))"
  }
  "///|\n/// `" +
  r.verb +
  " " +
  r.path +
  "` — the HTTP edge of the route: a `text/event-stream` whose events come from\n/// the logic. It stays open until the logic returns.\npub fn " +
  name +
  "(\n  svc : @svc.ServiceContext,\n  ctx : @moonapi.Context,\n) -> @moonapi.Stream {\n  @moonapi.sse(events => {\n    @logic." +
  logic +
  "(svc, ctx, event => events.send(" +
  send +
  "))\n  })\n}\n"
}

///|
/// The logic of a streaming route: it takes the request the handler bound (or the
/// context) and a function that sends one event, and calls it as the events happen.
/// Nothing is buffered here; the seeded body sends none and returns.
fn stream_logic_src(
  r : @api.Route,
  name : String,
  event : String,
  use_req~ : Bool = false,
) -> String {
  let param = if use_req {
    "_req : @types." + r.req
  } else {
    "_ctx : @moonapi.Context"
  }
  let sink = if event == "" {
    "async (String) -> Unit"
  } else {
    "async (@types." + event + ") -> Unit"
  }
  "///|\n/// `" +
  r.verb +
  " " +
  r.path +
  "`" +
  (if r.summary == "" { "" } else { " — " + r.summary }) +
  ". Send each event as it happens; the response closes when this returns.\npub fn " +
  name +
  "(\n  _svc : @svc.ServiceContext,\n  " +
  param +
  ",\n  send : " +
  sink +
  ",\n) -> Unit {\n  ignore(send)\n}\n"
}

///|
/// The handler of one route: bind the request into the type the spec declared,
/// hand it to the logic, and write what the logic answers — a `Result`'s value as
/// JSON when the route declares a response type, its message as `501` when the
/// logic has not been filled in yet. A route that declares no request passes the
/// context through, the way a handler that needs nothing else does.
fn api_handler_src(
  spec : @api.Spec,
  st : @style.Style,
  r : @api.Route,
  name : String,
) -> String {
  let has_req = r.req != "" && is_bound(spec, r.req)
  let has_resp = r.resp != "" && declares(spec, r.resp)
  if r.stream {
    return stream_handler_src(
      r,
      name,
      st.format(r.handler + "_logic"),
      if has_resp {
        r.resp
      } else {
        ""
      },
    )
  }
  let call = "@logic." + st.format(r.handler + "_logic")
  let mut body = ""
  if has_req {
    body = body +
      "  let req = match @types.bind_" +
      @text.to_snake(r.req) +
      "(ctx) {\n    Ok(req) => req\n    Err(why) => return @moonapi.text(400, why)\n  }\n"
  }
  let arg = if has_req { "req" } else { "ctx" }
  if has_resp {
    body = body +
      "  match " +
      call +
      "(svc, " +
      arg +
      ") {\n    Ok(reply) => @moonapi.json(200, ToJson::to_json(reply))\n    Err(why) => @moonapi.text(501, why)\n  }\n"
  } else {
    body = body + "  " + call + "(svc, " + arg + ")\n"
  }
  "///|\n/// `" +
  r.verb +
  " " +
  r.path +
  "` — the HTTP edge of the route: read the request, call\n/// the logic, write what comes back.\npub fn " +
  name +
  "(\n  svc : @svc.ServiceContext,\n  ctx : @moonapi.Context,\n) -> @moonasgi.Response {\n" +
  body +
  "}\n"
}

///|
/// The logic of one route, seeded: it takes the request the handler bound (or the
/// context, for a route that declares none) and returns what the route answers.
/// A route with a response type returns `Result`: the value the handler writes as
/// JSON, or the message it answers `501` with while the body is still `TODO`.
fn api_logic_src(spec : @api.Spec, r : @api.Route, name : String) -> String {
  let has_req = r.req != "" && is_bound(spec, r.req)
  let has_resp = r.resp != "" && declares(spec, r.resp)
  if r.stream {
    return stream_logic_src(
      r,
      name,
      if has_resp {
        r.resp
      } else {
        ""
      },
      use_req=has_req,
    )
  }
  let param = if has_req {
    "_req : @types." + r.req
  } else {
    "_ctx : @moonapi.Context"
  }
  let ret = if has_resp {
    "Result[@types." + r.resp + ", String]"
  } else {
    "@moonasgi.Response"
  }
  let body = if has_resp {
    "  Err(" + @text.quote("TODO: " + r.handler) + ")\n"
  } else {
    "  @moonapi.text(200, " +
    @text.quote(if r.handler == "ping" { "pong" } else { "TODO: " + r.handler }) +
    ")\n"
  }
  "///|\n/// `" +
  r.verb +
  " " +
  r.path +
  "`" +
  (if r.summary == "" { "" } else { " — " + r.summary }) +
  ". This is where the service does its work.\npub fn " +
  name +
  "(\n  _svc : @svc.ServiceContext,\n  " +
  param +
  ",\n) -> " +
  ret +
  " {\n" +
  body +
  "}\n"
}

///|
/// The `app.<verb>(…)` lines for `routes`, with a comment wherever the `@server`
/// annotations change — the same shape goctl writes above each route group.
fn route_lines(routes : Array[@api.Route], st : @style.Style) -> String {
  let mut out = ""
  let mut note = ""
  for r in routes {
    let mark = match r.group {
      Some(g) => @gen.group_note(g)
      None => ""
    }
    if mark != note {
      out = out +
        (if mark == "" {
          "  // (ungrouped)\n"
        } else {
          "  // @server " + mark + "\n"
        })
      note = mark
    }
    let d = route_dir(r, st)
    let call = (if d == "" { "" } else { "@" + d + "." }) +
      st.format(r.handler + "_handler")
    let head = "  app." +
      (if r.stream { "stream" } else { r.verb }) +
      "(" +
      @text.quote(@gen.route_path(r.path)) +
      ", ctx => " +
      call +
      "(svc, ctx)"
    out = out +
      (if r.summary != "" {
        head + ", summary=" + @text.quote(r.summary) + ")\n"
      } else {
        head + ")\n"
      })
  }
  out
}

///|
/// `internal/handler/routes.mbt`: every route registered on the app, each one
/// calling into the handler package its group lives in. Regenerated on every run,
/// which is why nothing of the author's belongs in it.
///
/// A spec with more than one `service` block gets one registration per service,
/// composed by `register_handlers` in the order the blocks were written: a route
/// belongs to the service that declared it, so two services never end up as one
/// undifferentiated list of routes.
fn render_routes(spec : @api.Spec, st : @style.Style) -> String {
  let svc = if spec.routes.length() == 0 { "_svc" } else { "svc" }
  let head = "// Code generated by moonctl. DO NOT EDIT.\n\n"
  let signature = "(\n  app : @moonapi.App,\n  " +
    svc +
    " : @svc.ServiceContext,\n) -> @moonapi.App {\n"
  if spec.services.length() <= 1 {
    return head +
      "///|\n/// Register every route of the " +
      spec.service +
      " service on `app`.\npub fn register_handlers" +
      signature +
      route_lines(spec.routes, st) +
      "  app\n}\n"
  }
  let mut out = head
  for s in spec.services {
    out = out +
      "///|\n/// Register the routes of the `" +
      s.name +
      "` service on `app`.\npub fn " +
      service_register(s) +
      signature +
      route_lines(s.routes, st) +
      "  app\n}\n\n"
  }
  out = out +
    "///|\n/// Register every route of every service on `app`, one service at a\ntime and in the order the spec declared them.\npub fn register_handlers" +
    signature
  for s in spec.services {
    out = out + "  let app = " + service_register(s) + "(app, svc)\n"
  }
  out + "  app\n}\n"
}

///|
/// The name of the function that registers `s`'s routes: `register_<snake service>`.
fn service_register(s : @api.Service) -> String {
  "register_" + @text.to_snake(s.name)
}

///|
/// The files of `tree` a run should actually write, given a way to ask whether a
/// path is already on disk. A file moonctl owns (`Always` — the routes and the
/// types) is always written; anything else is written only when it is not there
/// yet, so a second run refreshes what follows the spec and leaves every handler and
/// logic body the author has since filled in exactly as it is.
pub fn tree_plan(
  tree : Array[TreeFile],
  exists : (String) -> Bool,
) -> Array[@plugin.GenFile] {
  let out : Array[@plugin.GenFile] = []
  for f in tree {
    if f.regen == Always || exists(f.path) == false {
      out.push({ path: f.path, content: f.content, })
    }
  }
  out
}
