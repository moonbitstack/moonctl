///|
/// Four-layer `@moonknob` configuration resolution for `moonctl` CLI runs:
/// `Preset < File < Env < Flag`. Every knob records its winning origin and any
/// overridden layers in `@moonknob.Provenance`.
#derive(Eq, Debug)
pub(all) struct CliKnobs {
  style : String
  dir : String
  port : Int32
  check : Bool
  allow_destructive : Bool
  template : String
}

///|
/// Default preset values for a `moonctl` invocation.
pub fn CliKnobs::default() -> CliKnobs {
  {
    style: "gozero",
    dir: ".",
    port: 8080,
    check: false,
    allow_destructive: false,
    template: "",
  }
}

///|
/// Optional overrides supplied by a single layer (config file, env, or flags).
#derive(Eq, Debug)
pub(all) struct KnobPatch {
  style : String?
  dir : String?
  port : Int32?
  check : Bool?
  allow_destructive : Bool?
  template : String?
}

///|
/// Empty patch that overrides nothing.
pub fn KnobPatch::empty() -> KnobPatch {
  {
    style: None,
    dir: None,
    port: None,
    check: None,
    allow_destructive: None,
    template: None,
  }
}

///|
fn apply_patch(
  base : CliKnobs,
  base_origin : @moonknob.Origin,
  patch : KnobPatch,
  origin : @moonknob.Origin,
  merge : @moonknob.Merge,
  prov : @moonknob.Provenance,
) -> CliKnobs {
  let style = merge.pick_traced(
    prov,
    "style",
    base.style,
    base_origin,
    patch.style,
    origin,
  )
  let dir = merge.pick_traced(
    prov,
    "dir",
    base.dir,
    base_origin,
    patch.dir,
    origin,
  )
  let port = merge.pick_traced(
    prov,
    "port",
    base.port,
    base_origin,
    patch.port,
    origin,
  )
  let check = merge.pick_traced(
    prov,
    "check",
    base.check,
    base_origin,
    patch.check,
    origin,
  )
  let allow_destructive = merge.pick_traced(
    prov,
    "allow_destructive",
    base.allow_destructive,
    base_origin,
    patch.allow_destructive,
    origin,
  )
  let template = merge.pick_traced(
    prov,
    "template",
    base.template,
    base_origin,
    patch.template,
    origin,
  )
  { style, dir, port, check, allow_destructive, template, }
}

///|
/// Resolve `Preset < File < Env < Flag` using `@moonknob.Chain` and return both
/// the settled `CliKnobs` and its provenance trace.
#callsite(autofill(loc))
pub fn resolve_knobs(
  preset~ : CliKnobs = CliKnobs::default(),
  file~ : KnobPatch = KnobPatch::empty(),
  file_path~ : String = "mctl.yaml",
  env~ : KnobPatch = KnobPatch::empty(),
  flags~ : KnobPatch = KnobPatch::empty(),
  loc~ : SourceLoc,
) -> (CliKnobs, @moonknob.Provenance) {
  let base_origin = @moonknob.Origin::Preset
  let file_origin = @moonknob.Origin::File(path=file_path, line=1, col=1)
  let env_origin = @moonknob.Origin::Env("MCTL_*")
  let flag_origin = @moonknob.Origin::Flat(param="flag", loc=loc.to_string())
  @moonknob.Chain::of(preset, origin=base_origin)
  .layer(file_origin, fn(cur, merge, prov) {
    apply_patch(cur, base_origin, file, file_origin, merge, prov)
  })
  .layer(env_origin, fn(cur, merge, prov) {
    apply_patch(cur, file_origin, env, env_origin, merge, prov)
  })
  .layer(flag_origin, fn(cur, merge, prov) {
    apply_patch(cur, env_origin, flags, flag_origin, merge, prov)
  })
  .settle(wins=@moonknob.Wins::Extra, site="moonctl.cli", loc~)
}
