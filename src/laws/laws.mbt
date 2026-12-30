///|
pub fn clamp_service_port(
  port : Int32,
) -> Int32 where {
  proof_ensure: r => valid_port(r),
} {
  if port < 1024 {
    1024
  } else if port > 65535 {
    65535
  } else {
    port
  }
}

///|
#proof_pure
pub fn is_valid_tier_order(
  provider_tier : Int32,
  consumer_tier : Int32,
) -> Bool {
  provider_tier >= 0 && consumer_tier >= provider_tier
}

///|
pub fn next_port(
  port : Int32,
) -> Int32 where {
  proof_require: port >= 1024 && port < 65535,
  proof_ensure: r => r > port && r <= 65535,
} {
  port + 1
}

///|
pub fn valid_port_preserved(
  port : Int32,
) -> Int32 where {
  proof_require: port >= 1024 && port <= 65535,
  proof_ensure: r => r == port,
} {
  if port < 1024 {
    1024
  } else if port > 65535 {
    65535
  } else {
    port
  }
}

///|
/// Generation Gap law: a `Once` file (`is_always == false`) that already exists
/// must return action `0` (Skip) and never overwrite author code (`1` = Write).
pub fn gap_decision_code(
  is_always : Bool,
  file_exists : Bool,
) -> Int32 where {
  proof_ensure: r => {
    (r == 0 || r == 1) &&
    ((is_always || !file_exists) || r == 0) &&
    (!(is_always || !file_exists) || r == 1)
  },
} {
  if is_always || !file_exists {
    1
  } else {
    0
  }
}

///|
/// Sandbox path law: a plugin output path carrying a parent traversal or
/// absolute-root flag is always rejected (returns `false`).
pub fn safe_path_decision(
  has_parent_ref : Bool,
  is_absolute : Bool,
  is_empty : Bool,
) -> Bool where {
  proof_ensure: r => !(has_parent_ref || is_absolute || is_empty) || !r,
} {
  !has_parent_ref && !is_absolute && !is_empty
}

///|
/// SQL parameter bijection law: emitted binding count equals parsed placeholder
/// count for any non-negative placeholder count.
pub fn sqlc_binding_count(
  placeholders : Int32,
) -> Int32 where {
  proof_require: placeholders >= 0,
  proof_ensure: r => r == placeholders && r >= 0,
} {
  placeholders
}

///|
/// Foreign-key topological order law: a parent table rank must strictly precede
/// a child table rank when migrating schemas without cycles.
#proof_pure
pub fn is_valid_fk_order(parent_rank : Int32, child_rank : Int32) -> Bool {
  parent_rank >= 0 && child_rank > parent_rank
}

///|
/// SemVer pin upgrade monotonicity law: choosing the upgraded major/minor/patch
/// version never downgrades below the currently pinned version tuple.
pub fn upgrade_minor_monotonic(
  current : Int32,
  candidate : Int32,
) -> Int32 where {
  proof_require: current >= 0 && candidate >= 0,
  proof_ensure: r => r >= current && r >= candidate,
} {
  if candidate > current {
    candidate
  } else {
    current
  }
}

///|
/// Destructive migration guard law: a migration with blocking hazards may only
/// proceed when `allow_destructive` is explicitly enabled.
#proof_pure
pub fn migration_allowed(
  has_blocking_hazard : Bool,
  allow_destructive : Bool,
) -> Bool {
  !has_blocking_hazard || allow_destructive
}

///|
/// Doctor verdict law: `doctor` passes if and only if error count is zero,
/// regardless of warning count.
pub fn doctor_ok_iff_zero_errors(
  errors : Int32,
  warns : Int32,
) -> Bool where {
  proof_require: errors >= 0 && warns >= 0,
  proof_ensure: r => r == (errors == 0),
} {
  errors == 0
}

///|
/// Service port conflict law: two valid ports conflict if and only if they are
/// equal.
pub fn port_conflict_detected(
  port_a : Int32,
  port_b : Int32,
) -> Bool where {
  proof_require: port_a >= 1024 &&
  port_a <= 65535 &&
  port_b >= 1024 &&
  port_b <= 65535,
  proof_ensure: r => r == (port_a == port_b),
} {
  port_a == port_b
}

///|
/// Migration checksum gate law: a migration may proceed only when expected and
/// actual checksum digests match.
pub fn checksum_gate_allows(
  expected : Int32,
  actual : Int32,
) -> Bool where {
  proof_require: expected >= 0 && actual >= 0,
  proof_ensure: r => !r || expected == actual,
} {
  expected == actual
}

///|
/// Tier dependency law: a consumer at `consumer_tier` may import a provider at
/// `provider_tier` if and only if `provider_tier <= consumer_tier`.
pub fn tier_edge_allowed(
  provider_tier : Int32,
  consumer_tier : Int32,
) -> Bool where {
  proof_require: provider_tier >= 0 && consumer_tier >= 0,
  proof_ensure: r => r == (provider_tier <= consumer_tier),
} {
  provider_tier <= consumer_tier
}
