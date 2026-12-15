///|
/// Wave 8 integrations: CLI spec/completions, cache-aside, semver pins, CSV seed/DDL, and tree filtering.
///
///     moon run src/examples/20-wave8-integrations --target native
#coverage.skip
fn main raise {
  // 1. CLI spec, parse, and shell completions (@mooncli)
  let spec_cli = @moonctl.cli_spec(version="0.14.8")
  let outcome = @moonctl.parse_cli(["gen", "api", "--dir", "out"])
  let bash_comp = @moonctl.complete_shell(@mooncli.Shell::Bash)
  let is_run = outcome is @mooncli.Outcome::Run(_)
  println(
    "cli: subcommands=\{spec_cli.subcommands.length()} run=\{is_run} bash_len=\{bash_comp.length()}",
  )

  // 2. Cache-aside helpers (@moonkart)
  let cache : @moonkart.Cache[String, String] = @moonctl.kart_cache(cap=8L)
  let found = @moonctl.cache_aside_find(cache, "user:1", () => Some("Alice"))
  @moonctl.cache_aside_write(cache, "user:1", "Alice v2", _ => ())
  @moonctl.cache_aside_evict(cache, "user:1", () => ())
  let found_str = found.unwrap_or("none")
  println("cache: found=\{found_str} size=\{cache.size()}")

  // 3. Semver validation and pin upgrades (@moonsver)
  let ver = @moonctl.validate_version("0.14.8")
  let mod_txt =
    #|name = "example/app"
    #|import {
    #|  "moonbitstack/moondb@0.4.3",
    #|}
  let (_, msgs) = @moonctl.upgrade_pins_checked(
    mod_txt,
    ["moonbitstack/moondb"],
    "0.5.0",
  )
  let pin_warnings = @moonctl.validate_pins()
  println(
    "semver: v=\{ver} upgrade=\{msgs[0]} pin_warnings=\{pin_warnings.length()}",
  )

  // 4. CSV seed parsing, SQL generation, and DDL inference (@mooncsv)
  let csv = "id,name,score\n1,Alice,9.5\n2,Bob,\n"
  let (headers, rows) = @moonctl.parse_csv_seed(csv)
  let sql = @moonctl.generate_seed_sql("users", csv)
  let ddl = @moonctl.infer_ddl_from_csv("users", csv)
  let has_insert = sql.contains("INSERT INTO users")
  println(
    "csv: cols=\{headers.length()} rows=\{rows.length()} ddl_cols=\{ddl.columns.length()} sql_has_insert=\{has_insert}",
  )

  // 5. Glob tree filtering (@moonglob)
  let api_spec = @moonctl.parse("service greet {\n  get /ping ping\n}\n")
  let tree = @moonctl.generate_tree(api_spec)
  let kept = @moonctl.filter_tree(tree, "etc/*.yaml\n")
  println("tree: total=\{tree.length()} kept=\{kept.length()}")
}
