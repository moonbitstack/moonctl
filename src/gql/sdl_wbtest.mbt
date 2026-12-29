///|
test "parse_sdl parses types, inputs, enums, scalars, unions and converts to spec" {
  let src =
    #|scalar DateTime
    #|enum Role {
    #|  ADMIN
    #|  USER
    #|}
    #|type User {
    #|  id: ID!
    #|  name: String!
    #|}
    #|input CreateUserInput {
    #|  name: String!
    #|}
    #|type Query {
    #|  getUser(id: ID!): User
    #|}
    #|type Mutation {
    #|  createUser(input: CreateUserInput!): User!
    #|}
  let schema = parse_sdl(src)
  assert_eq(schema.defs.length(), 6)
  let spec = sdl_to_spec(schema, service="users")
  assert_eq(spec.service, "users")
  assert_eq(spec.routes.length(), 2)
  assert_eq(spec.routes[0].verb, "get")
  assert_eq(spec.routes[1].verb, "post")
}
