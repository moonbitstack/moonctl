///|
/// Every file under `root`, as a template library entry: its path relative to `root`
/// and its text. Directories are descended into; a file that cannot be read as text
/// is skipped, since a template library is source.
async fn read_template_dir(
  root : String,
  out : Array[@moonctl.TemplateFile],
) -> Unit {
  let base = if @text.ends_with(root, "/") { root } else { root + "/" }
  let read = async fn(dir : String, names : Array[String]) -> Unit {
    for name in names {
      let full = dir + "/" + name
      if @fs.kind(full) is @fs.Regular {
        let text = @fs.read_file(full).text() catch { _ => continue }
        let rel = if @text.starts_with(full, base) {
          full[base.length():].to_owned()
        } else {
          name
        }
        out.push({ path: rel, text, })
      }
    }
  }
  @fs.walk(root, read)
}

///|
/// Check `remote` out at `branch` into a fresh temporary directory, and return it.
/// A shallow single-branch checkout is all a template library needs.
async fn checkout_remote(remote : String, branch : String) -> String {
  let dir = @fs.tmpdir(prefix="mctl-templates")
  let (code, _out, err) = @process.collect_output("git", [
    "clone", "--depth", "1", "--branch", branch, remote, dir,
  ])
  if code != 0 {
    abort("git clone " + remote + " failed: " + err.text())
  }
  dir
}

///|
/// Generate from a template library instead of the built-in scaffolds: render every
/// file under the library's `api/service` directory over the spec and write it under
/// `dir`. `root` is the `--home` directory, or the checkout of `--remote`.
async fn gen_api_from_library(
  input : String,
  root : String,
  dir : String,
  files : Array[@moonctl.TemplateFile],
) -> Unit {
  try {
    let spec = read_spec(input)
    let out = @moonctl.render_template_dir(spec, files)
    for entry in out {
      write_gen_file({ path: at_dir(dir, entry.0), content: entry.1, })
    }
    println(
      "mctl: wrote " +
      out.length().to_string() +
      " file(s) from " +
      input +
      " through the template library at " +
      root,
    )
  } catch {
    e => println("mctl: error generating from " + input + ": " + e.to_string())
  }
}

///|
/// `path` under `dir`, or `path` itself when no output directory was named.
fn at_dir(dir : String, path : String) -> String {
  if dir == "" {
    path
  } else if @text.ends_with(dir, "/") {
    dir + path
  } else {
    dir + "/" + path
  }
}

///|
/// Index of the last `ch` in `s`, or `-1` if absent.
fn last_index_of(s : String, ch : UInt16) -> Int32 {
  let mut idx = -1
  for i = 0; i < s.length(); i = i + 1 {
    if s[i] == ch {
      idx = i
    }
  }
  idx
}

///|
/// Write one plugin-produced file, creating its parent directory when the path is
/// nested.
async fn write_gen_file(f : @moonctl.GenFile) -> Unit {
  let slash = last_index_of(f.path, '/')
  if slash > 0 {
    let dir = f.path[0:slash].to_owned()
    // `mkdir(recursive=true)` still raises if the leaf already exists, and a scaffold
    // writes several files into the same directory — so create it only once.
    if !@fs.exists(dir) {
      @fs.mkdir(dir, recursive=true)
    }
  }
  @fs.write_file(f.path, f.content, create_mode=CreateOrTruncate)
  println("mctl: wrote " + f.path)
}

///|
/// What a plugin run hands over: the program to spawn, its argv, and the JSON it
/// reads on stdin. Split out of `run_plugin` so what the binary sends can be
/// checked without spawning anything.
fn plugin_call(
  plugin : String,
  spec : @moonctl.Spec,
  input : String,
  opts : Opts,
) -> (String, Array[String], String) {
  let (bin, argv) = @moonctl.plugin_argv(plugin)
  let req = @moonctl.plugin_request(
    spec,
    api_file_path=input,
    style=opts.style,
    dir=opts.dir,
  )
  (bin, argv, req)
}

///|
/// Run an external plugin over a `.api` spec: parse the spec, hand it to the plugin
/// as goctl's `{Api, ApiFilePath, Style, Dir}` JSON on stdin, and write back the
/// `{path, content}` files the plugin prints as JSON on stdout. This is goctl's `api
/// plugin` — an out-of-tree generator driven off the same parsed spec mctl's
/// built-in generators use. `plugin` is the invocation, so a plugin that takes
/// arguments is named the way goctl names one: `"myplugin -flag value"`.
async fn run_plugin(plugin : String, input : String, opts : Opts) -> Unit {
  let req_path = input + ".mctlreq.json"
  try {
    let (bin, argv, req) = plugin_call(plugin, read_spec(input), input, opts)
    @fs.write_file(req_path, req, create_mode=CreateOrTruncate)
    let stdin = @process.redirect_from_file(req_path)
    let (code, out, err) = @process.collect_output(bin, argv, stdin~)
    @fs.remove(req_path)
    if code != 0 {
      println(
        "mctl: plugin " +
        plugin +
        " exited with code " +
        code.to_string() +
        ": " +
        err.text(),
      )
      return
    }
    let (files, refused) = @moonctl.plugin_plan(
      @moonctl.parse_gen_files(out.json()),
    )
    for note in refused {
      println("mctl: " + note)
    }
    for f in files {
      write_gen_file(f)
    }
    println(
      "mctl: plugin " +
      plugin +
      " produced " +
      files.length().to_string() +
      " file(s)" +
      (if refused.length() == 0 {
        ""
      } else {
        ", " + refused.length().to_string() + " refused"
      }),
    )
  } catch {
    e => println("mctl: plugin error: " + e.to_string())
  }
}

///|
/// Read a `.api` spec and write an OpenAPI 3.1 document (`<stem>_openapi.json`) plus
/// a Swagger UI page (`<stem>_swagger.html`) that renders it.
async fn gen_doc(input : String) -> Unit {
  let spec_out = replace_ext(input, ".api", "_openapi.json")
  let ui_out = replace_ext(input, ".api", "_swagger.html")
  try {
    let doc = @moonctl.generate_doc(read_spec(input))
    @fs.write_file(spec_out, doc, create_mode=CreateOrTruncate)
    @fs.write_file(
      ui_out,
      @moonctl.swagger_ui_stub(spec_url=spec_out),
      create_mode=CreateOrTruncate,
    )
    println("mctl: generated " + spec_out + " and " + ui_out + " from " + input)
  } catch {
    e => println("mctl: error generating from " + input + ": " + e.to_string())
  }
}

///|
/// Reflect a live database's schema and write generated moonorm models + CRUD to
/// `out`. `dsn` selects the backend: `sqlite:…` reads the schema synchronously through
/// the FFI driver, `postgres://…` over the async wire protocol. This is goctl's `model
/// … datasource`.
async fn gen_datasource(dsn : String, out : String) -> Unit {
  try {
    let code = match @moonctl.parse_dsn(dsn) {
      Sqlite(path) => {
        let db = @sqlite.SqliteDriver::open(path)
        @moonctl.generate_crud_from_reflection(@reflect.reflect_sqlite(db))
      }
      Postgres(t) => {
        let conn = @pg.PgConn::connect(
          t.host,
          t.port,
          t.user,
          t.password,
          t.database,
        )
        let cols = @reflect.reflect_postgres(async fn(sql, params) {
          conn.query(sql, params)
        })
        conn.close()
        @moonctl.generate_crud_from_reflection(cols)
      }
    }
    @fs.write_file(out, code, create_mode=CreateOrTruncate)
    println("mctl: generated " + out + " from datasource " + dsn)
  } catch {
    e => println("mctl: datasource error: " + e.to_string())
  }
}
