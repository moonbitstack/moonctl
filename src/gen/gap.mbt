///|
/// Generation Gap planning helpers (`Regen::Always` `.g.mbt` vs `Regen::Once`).
#derive(Eq, Debug)
pub(all) enum GapMode {
  Always
  Once
}

///|
/// Decision returned for one target file during regeneration.
#derive(Eq, Debug)
pub(all) enum GapAction {
  Write
  Skip
  PatchStubs(Array[String])
}

///|
/// Convert a MoonBit source path to its generated `.g.mbt` counterpart.
pub fn gap_path(path : String) -> String {
  if @text.ends_with(path, ".g.mbt") {
    path
  } else if @text.ends_with(path, ".mbt") {
    path[0:path.length() - 4].to_owned() + ".g.mbt"
  } else {
    path + ".g.mbt"
  }
}

///|
/// Whether `path` follows the Generation Gap `.g.mbt` convention.
pub fn is_generated_path(path : String) -> Bool {
  @text.ends_with(path, ".g.mbt")
}

///|
/// Decide whether to write, skip, or incrementally patch stubs for one file.
pub fn plan_gap(
  mode : GapMode,
  exists : Bool,
  expected_handlers : Array[String],
  existing_source : String,
) -> GapAction {
  match mode {
    Always => Write
    Once =>
      if !exists {
        Write
      } else {
        let missing = missing_stub_names(expected_handlers, existing_source)
        if missing.length() == 0 {
          Skip
        } else {
          PatchStubs(missing)
        }
      }
  }
}

///|
/// Return handler names from `expected` that do not yet appear as a `fn <name>`
/// definition inside `source`.
pub fn missing_stub_names(
  expected : Array[String],
  source : String,
) -> Array[String] {
  let out : Array[String] = []
  let lines = @text.split_char(source, '\n')
  for name in expected {
    let mut found = false
    for line in lines {
      let t = @text.trim(line)
      if @text.starts_with(t, "pub fn " + name + "(") ||
        @text.starts_with(t, "fn " + name + "(") ||
        @text.starts_with(t, "pub async fn " + name + "(") ||
        @text.starts_with(t, "async fn " + name + "(") {
        found = true
        break
      }
    }
    if !found {
      out.push(name)
    }
  }
  out
}

///|
/// Append empty MoonBit handler stubs for each missing name without touching
/// any existing line in `source`.
pub fn append_missing_stubs(source : String, missing : Array[String]) -> String {
  if missing.length() == 0 {
    return source
  }
  let mut out = source
  if out != "" && !@text.ends_with(out, "\n") {
    out = out + "\n"
  }
  for name in missing {
    out = out +
      "\n///|\n" +
      "pub fn " +
      name +
      "() -> Unit {\n" +
      "  ignore(())\n" +
      "}\n"
  }
  out
}
