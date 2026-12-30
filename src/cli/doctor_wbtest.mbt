///|
test "doctor reports ok on clean workspace" {
  let input = DoctorInput::empty()
  let report = run_doctor(input)
  assert_true(report.ok)
  assert_eq(report.error_count, 0)
  assert_eq(report.warn_count, 0)
  assert_eq(report.findings.length(), 0)
  assert_eq(format_doctor_text(report), "doctor: ok (0 errors, 0 warnings)")
  assert_true(has(format_doctor_json(report), "\"ok\": true"))
}

///|
test "doctor detects pin skew, dead deps, drift, config gaps, port conflicts, and reverse tiers" {
  let mod =
    #|name = "example/svc"
    #|import {
    #|  "moonbitstack/moondb@0.4.0",
    #|  "moonbitstack/unused@0.1.0",
    #|}
  let input : DoctorInput = {
    moon_mod: mod,
    pkg_imports: ["moonbitstack/moondb/sql"],
    expected_pins: { "moonbitstack/moondb": "0.6.0" },
    generated: { "src/routes.g.mbt": "// stale" },
    expected_generated: {
      "src/routes.g.mbt": "// fresh",
      "src/types.g.mbt": "// new",
    },
    configs: { "etc/svc.yaml": "Name: svc\nHost: 0.0.0.0\n" },
    service_ports: [("api", 8080), ("admin", 8080), ("priv", 80)],
    tier_edges: [("base", 1, "backend", 6), ("api", 6, "base", 1)],
  }
  let report = run_doctor(input)
  assert_false(report.ok)
  let codes : Array[String] = []
  for f in report.findings {
    codes.push(f.code)
  }
  assert_true(codes.contains("PIN_SKEW"))
  assert_true(codes.contains("DEAD_DEP"))
  assert_true(codes.contains("GEN_DRIFT"))
  assert_true(codes.contains("GEN_MISSING"))
  assert_true(codes.contains("CFG_MISSING_KEY"))
  assert_true(codes.contains("PORT_CONFLICT"))
  assert_true(codes.contains("PORT_RANGE"))
  assert_true(codes.contains("TIER_REVERSE"))
  let text = format_doctor_text(report)
  assert_true(has(text, "doctor: failed"))
  assert_true(has(text, "[fixable]"))
  let json = format_doctor_json(report)
  assert_true(has(json, "\"PIN_SKEW\""))
  assert_true(has(json, "\"GEN_DRIFT\""))
}

///|
test "fix_doctor repairs skewed pins and stale generated files" {
  let mod =
    #|name = "example/svc"
    #|import {
    #|  "moonbitstack/moondb@0.4.0",
    #|}
  let input : DoctorInput = {
    moon_mod: mod,
    pkg_imports: ["moonbitstack/moondb"],
    expected_pins: { "moonbitstack/moondb": "0.6.0" },
    generated: { "src/routes.g.mbt": "// stale" },
    expected_generated: {
      "src/routes.g.mbt": "// fresh",
      "src/types.g.mbt": "// new",
    },
    configs: Map([]),
    service_ports: [("api", 8080)],
    tier_edges: [("api", 6, "base", 1)],
  }
  let before = run_doctor(input)
  assert_false(before.ok)
  assert_eq(before.error_count, 3)
  let (fixed, actions) = fix_doctor(input)
  assert_eq(actions.length(), 3)
  let after = run_doctor(fixed)
  assert_true(after.ok)
  assert_eq(after.error_count, 0)
  assert_eq(after.warn_count, 0)
}

///|
test "check_pin_skew reports invalid semver pins" {
  let mod =
    #|name = "example/bad"
    #|import {
    #|  "moonbitstack/moondb@not-a-semver",
    #|}
  let findings = check_pin_skew(mod, Map([]))
  assert_eq(findings.length(), 1)
  assert_eq(findings[0].code, "PIN_SEMVER")
  assert_false(findings[0].fixable)
}

///|
test "check_required_configs ignores comments and finds keys" {
  let findings = check_required_configs({
    "etc/ok.yaml": "# Host: ignored\nName: demo\nHost: 127.0.0.1\nPort: 8080\n",
  })
  assert_eq(findings.length(), 0)
}
