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
