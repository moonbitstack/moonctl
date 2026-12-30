// `mctl doctor` — workspace, manifest, generated-file, config, port, and tier
// health diagnostics. Pure Sans-I/O core: every function accepts text/maps and
// returns structured findings, safe auto-fix patches, and text/JSON reports.

///|
/// Severity of a single `doctor` diagnostic finding.
#derive(Eq, Debug)
pub(all) enum DoctorSeverity {
  Ok
  Warn
  Error
}

///|
/// One diagnostic finding reported by `run_doctor`.
#derive(Eq, Debug)
pub(all) struct DoctorFinding {
  code : String
  severity : DoctorSeverity
  target : String
  message : String
  fixable : Bool
}

///|
/// Aggregated result of running all `doctor` checks against a workspace snapshot.
#derive(Eq, Debug)
pub(all) struct DoctorReport {
  ok : Bool
  findings : Array[DoctorFinding]
  error_count : Int32
  warn_count : Int32
}

///|
/// Pure snapshot of a project workspace inspected by `run_doctor`.
pub(all) struct DoctorInput {
  moon_mod : String
  pkg_imports : Array[String]
  expected_pins : Map[String, String]
  generated : Map[String, String]
  expected_generated : Map[String, String]
  configs : Map[String, String]
  service_ports : Array[(String, Int32)]
  tier_edges : Array[(String, Int32, String, Int32)]
}

///|
/// An empty workspace snapshot that passes every check.
pub fn DoctorInput::empty() -> DoctorInput {
  {
    moon_mod: "",
    pkg_imports: [],
    expected_pins: Map([]),
    generated: Map([]),
    expected_generated: Map([]),
    configs: Map([]),
    service_ports: [],
    tier_edges: [],
  }
}

///|
fn finding(
  code : String,
  severity : DoctorSeverity,
  target : String,
  message : String,
  fixable~ : Bool = false,
) -> DoctorFinding {
  { code, severity, target, message, fixable, }
}

///|
/// Check `moon.mod` pins for invalid SemVer syntax or drift from `expected_pins`.
pub fn check_pin_skew(
  moon_mod : String,
  expected_pins : Map[String, String],
) -> Array[DoctorFinding] {
  let out : Array[DoctorFinding] = []
  if moon_mod == "" {
    return out
  }
  for msg in check_pins_semver(moon_mod) {
    out.push(finding("PIN_SEMVER", Error, "moon.mod", msg))
  }
  for pair in mod_pins(moon_mod) {
    let (name, current) = (pair.0, pair.1)
    match expected_pins.get(name) {
      Some(want) =>
        if current != want {
          let msg = "pinned at " + current + ", expected " + want
          out.push(finding("PIN_SKEW", Error, name, msg, fixable=true))
        }
      None => ()
    }
  }
  out
}

///|
/// Check for pinned dependencies in `moon.mod` that no package imports.
/// Returns no findings when `pkg_imports` is empty (caller did not supply imports).
pub fn check_dead_deps(
  moon_mod : String,
  pkg_imports : Array[String],
) -> Array[DoctorFinding] {
  let out : Array[DoctorFinding] = []
  if moon_mod == "" || pkg_imports.length() == 0 {
    return out
  }
  for pair in mod_pins(moon_mod) {
    let name = pair.0
    let mut used = false
    for imp in pkg_imports {
      if imp == name || @text.starts_with(imp, name + "/") {
        used = true
        break
      }
    }
    if !used {
      out.push(
        finding(
          "DEAD_DEP",
          Warn,
          name,
          "pinned in moon.mod but not imported by any package",
        ),
      )
    }
  }
  out
}

///|
/// Detect missing or stale `.g.mbt` generated files relative to `expected`.
pub fn check_generated_drift(
  actual : Map[String, String],
  expected : Map[String, String],
) -> Array[DoctorFinding] {
  let out : Array[DoctorFinding] = []
  for path, want in expected {
    match actual.get(path) {
      None =>
        out.push(
          finding(
            "GEN_MISSING",
            Error,
            path,
            "generated file is missing",
            fixable=true,
          ),
        )
      Some(got) =>
        if got != want {
          out.push(
            finding(
              "GEN_DRIFT",
              Error,
              path,
              "generated file is out of date with its spec",
              fixable=true,
            ),
          )
        }
    }
  }
  out
}

///|
/// Check whether a YAML config text defines `key:` at the start of a line.
fn yaml_has_key(text : String, key : String) -> Bool {
  let needle = key + ":"
  for line in @text.split_char(text, '\n') {
    let trimmed = @text.trim(line)
    if trimmed == "" || trimmed[0] == '#' {
      continue
    }
    if @text.starts_with(trimmed, needle) {
      return true
    }
  }
  false
}

///|
/// Check `etc/*.yaml` config blobs for missing required top-level keys.
pub fn check_required_configs(
  configs : Map[String, String],
  required_keys~ : Array[String] = ["Name", "Host", "Port"],
) -> Array[DoctorFinding] {
  let out : Array[DoctorFinding] = []
  for path, text in configs {
    for key in required_keys {
      if !yaml_has_key(text, key) {
        let msg = "missing required key \"" + key + "\""
        out.push(finding("CFG_MISSING_KEY", Error, path, msg))
      }
    }
  }
  out
}

///|
/// Detect duplicate service ports and out-of-range ports (`< 1024 || > 65535`).
pub fn check_port_conflicts(
  service_ports : Array[(String, Int32)],
) -> Array[DoctorFinding] {
  let out : Array[DoctorFinding] = []
  let seen : Map[Int32, String] = Map([])
  for entry in service_ports {
    let service = entry.0
    let port = entry.1
    if port < 1024 || port > 65535 {
      let msg = "port " + port.to_string() + " is outside 1024..65535"
      out.push(finding("PORT_RANGE", Warn, service, msg))
    }
    match seen.get(port) {
      Some(other) => {
        let msg = "port " + port.to_string() + " conflicts with " + other
        out.push(finding("PORT_CONFLICT", Error, service, msg))
      }
      None => seen[port] = service
    }
  }
  out
}

///|
/// Detect illegal reverse cross-layer imports (`provider_tier > consumer_tier`).
pub fn check_tier_edges(
  edges : Array[(String, Int32, String, Int32)],
) -> Array[DoctorFinding] {
  let out : Array[DoctorFinding] = []
  for edge in edges {
    let (consumer, consumer_tier, provider, provider_tier) = edge
    if provider_tier > consumer_tier {
      let msg = "tier " +
        consumer_tier.to_string() +
        " cannot import higher tier " +
        provider_tier.to_string()
      out.push(
        finding("TIER_REVERSE", Error, consumer + " -> " + provider, msg),
      )
    }
  }
  out
}

///|
/// Run all workspace health checks and aggregate them into a `DoctorReport`.
pub fn run_doctor(input : DoctorInput) -> DoctorReport {
  let findings : Array[DoctorFinding] = []
  for f in check_pin_skew(input.moon_mod, input.expected_pins) {
    findings.push(f)
  }
  for f in check_dead_deps(input.moon_mod, input.pkg_imports) {
    findings.push(f)
  }
  for f in check_generated_drift(input.generated, input.expected_generated) {
    findings.push(f)
  }
  for f in check_required_configs(input.configs) {
    findings.push(f)
  }
  for f in check_port_conflicts(input.service_ports) {
    findings.push(f)
  }
  for f in check_tier_edges(input.tier_edges) {
    findings.push(f)
  }
  let mut error_count = 0
  let mut warn_count = 0
  for f in findings {
    match f.severity {
      Error => error_count = error_count + 1
      Warn => warn_count = warn_count + 1
      Ok => ()
    }
  }
  { ok: error_count == 0, findings, error_count, warn_count, }
}

///|
/// Apply safe automatic fixes to a `DoctorInput`: align skewed `moon.mod` pins
/// to `expected_pins` and sync missing/stale generated files from
/// `expected_generated`. Returns the updated snapshot and human-readable actions.
pub fn fix_doctor(input : DoctorInput) -> (DoctorInput, Array[String]) {
  let actions : Array[String] = []
  let mut next_mod = input.moon_mod
  for name, want in input.expected_pins {
    match pin_module(next_mod, name, want) {
      (updated, Some(change)) => {
        next_mod = updated
        actions.push("pin: " + change)
      }
      (_, None) => ()
    }
  }
  let next_gen : Map[String, String] = Map([])
  for path, content in input.generated {
    next_gen[path] = content
  }
  for path, want in input.expected_generated {
    match next_gen.get(path) {
      None => {
        next_gen[path] = want
        actions.push("regen: created " + path)
      }
      Some(got) =>
        if got != want {
          next_gen[path] = want
          actions.push("regen: updated " + path)
        }
    }
  }
  let updated : DoctorInput = {
    ..input,
    moon_mod: next_mod,
    generated: next_gen,
  }
  (updated, actions)
}

///|
fn severity_label(s : DoctorSeverity) -> String {
  match s {
    Ok => "ok"
    Warn => "warn"
    Error => "error"
  }
}

///|
/// Render a `DoctorReport` as a concise human-readable terminal report.
pub fn format_doctor_text(report : DoctorReport) -> String {
  let lines : Array[String] = []
  if report.findings.length() == 0 {
    lines.push("doctor: ok (0 errors, 0 warnings)")
    return @text.join_lines(lines)
  }
  for f in report.findings {
    let tag = if f.fixable { " [fixable]" } else { "" }
    lines.push(
      severity_label(f.severity) +
      " " +
      f.code +
      " " +
      f.target +
      ": " +
      f.message +
      tag,
    )
  }
  let status = if report.ok { "ok" } else { "failed" }
  lines.push(
    "doctor: " +
    status +
    " (" +
    report.error_count.to_string() +
    " error(s), " +
    report.warn_count.to_string() +
    " warning(s))",
  )
  @text.join_lines(lines)
}

///|
/// Render a `DoctorReport` as machine-readable JSON.
pub fn format_doctor_json(report : DoctorReport) -> String {
  let items : Array[Json] = []
  for f in report.findings {
    let obj : Map[String, Json] = {
      "code": Json(f.code),
      "severity": Json(severity_label(f.severity)),
      "target": Json(f.target),
      "message": Json(f.message),
      "fixable": Json(f.fixable),
    }
    items.push(Json(obj))
  }
  let root : Map[String, Json] = {
    "ok": Json(report.ok),
    "error_count": Json(report.error_count.to_double()),
    "warn_count": Json(report.warn_count.to_double()),
    "findings": Json(items),
  }
  @json.dumps(Json(root), indent=2)
}
