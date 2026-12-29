///|
test "check_breaking detects tag change and parse_http_options extracts binding" {
  let old_src =
    #|syntax = "proto3";
    #|message User {
    #|  string id = 1;
    #|}
    #|service UserService {
    #|  rpc GetUser(User) returns (User);
    #|}
  let old_p = parse_proto(old_src)
  let new_src =
    #|syntax = "proto3";
    #|message User {
    #|  string id = 2;
    #|}
    #|service UserService {
    #|  rpc GetUser(User) returns (User);
    #|}
  let new_p = parse_proto(new_src)
  let changes = check_breaking(old_p, new_p)
  assert_true(changes.length() > 0)
  assert_eq(changes[0].rule, "FIELD_SAME_NUMBER")
  let http_src =
    #|rpc GetUser(GetUserReq) returns (User) {
    #|  option (google.api.http) = {
    #|    get: "/v1/users/{id}"
    #|  };
    #|}
  let bindings = parse_http_options(http_src)
  assert_eq(bindings.length(), 1)
  assert_eq(bindings[0].verb, "get")
  assert_eq(bindings[0].path, "/v1/users/{id}")
}
