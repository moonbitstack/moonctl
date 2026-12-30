///|
/// Write a scaffolded project's files, creating nested directories as needed, and
/// report the tree that was written.
async fn write_scaffold(
  label : String,
  files : Array[@moonctl.GenFile],
) -> Unit {
  try {
    for f in files {
      write_gen_file(f)
    }
    format_written(module_root(files), files)
    println(
      "mctl: scaffolded " +
      label +
      " (" +
      files.length().to_string() +
      " file(s))",
    )
  } catch {
    e => println("mctl: scaffold error: " + e.to_string())
  }
}

///|
fn usage() -> Unit {
  println(@moonctl.usage_text(MCTL_VERSION))
}

///|
/// `args` without its first `n` words — the arguments of a sub-command.
fn tail(args : Array[String], n : Int32) -> Array[String] {
  let out : Array[String] = []
  for i = n; i < args.length(); i = i + 1 {
    out.push(args[i])
  }
  out
}

///|
/// The flags a command line carried, apart from its words.
priv struct Opts {
  style : String
  dir : String
  flat : Bool
  home : String
  remote : String
  branch : String
}

///|
/// Split a command line into its positional words and the flags mctl understands.
/// Both `--style go_zero` and `--style=go_zero` are read.
fn split_flags(argv : Array[String]) -> (Array[String], Opts) {
  let words : Array[String] = []
  let mut style = "gozero"
  let mut dir = ""
  let mut flat = false
  let mut home = ""
  let mut remote = ""
  let mut branch = @moonctl.default_branch
  let mut i = 0
  while i < argv.length() {
    let a = argv[i]
    if a == "--flat" {
      flat = true
      i = i + 1
    } else if @text.starts_with(a, "--") {
      let rest = a[2:].to_owned()
      let eq = @text.index_of_str(rest, "=")
      let (name, inline) = if eq >= 0 {
        (rest[0:eq].to_owned(), Some(rest[eq + 1:].to_owned()))
      } else {
        (rest, None)
      }
      if name == "style" ||
        name == "dir" ||
        name == "home" ||
        name == "remote" ||
        name == "branch" {
        // `--flag value` and `--flag=value` both read; a value flag with nothing
        // after it keeps its default rather than swallowing the next command word.
        let from_next = inline is None && i + 1 < argv.length()
        let value = match inline {
          Some(v) => Some(v)
          None => if from_next { Some(argv[i + 1]) } else { None }
        }
        match value {
          Some(v) =>
            if name == "style" {
              style = v
            } else if name == "dir" {
              dir = v
            } else if name == "home" {
              home = v
            } else if name == "remote" {
              remote = v
            } else {
              branch = v
            }
          None => words.push(a)
        }
        i = i + (if from_next { 2 } else { 1 })
      } else {
        words.push(a)
        i = i + 1
      }
    } else {
      words.push(a)
      i = i + 1
    }
  }
  (words, { style, dir, flat, home, remote, branch, })
}

///|
/// `argv` without the `--write` / `-w` flag, and whether it carried one. Only
/// `mctl api format --write` reads it, so it is taken out before the command line is
/// split into words and the flags every generator shares.
fn take_write_flag(argv : Array[String]) -> (Array[String], Bool) {
  let out : Array[String] = []
  let mut write = false
  for a in argv {
    if a == "--write" || a == "-w" {
      write = true
    } else {
      out.push(a)
    }
  }
  (out, write)
}

///|
/// Dispatch a `gen <what> <file>` sub-command. `rpc` and `proto` are synonyms
/// (proto → moonrpc), so both spellings work.
async fn dispatch(what : String, file : String, opts : Opts) -> Unit {
  match what {
    "api" => gen_api(file, opts)
    "proto" | "rpc" => gen_rpc(file, opts)
    "model" => gen_model(file, opts)
    "mongo" => model_mongo(file)
    "cache" => model_cache(file)
    "gateway" => gateway(file)
    "crud" => gen_crud(file, opts)
    "doc" => gen_doc(file)
    "gql" => gen_gql(file, opts)
    "mcp" => gen_mcp(file, opts)
    "agent" => gen_agent(file)
    "datasource" => gen_datasource(file, "datasource_model.mbt")
    _ => usage()
  }
}

///|
/// Shared command-line driver for the `moonctl`, `mctl`, and `mct` binaries.
/// `@env.args()[0]` is the executable path on native, so the sub-command starts
/// at index 1. Commands: `gen <what> <file>` (and its `generate` synonym),
/// `model datasource <dsn>`, the `api|rpc|gql|mcp|model new <name>` project
/// scaffolds, `docker`/`kube <name>`, and `plugin <exe> <file>`.
pub async fn run_cli() -> Unit {
  let argv = @env.args()
  let rest : Array[String] = []
  for i = 1; i < argv.length(); i = i + 1 {
    rest.push(argv[i])
  }
  if rest.length() > 0 && rest[0] == "serve" {
    return cmd_serve(tail(rest, 1))
  }
  let (rest, write) = take_write_flag(rest)
  let (args, opts) = split_flags(rest)
  let n = args.length()
  if n >= 3 && (args[0] == "gen" || args[0] == "generate") {
    dispatch(args[1], args[2], opts)
  } else if n >= 3 && args[0] == "model" && args[1] == "datasource" {
    gen_datasource(args[2], "datasource_model.mbt")
  } else if n == 0 || args[0] == "help" {
    usage()
  } else if args[0] == "completion" {
    cmd_completion(if n >= 2 { args[1] } else { "" })
  } else if args[0] == "template" {
    cmd_template(tail(args, 1))
  } else if args[0] == "config" {
    cmd_config(tail(args, 1))
  } else if args[0] == "doctor" {
    cmd_doctor(tail(args, 1))
  } else if args[0] == "env" {
    cmd_env()
  } else if args[0] == "bug" {
    cmd_bug(if n >= 2 { args[1] } else { "" })
  } else if args[0] == "upgrade" {
    cmd_upgrade(if n >= 2 { args[1] } else { MCTL_VERSION })
  } else if n >= 2 && args[0] == "migrate" {
    cmd_migrate(args[1])
  } else if n >= 2 && args[0] == "quickstart" {
    cmd_quickstart(args[1])
  } else if n >= 4 &&
    args[0] == "model" &&
    args[1] == "mysql" &&
    args[2] == "datasource" {
    gen_datasource_for("mysql", args[3])
  } else if n >= 4 &&
    args[0] == "model" &&
    args[1] == "pg" &&
    args[2] == "datasource" {
    gen_datasource_for("pg", args[3])
  } else if n >= 3 && args[0] == "model" && args[1] == "mongo" {
    model_mongo(args[2])
  } else if n >= 3 && args[0] == "model" && args[1] == "cache" {
    model_cache(args[2])
  } else if n >= 2 && args[0] == "gateway" {
    gateway(args[1])
  } else if n >= 3 && args[0] == "api" && args[1] == "format" {
    api_format(args[2], write)
  } else if n >= 3 && args[0] == "api" && args[1] == "validate" {
    api_validate(args[2])
  } else if n >= 3 && args[0] == "api" && args[1] == "doc" {
    api_doc(args[2])
  } else if n >= 3 && args[0] == "api" && args[1] == "from-openapi" {
    api_from_openapi(args[2])
  } else if n >= 3 && args[0] == "api" && args[1] == "ts" {
    api_client(args[2], @moonctl.Lang::TypeScript)
  } else if n >= 3 && args[0] == "api" && args[1] == "dart" {
    api_client(args[2], @moonctl.Lang::Dart)
  } else if n >= 3 && args[0] == "api" && args[1] == "kt" {
    api_client(args[2], @moonctl.Lang::Kotlin)
  } else if n >= 3 && args[0] == "api" && args[1] == "java" {
    api_client(args[2], @moonctl.Lang::Java)
  } else if n >= 3 && args[0] == "api" && args[1] == "new" {
    write_scaffold("api project " + args[2], @moonctl.scaffold_api(args[2]))
  } else if n >= 3 && args[0] == "rpc" && args[1] == "new" {
    write_scaffold("rpc project " + args[2], @moonctl.scaffold_rpc(args[2]))
  } else if n >= 3 && args[0] == "gql" && args[1] == "new" {
    write_scaffold("gql project " + args[2], @moonctl.scaffold_gql(args[2]))
  } else if n >= 3 && args[0] == "mcp" && args[1] == "new" {
    write_scaffold("mcp project " + args[2], @moonctl.scaffold_mcp(args[2]))
  } else if n >= 3 && args[0] == "model" && args[1] == "new" {
    write_scaffold("model project " + args[2], @moonctl.scaffold_model(args[2]))
  } else if n >= 2 && args[0] == "docker" {
    write_scaffold("docker files", @moonctl.scaffold_docker(args[1]))
  } else if n >= 2 && args[0] == "kube" {
    write_scaffold("kube manifests", @moonctl.scaffold_kube(args[1]))
  } else if n >= 3 && args[0] == "plugin" {
    run_plugin(args[1], args[2], opts)
  } else {
    usage()
  }
}
