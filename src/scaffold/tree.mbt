// The layered project tree, and what a second run of it is allowed to touch.
//
// goctl does not write one file: it writes `etc/<svc>.yaml`, `internal/config`,
// `internal/svc`, `internal/types`, `internal/handler` (routes plus one file per
// handler, under the group's own directory when the route is grouped),
// `internal/logic`, `internal/middleware` and the service's entry point. This is the
// same tree in MoonBit, one package per directory.
//
// The second run is the point of it. goctl regenerates only the two machine-owned
// files — the routes and the types — and skips every file that is already on disk,
// because those are where the author's code lives. Each file here therefore says
// which it is, and `tree_plan` is what turns a tree plus "does this exist?" into the
// files to actually write.

///|
/// Whether a regeneration may replace a file that is already on disk. `Always` is
/// for what moonctl owns — the routes and the types, which must follow the spec —
/// and `Once` for what it only seeds: handlers, logic, configuration, manifests.
#derive(Eq)
pub(all) enum Regen {
  Always
  Once
}

///|
pub extend Regen with Eq::{equal, not_equal}

///|
/// One file of a generated project tree: where it goes, what is in it, and whether
/// regenerating the tree is allowed to overwrite it.
pub(all) struct TreeFile {
  path : String
  content : String
  regen : Regen
}

///|
/// `rest` under `dir`, or `rest` alone when `dir` is empty.
fn at(dir : String, rest : String) -> String {
  if dir == "" {
    rest
  } else {
    @globpath.join_path(dir, rest, flavor=@globpath.Flavor::Posix) catch {
      _ => dir + "/" + rest
    }
  }
}

///|
/// Filter a generated `TreeFile` list using `.gitignore`-style rules via `@moonglob`.
pub fn filter_tree(
  files : Array[TreeFile],
  ignore_rules : StringView,
) -> Array[TreeFile] raise @glob.Refused {
  let matcher = @moonglob.IgnoreMatcher::parse(ignore_rules)
  files.filter(f => matcher.is_ignored(f.path, is_dir=false) == false)
}

///|
/// `xs` with later repeats dropped, order kept.
fn uniq(xs : Array[String]) -> Array[String] {
  let out : Array[String] = []
  for x in xs {
    let mut seen = false
    for y in out {
      if y == x {
        seen = true
      }
    }
    if seen == false {
      out.push(x)
    }
  }
  out
}

///|
/// The directory a route's handler and logic live in — its group, spelled in the
/// style — or "" for a route declared outside any `@server` block.
fn route_dir(r : @api.Route, style : @style.Style) -> String {
  match r.group {
    Some(g) if g.name != "" => style.format(g.name)
    _ => ""
  }
}

///|
/// Generate the layered project tree goctl writes, in MoonBit: the service entry
/// point and its `moon.mod`, `etc/<service>.yaml`, `internal/config`,
/// `internal/svc`, `internal/types`, `internal/handler` (the generated routes plus a
/// stub per handler, under `internal/handler/<group>/` for a grouped route),
/// `internal/logic`, `internal/middleware` for every middleware an `@server` block
/// named, and a `moon.pkg` for each of those packages.
///
/// `style` (default `gozero`) names the files and the handler, logic and middleware
/// entry points inside them. Names the spec itself chose — the `type` blocks and
/// their fields — are left as written, since a MoonBit type name has to keep its
/// capital. `dir` puts the whole tree under a directory.
///
/// Each file says whether a regeneration may overwrite it; hand the result to
/// `tree_plan` to apply that.
pub fn generate_tree(
  spec : @api.Spec,
  style? : @style.Style,
  dir~ : String = "",
) -> Array[TreeFile] {
  let st = match style {
    Some(s) => s
    None => @style.Style::gozero()
  }
  let mod_ = spec.service
  let config_pkg = mod_ + "/internal/config"
  let svc_pkg = mod_ + "/internal/svc"
  let handler_pkg = mod_ + "/internal/handler"
  let logic_pkg = mod_ + "/internal/logic"
  let types_pkg = mod_ + "/internal/types"
  let api = ("moonbitstack/moonapi", "")
  let asgi = ("moonbitstack/moonasgi", "")
  // A streaming route frames its events with `moonhttp/sse`, which the module has
  // to name itself: a package cannot import what only a dependency's dependency
  // brought in.
  let streams = spec.routes.any(r => r.stream)
  let stream_typed = spec.routes.any(r => {
    r.stream && r.resp != "" && declares(spec, r.resp)
  })
  let deps = [
    "moonbitstack/moonapi", "moonbitstack/moonasgi", "moonbitstack/mooncat",
  ]
  if streams {
    deps.push("moonbitstack/moonhttp")
  }
  if stream_typed {
    deps.push("moonbitstack/moonjson")
  }
  let out = base_tree(
    mod_,
    st,
    dir,
    deps~,
    imports=[api, ("moonbitstack/mooncat", ""), (handler_pkg, "")],
    main=asgi_main(
      mod_, "HTTP", "@handler.register_handlers(@moonapi.App::new(), svc).to_asgi()",
    ),
  )

  // internal/types — the spec's schemas and the binders the handlers call,
  // rewritten on every run.
  let binders = @gen.render_binders(spec)
  out.push({
    path: at(dir, "internal/types/moon.pkg"),
    content: pkg_file(types_imports(spec, binders)),
    regen: Once,
  })
  out.push({
    path: at(dir, "internal/types/" + st.format("types") + ".mbt"),
    content: "// Code generated by moonctl. DO NOT EDIT.\n\n" +
    @gen.render_structs(spec.types, derive_json=true) +
    binders,
    regen: Always,
  })

  // internal/handler — the routes, rewritten on every run, and a stub per handler.
  let dirs : Array[String] = []
  for r in spec.routes {
    dirs.push(route_dir(r, st))
  }
  let group_dirs : Array[String] = []
  let mut ungrouped = false
  for d in uniq(dirs) {
    if d == "" {
      ungrouped = true
    } else {
      group_dirs.push(d)
    }
  }
  let routes_imports : Array[(String, String)] = [api, (svc_pkg, "")]
  if ungrouped {
    if responds_in(spec, st, "") {
      routes_imports.push(asgi)
    }
    routes_imports.push((logic_pkg, "logic"))
    if binds_in(spec, st, "") {
      routes_imports.push((types_pkg, ""))
    }
    if streams_in(spec, st, "") {
      routes_imports.push(("moonbitstack/moonhttp/sse", "sse"))
    }
    if stream_types_in(spec, st, "") {
      routes_imports.push(("moonbitstack/moonjson/json", "json"))
    }
  }
  for d in group_dirs {
    routes_imports.push((handler_pkg + "/" + d, d))
  }
  // The test's imports do not depend on the spec, so a regeneration never leaves
  // the seeded test without them.
  let tests = pkg_file([
    ("moonbitstack/moonasgi/testing", ""),
    ("moonbitlang/async", ""),
    (config_pkg, ""),
  ])
  out.push({
    path: at(dir, "internal/handler/moon.pkg"),
    content: pkg_file(routes_imports) +
    "\n" +
    tests.replace(old="}\n", new="} for \"test\"\n"),
    regen: Always,
  })
  let ping =
    #|
    #|  let reply = client.get("/ping")
    #|  assert_eq(reply.status, 200)
    #|  assert_eq(reply.text(), "pong")
  let test_src =
    #|///|
    #|async test "the app answers its routes and nothing else" {
    #|  let svc = @svc.ServiceContext::new(@config.Config::new())
    #|  let app = @handler.register_handlers(@moonapi.App::new(), svc)
    #|  let client = @testing.Client::new(app.to_asgi())
    #|  assert_eq(client.get("/no/such/route").status, 404)%ping
    #|}
  let pings = spec.routes.any(r => r.verb == "get" && r.path == "/ping")
  out.push({
    path: at(dir, "internal/handler/" + st.format("routes") + "_test.mbt"),
    content: test_src.replace(old="%ping", new=if pings { ping } else { "" }) +
    "\n",
    regen: Once,
  })
  out.push({
    path: at(dir, "internal/handler/" + st.format("routes") + ".mbt"),
    content: render_routes(spec, st),
    regen: Always,
  })
  for d in group_dirs {
    out.push({
      path: at(dir, "internal/handler/" + d + "/moon.pkg"),
      content: pkg_file(
        group_handler_imports(
          api,
          asgi,
          svc_pkg,
          logic_pkg,
          types_pkg,
          d,
          responds_in(spec, st, d),
          binds_in(spec, st, d),
          streams_in(spec, st, d),
          stream_types_in(spec, st, d),
        ),
      ),
      regen: Once,
    })
  }
  for r in spec.routes {
    let d = route_dir(r, st)
    let name = st.format(r.handler + "_handler")
    out.push({
      path: at(dir, at("internal/handler", at(d, name + ".mbt"))),
      content: api_handler_src(spec, st, r, name),
      regen: Once,
    })
  }

  // internal/logic — one package per group, mirroring the handlers.
  let logic_dirs = if ungrouped { [""] } else { [] }
  for d in group_dirs {
    logic_dirs.push(d)
  }
  for d in logic_dirs {
    out.push({
      path: at(dir, at("internal/logic", at(d, "moon.pkg"))),
      content: pkg_file(
        logic_imports(spec, st, d, api, asgi, svc_pkg, types_pkg),
      ),
      regen: Once,
    })
  }
  for r in spec.routes {
    let d = route_dir(r, st)
    let name = st.format(r.handler + "_logic")
    out.push({
      path: at(dir, at("internal/logic", at(d, name + ".mbt"))),
      content: api_logic_src(spec, r, name),
      regen: Once,
    })
  }

  // internal/middleware — one per name any @server block asked for.
  let names : Array[String] = []
  for g in spec.groups {
    for m in g.middleware {
      names.push(m)
    }
  }
  let middleware = uniq(names)
  if middleware.length() > 0 {
    out.push({
      path: at(dir, "internal/middleware/moon.pkg"),
      content: pkg_file([api, asgi]),
      regen: Once,
    })
  }
  for m in middleware {
    let name = st.format(m + "_middleware")
    out.push({
      path: at(dir, "internal/middleware/" + name + ".mbt"),
      content: "///|\n/// The " +
      m +
      " middleware of the " +
      spec.service +
      " service: wrap the handler it is\n/// given and return the wrapper.\npub fn " +
      name +
      "(\n  next : (@moonapi.Context) -> @moonasgi.Response,\n) -> (@moonapi.Context) -> @moonasgi.Response {\n  next\n}\n",
      regen: Once,
    })
  }
  out
}

///|
/// The imports of the generated `internal/types` package: the framework and JSON
/// when it holds schemas (every one of them carries a derived JSON pair), and the
/// text parsers when it also holds binders.
fn types_imports(spec : @api.Spec, binders : String) -> Array[(String, String)] {
  let out : Array[(String, String)] = []
  // A struct carries derived JSON impls, and nothing else, when no route binds it:
  // the framework and the text parsers are imported only by the binders.
  if spec.types.length() > 0 {
    out.push(("moonbitlang/core/json", ""))
  }
  if binders != "" {
    out.push(("moonbitstack/moonapi", ""))
    if spec.types.length() == 0 {
      out.push(("moonbitlang/core/json", ""))
    }
    if @gen.binders_parse_text(spec) {
      out.push(("moonbitlang/core/string", ""))
    }
  }
  out
}

///|
/// Whether the spec declares a `type` block called `name`.
fn declares(spec : @api.Spec, name : String) -> Bool {
  for t in spec.types {
    if t.name == name {
      return true
    }
  }
  false
}

///|
/// Whether the spec writes a binder for the request type `name`.
fn is_bound(spec : @api.Spec, name : String) -> Bool {
  for entry in @gen.bound_types(spec) {
    if entry.0 == name {
      return true
    }
  }
  false
}
