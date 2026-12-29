///|
test "openapi ref cycle guard and security schemes extraction" {
  let schemas : Map[String, Json] = {
    "Node": Json::object({ "type": Json::string("object") }),
  }
  let visited : Array[String] = []
  assert_true(
    resolve_ref_safe("#/components/schemas/Node", schemas, visited) is Some(_),
  )
  assert_true(
    resolve_ref_safe("#/components/schemas/Node", schemas, visited) is None,
  )
  let doc = Json::object({
    "components": Json::object({
      "securitySchemes": Json::object({
        "bearerAuth": Json::object({ "type": Json::string("http") }),
      }),
    }),
  })
  let schemes = extract_security_schemes(doc)
  assert_eq(schemes.length(), 1)
  assert_eq(schemes[0].0, "bearerAuth")
}
