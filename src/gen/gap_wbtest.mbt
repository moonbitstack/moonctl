///|
test "generation gap protects existing logic and appends missing stubs" {
  assert_eq(gap_path("internal/types/types.mbt"), "internal/types/types.g.mbt")
  assert_true(is_generated_path("internal/routes.g.mbt"))
  assert_false(is_generated_path("internal/logic/user.mbt"))
  let existing = "pub fn login() -> Unit {\n  // hand-written\n}\n"
  match plan_gap(Once, true, ["login", "logout"], existing) {
    PatchStubs(missing) => {
      assert_eq(missing, ["logout"])
      let patched = append_missing_stubs(existing, missing)
      assert_true(patched.contains("// hand-written"))
      assert_true(patched.contains("pub fn logout()"))
    }
    _ => fail("expected PatchStubs")
  }
  assert_eq(plan_gap(Once, true, ["login"], existing), Skip)
  assert_eq(plan_gap(Always, true, ["login"], existing), Write)
}
