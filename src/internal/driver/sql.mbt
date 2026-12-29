///|
/// Replace a known input extension with `suffix`; if the extension is absent the
/// suffix is simply appended. E.g. `("greet.api", ".mbt")` → `greet.mbt`,
/// `("greet.proto", "_grpc.mbt")` → `greet_grpc.mbt`.
fn replace_ext(input : String, ext : String, suffix : String) -> String {
  let n = input.length()
  let e = ext.length()
  if n >= e && input[n - e:].to_owned() == ext {
    input[0:n - e].to_owned() + suffix
  } else {
    input + suffix
  }
}

///|
/// Read `input` and every `.api` it imports — following each file's own imports in
/// turn — and parse the lot into one spec.
async fn read_files(input : String) -> Map[String, String] {
  let files : Map[String, String] = Map([])
  let pending = [input]
  let mut i = 0
  while i < pending.length() {
    let path = pending[i]
    i = i + 1
    if files.contains(path) {
      continue
    }
    let source = @fs.read_file(path).text()
    files[path] = source
    for dep in @moonctl.deps(source, from=path) {
      // an import that is not there is left out of the set, so the parser reports it
      // against the file that asked for it rather than an open() failure that names
      // only the path
      if @fs.exists(dep) {
        pending.push(dep)
      }
    }
  }
  files
}

///|
async fn read_spec(input : String) -> @moonctl.Spec {
  let files = read_files(input)
  let source = match files.get(input) {
    Some(s) => s
    None => ""
  }
  @moonctl.parse_all(source, files, from=input)
}

///|
/// Read a `.api` spec and write the layered project tree — `etc/`, `internal/config`,
/// `internal/svc`, `internal/types`, `internal/handler`, `internal/logic`,
/// `internal/middleware` and the service entry point — under `dir`, naming everything
/// in `style`. A file that is already there is left as it is, except the routes and
/// the types, which follow the spec and are rewritten every run. `flat` instead
/// writes the whole scaffold to a single `<stem>.mbt`, as earlier versions did.
/// All IO failures are caught and reported so `main` never propagates an error.
async fn gen_api(input : String, opts : Opts) -> Unit {
  try {
    if opts.flat {
      let spec = read_spec(input)
      let out = replace_ext(input, ".api", ".mbt")
      @fs.write_file(out, @moonctl.generate(spec), create_mode=CreateOrTruncate)
      println("mctl: generated " + out + " from " + input)
      return
    }
    // A library named on the command line wins; otherwise the `home` the config
    // file carries is used, so a team sets it once. `--remote` is never taken from
    // the config: checking a repository out is a decision, not a default.
    let mut home = opts.home
    if home == "" && opts.remote == "" && @fs.exists(config_path()) {
      let cfg = read_config()
      home = cfg.home
    }
    let lib = @cli.library(home~, remote=opts.remote, branch=opts.branch)
    if @cli.is_bundled(lib) == false {
      return gen_api_through_library(input, opts, lib)
    }
    let spec = read_spec(input)
    write_tree(
      input,
      @moonctl.generate_tree(
        spec,
        style=@moonctl.Style::parse(opts.style),
        dir=opts.dir,
      ),
    )
  } catch {
    e => println("mctl: error generating from " + input + ": " + e.to_string())
  }
}

///|
/// `gen api` with a template library: check `--remote` out when that is what was
/// asked for, read the library's service template, and write what it renders. The
/// checkout is a temporary directory and is removed afterwards.
async fn gen_api_through_library(
  input : String,
  opts : Opts,
  lib : @cli.Library,
) -> Unit {
  let mut checkout = ""
  try {
    let root = if lib.home != "" {
      lib.home
    } else {
      let dir = checkout_remote(lib.remote, lib.branch) catch {
        e => return println("mctl: " + e.to_string())
      }
      checkout = dir
      dir
    }
    let entry = match @cli.find_template("api-service") {
      Some(t) => t
      None =>
        return println("mctl: the template library has no api-service entry")
    }
    let files : Array[@moonctl.TemplateFile] = []
    read_template_dir(@cli.template_dir(root, entry), files)
    if files.length() == 0 {
      println("mctl: no template files under " + @cli.template_dir(root, entry))
    } else {
      gen_api_from_library(input, root, opts.dir, files)
    }
  } catch {
    e => println("mctl: error reading the template library: " + e.to_string())
  }
  if checkout != "" {
    remove_checkout(checkout)
  }
}

///|
/// Remove a cloned template library. `git` marks the files in its object store
/// read-only on Windows, and a recursive remove refuses to delete those, so every
/// entry is made writable first.
async fn remove_checkout(dir : String) -> Unit {
  let writable = async fn(parent : String, names : Array[String]) -> Unit {
    for name in names {
      @fs.chmod(parent + "/" + name, 0o700) catch {
        _ => ()
      }
    }
  }
  @fs.walk(dir, writable, allow_failure=true) catch {
    _ => ()
  }
  @fs.chmod(dir, 0o700) catch {
    _ => ()
  }
  @fs.rmdir(dir, recursive=true) catch {
    e => println("mctl: could not remove " + dir + ": " + e.to_string())
  }
}

///|
/// Write the files of `tree` a run should touch: what moonctl owns always, what
/// it only seeds when it is not on disk yet.
async fn write_tree(input : String, tree : Array[@moonctl.TreeFile]) -> Unit {
  let here : Map[String, Bool] = Map([])
  for f in tree {
    if @fs.exists(f.path) {
      here[f.path] = true
    }
  }
  let files = @moonctl.tree_plan(tree, p => here.contains(p))
  for f in files {
    write_gen_file(f)
  }
  format_written(module_root(files), files)
  let kept = tree.length() - files.length()
  println(
    "mctl: wrote " +
    files.length().to_string() +
    " file(s) from " +
    input +
    (if kept == 0 {
      ""
    } else {
      "; kept the " + kept.to_string() + " already there"
    }),
  )
}
