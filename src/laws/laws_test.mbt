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
