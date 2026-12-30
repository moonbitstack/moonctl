///|
test "moonctl formal laws" {
  assert_eq(@laws.clamp_service_port(80), 1024)
  assert_eq(@laws.clamp_service_port(70000), 65535)
  assert_eq(@laws.clamp_service_port(8080), 8080)
  assert_true(@laws.is_valid_tier_order(1, 3))
  assert_false(@laws.is_valid_tier_order(3, 1))
  assert_eq(@laws.next_port(8080), 8081)
  assert_eq(@laws.valid_port_preserved(1024), 1024)
  assert_eq(@laws.valid_port_preserved(8080), 8080)
  assert_eq(@laws.valid_port_preserved(65535), 65535)
}

///|
test "moonctl extended formal laws" {
  assert_eq(@laws.gap_decision_code(false, true), 0)
  assert_eq(@laws.gap_decision_code(false, false), 1)
  assert_eq(@laws.gap_decision_code(true, true), 1)
  assert_false(@laws.safe_path_decision(true, false, false))
  assert_false(@laws.safe_path_decision(false, true, false))
  assert_false(@laws.safe_path_decision(false, false, true))
  assert_true(@laws.safe_path_decision(false, false, false))
  assert_eq(@laws.sqlc_binding_count(3), 3)
  assert_true(@laws.is_valid_fk_order(0, 1))
  assert_false(@laws.is_valid_fk_order(2, 2))
  assert_eq(@laws.upgrade_minor_monotonic(5, 3), 5)
  assert_eq(@laws.upgrade_minor_monotonic(5, 9), 9)
  assert_false(@laws.migration_allowed(true, false))
  assert_true(@laws.migration_allowed(true, true))
  assert_true(@laws.migration_allowed(false, false))
  assert_true(@laws.doctor_ok_iff_zero_errors(0, 3))
  assert_false(@laws.doctor_ok_iff_zero_errors(1, 0))
  assert_true(@laws.port_conflict_detected(8080, 8080))
  assert_false(@laws.port_conflict_detected(8080, 8081))
  assert_true(@laws.checksum_gate_allows(42, 42))
  assert_false(@laws.checksum_gate_allows(42, 99))
  assert_true(@laws.tier_edge_allowed(1, 6))
  assert_false(@laws.tier_edge_allowed(6, 1))
}
