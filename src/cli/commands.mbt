// The command table. `mctl help` prints it, `mctl completion` completes from it and
// the README lists it, so there is one description of every command and no second
// place for one to fall out of date.

///|
/// One command: what it is called, the line that shows how to call it, and one
/// sentence saying what it does.
pub(all) struct Command {
  name : String
  usage : String
  summary : String
}

///|
/// Every command mctl accepts, in the order `help` prints them: the generators, the
/// scaffolds, the spec tools, then the housekeeping.
pub fn commands() -> Array[Command] {
  [
    {
      name: "serve",
      usage: "mctl serve [package] [--reload] [--reload-dir dir] [--reload-delay seconds] [-- args]",
      summary: "build a server and run it, and with --reload do it again whenever a source changes",
    },
    {
      name: "gen",
      usage: "mctl gen <api|rpc|model|crud|doc|gql|mcp|agent> <file>",
      summary: "generate a project tree, models or a document from a spec",
    },
    {
      name: "api",
      usage: "mctl api <format|validate|doc|from-openapi|ts|dart|kt|java> <file>",
      summary: "work on a .api spec itself: format it, check it, document it, import OpenAPI, or generate a client",
    },
    {
      name: "model",
      usage: "mctl model <new|datasource|mysql|pg|mongo|cache> …",
      summary: "read a schema — DDL, a live database, a spec — and write moonorm models",
    },
    {
      name: "gateway",
      usage: "mctl gateway <file.proto>",
      summary: "scaffold an HTTP gateway that fronts a moonrpc service",
    },
    {
      name: "migrate",
      usage: "mctl migrate <file.api>",
      summary: "write the SQL migrations a spec's models imply",
    },
    {
      name: "quickstart",
      usage: "mctl quickstart <name>",
      summary: "scaffold, generate and build a service in one step",
    },
    {
      name: "template",
      usage: "mctl template <list|show|init|export> [name] [dir]",
      summary: "the bundled template library, a starter library, or a starting spec",
    },
    {
      name: "upgrade",
      usage: "mctl upgrade [version]",
      summary: "move the moonbitstack pins in moon.mod to a release",
    },
    {
      name: "config",
      usage: "mctl config <list|get|set|path|migrate> [key] [value]",
      summary: "read and write the mctl configuration file",
    },
    {
      name: "completion",
      usage: "mctl completion <bash|zsh|fish|powershell>",
      summary: "print a shell completion script for mctl",
    },
    {
      name: "bug",
      usage: "mctl bug [title]",
      summary: "print a bug report pre-filled with the environment",
    },
    {
      name: "env",
      usage: "mctl env",
      summary: "show the configuration mctl would use and where it came from",
    },
    {
      name: "docker",
      usage: "mctl docker <name>",
      summary: "write a Dockerfile and .dockerignore for a service",
    },
    {
      name: "kube",
      usage: "mctl kube <name>",
      summary: "write deployment and service manifests for a service",
    },
    {
      name: "plugin",
      usage: "mctl plugin <exe> <file.api>",
      summary: "run an external plugin over a spec, reading and writing JSON",
    },
    {
      name: "doctor",
      usage: "mctl doctor [--json]",
      summary: "check moon.mod pins, configs, and workspace health",
    },
    { name: "help", usage: "mctl help", summary: "print this message", },
  ]
}

///|
/// The words a shell should complete at the first position.
pub fn command_names() -> Array[String] {
  let out : Array[String] = []
  for c in commands() {
    out.push(c.name)
  }
  out
}

///|
/// The second word of a command that takes a sub-command, for a completion script
/// that completes two levels deep.
pub fn subcommands(name : String) -> Array[String] {
  match name {
    "gen" => ["api", "rpc", "model", "crud", "doc", "gql", "mcp", "agent"]
    "api" =>
      [
        "format", "validate", "doc", "from-openapi", "ts", "dart", "kt", "java",
        "new",
      ]
    "model" => ["new", "datasource", "mysql", "pg", "mongo", "cache"]
    "rpc" => ["new"]
    "gql" => ["new"]
    "mcp" => ["new"]
    "template" => ["list", "show", "init", "export"]
    "config" => ["list", "get", "set", "path", "migrate"]
    "completion" => ["bash", "zsh", "fish", "powershell"]
    _ => []
  }
}

///|
/// The `mctl help` page: what mctl is, then one line per command, then the flags
/// every generator shares.
pub fn usage_text(version : String) -> String {
  let out : Array[String] = []
  out.push(
    "mctl " +
    version +
    " — a spec-driven generator for MoonBit services (← goctl)",
  )
  out.push("")
  out.push("usage:")
  let width = 34
  for c in commands() {
    out.push("  " + pad(c.usage, width) + c.summary)
  }
  out.push("")
  out.push("flags:")
  out.push(
    "  " +
    pad("--home <path>", width) +
    "use this template home instead of the bundled library",
  )
  out.push(
    "  " +
    pad("--remote <url>", width) +
    "read the template library from this git remote",
  )
  out.push(
    "  " +
    pad("--branch <name>", width) +
    "the branch of --remote to read (default: main)",
  )
  out.push(
    "  " +
    pad("--style <template>", width) +
    "how generated names are spelled: gozero (default), goZero, go_zero, …",
  )
  out.push(
    "  " +
    pad("--dir <path>", width) +
    "write the tree under <path> instead of here",
  )
  out.push(
    "  " +
    pad("--flat", width) +
    "write one <file>.mbt instead of a project tree",
  )
  out.push(
    "  " +
    pad("--write", width) +
    "rewrite the input file in place (api format)",
  )
  out.push("")
  out.push("`generate` is a synonym for `gen`, and `proto` for `rpc`.")
  out.push(
    "A .api spec may `import` others; they are read relative to the file that imports them.",
  )
  @text.join_lines(out)
}

///|
/// `s` padded with spaces to `n`, or returned as it is when it is longer.
fn pad(s : String, n : Int32) -> String {
  if s.length() >= n {
    return s + " "
  }
  let mut out = s
  while out.length() < n {
    out = out + " "
  }
  out
}

///|
/// Full `@mooncli.Spec` for `mctl`, derived from `commands()` and `subcommands()`
/// with global template/output options (`Preset < Config < Env < Cli`).
pub fn cli_spec(version~ : String = "0.18.1") -> @mooncli.Spec {
  let subs : Array[@mooncli.Spec] = []
  for c in commands() {
    if c.name == "help" {
      continue
    }
    let children : Array[@mooncli.Spec] = []
    for sub in subcommands(c.name) {
      children.push(@mooncli.Spec::of(sub, about=c.name + " " + sub))
    }
    subs.push(@mooncli.Spec::of(c.name, about=c.summary, subcommands=children))
  }
  @mooncli.Spec::of(
    "mctl",
    version~,
    about="a spec-driven generator for MoonBit services (<- goctl)",
    flags=[
      @mooncli.FlagSpec::of(
        "flat",
        long="flat",
        about="write one <file>.mbt instead of a project tree",
        global=true,
      ),
      @mooncli.FlagSpec::of(
        "write",
        long="write",
        about="rewrite the input file in place (api format)",
        global=true,
      ),
    ],
    options=[
      @mooncli.OptSpec::of(
        "home",
        long="home",
        about="use this template home instead of the bundled library",
        env="MOONCTL_HOME",
        config_key="home",
        global=true,
      ),
      @mooncli.OptSpec::of(
        "remote",
        long="remote",
        about="read the template library from this git remote",
        env="MOONCTL_REMOTE",
        config_key="remote",
        global=true,
      ),
      @mooncli.OptSpec::of(
        "branch",
        long="branch",
        about="the branch of --remote to read (default: main)",
        env="MOONCTL_BRANCH",
        config_key="branch",
        default_val="main",
        global=true,
      ),
      @mooncli.OptSpec::of(
        "style",
        long="style",
        about="how generated names are spelled: gozero, goZero, go_zero",
        env="MOONCTL_STYLE",
        config_key="style",
        default_val="gozero",
        global=true,
      ),
      @mooncli.OptSpec::of(
        "dir",
        long="dir",
        about="write the tree under <path> instead of here",
        global=true,
      ),
    ],
    subcommands=subs,
  )
}

///|
/// Parse `mctl` arguments via `@mooncli` with 4-layer precedence.
pub fn parse_cli(
  args : ArrayView[String],
  env~ : Map[String, String] = {},
  config~ : Map[String, String] = {},
  version~ : String = "0.18.1",
) -> @mooncli.Outcome raise @mooncli.Refused {
  cli_spec(version~).parse(args, env~, config~)
}

///|
/// Render shell completion via `@mooncli.complete`.
pub fn complete_shell(
  shell : @mooncli.Shell,
  version~ : String = "0.18.1",
) -> String {
  @mooncli.complete(cli_spec(version~), shell)
}

///|
/// A shell completion script for `shell`, or "" for a shell mctl has none for.
/// Generated from `cli_spec()` via `@mooncli.complete`.
pub fn completion(shell : String) -> String {
  match shell.to_lower() {
    "bash" => complete_shell(@mooncli.Shell::Bash)
    "zsh" => complete_shell(@mooncli.Shell::Zsh)
    "fish" => complete_shell(@mooncli.Shell::Fish)
    "powershell" | "pwsh" => complete_shell(@mooncli.Shell::Pwsh)
    _ => ""
  }
}
