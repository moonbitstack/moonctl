///|
test "resolve_knobs applies preset < file < env < flag precedence" {
  let (knobs, prov) = resolve_knobs(
    file={ ..KnobPatch::empty(), style: Some("parse"), port: Some(9000), },
    env={ ..KnobPatch::empty(), port: Some(9090), dir: Some("out"), },
    flags={
      ..KnobPatch::empty(),
      port: Some(8888),
      allow_destructive: Some(true),
    },
  )
  assert_eq(knobs.style, "parse")
  assert_eq(knobs.dir, "out")
  assert_eq(knobs.port, 8888)
  assert_true(knobs.allow_destructive)
  assert_false(knobs.check)
  assert_true(prov.contains("port"))
}
