// Reverse import tests: OpenAPI 3.1, OpenAPI 3.0, Swagger 2.0, and YAML -> @api.Spec / .api.

///|
let roundtrip_api : String =
  #|info (
  #|  title: "orders"
  #|  desc: "Order management API"
  #|  version: "1.2.0"
  #|)
  #|
  #|type CreateOrderReq {
  #|  item String `json:"item"`
  #|  count Int32 `json:"count,default=1"`
  #|  note String `json:"note,optional"`
  #|}
  #|
  #|type OrderResp {
  #|  id Int64 `json:"id"`
  #|  status String `json:"status,options=pending|paid"`
  #|}
  #|
  #|@server (
  #|  group: orders
  #|)
  #|service orders {
  #|  @doc "Create an order"
  #|  @handler createOrder
  #|  post /orders (CreateOrderReq) returns (OrderResp)
  #|
  #|  @doc "Fetch one order"
  #|  @handler getOrder
  #|  get /orders/:id returns (OrderResp)
  #|
  #|  @handler watchOrders
  #|  get /orders/stream returns (stream OrderResp)
  #|}

///|
test "parse_openapi round-trips OpenAPI 3.1, OpenAPI 3.0, and Swagger 2.0" {
  let orig = @api.parse(roundtrip_api)
  for
    ver in [DocVersion::OpenApi31, DocVersion::OpenApi30, DocVersion::Swagger20] {
    let doc = openapi_document(orig, version=ver)
    let back = parse_openapi(doc)
    assert_eq(back.service, "orders")
    assert_eq(back.types.length(), 2)
    assert_eq(back.routes.length(), 3)

    let mut saw_create = false
    let mut saw_get = false
    let mut saw_stream = false
    for r in back.routes {
      if r.handler == "createOrder" {
        saw_create = true
        assert_eq(r.verb, "POST")
        assert_eq(r.path, "/orders")
        assert_eq(r.summary, "Create an order")
        assert_eq(r.req, "CreateOrderReq")
        assert_eq(r.resp, "OrderResp")
        assert_false(r.stream)
      } else if r.handler == "getOrder" {
        saw_get = true
        assert_eq(r.verb, "GET")
        assert_eq(r.path, "/orders/:id")
        assert_eq(r.resp, "OrderResp")
      } else if r.handler == "watchOrders" {
        saw_stream = true
        assert_true(r.stream)
        assert_eq(r.resp, "OrderResp")
      }
    }
    assert_true(saw_create)
    assert_true(saw_get)
    assert_true(saw_stream)

    // Re-emitting to `.api` text parses cleanly with `@api.parse`.
    let api_text = spec_to_api(back)
    let reparsed = @api.parse(api_text)
    assert_eq(reparsed.routes.length(), 3)
    assert_eq(reparsed.types.length(), 2)
  }
}

///|
test "import_openapi accepts both JSON and YAML documents" {
  let yaml_doc =
    #|openapi: "3.1.0"
    #|info:
    #|  title: "Catalog"
    #|  version: "2.0.0"
    #|paths:
    #|  /books/{isbn}:
    #|    get:
    #|      operationId: getBook
    #|      summary: Fetch book
    #|      responses:
    #|        "200":
    #|          description: OK
    #|          content:
    #|            application/json:
    #|              schema:
    #|                $ref: "#/components/schemas/Book"
    #|components:
    #|  schemas:
    #|    Book:
    #|      type: object
    #|      required:
    #|        - isbn
    #|      properties:
    #|        isbn:
    #|          type: string
    #|        pages:
    #|          type: integer
    #|          format: int32
    #|
  let text = import_openapi(yaml_doc)
  assert_true(text.contains("service catalog"))
  assert_true(text.contains("get /books/:isbn returns (Book)"))
  assert_true(text.contains("type Book"))
  let spec = @api.parse(text)
  assert_eq(spec.service, "catalog")
  assert_eq(spec.routes.length(), 1)
  assert_eq(spec.routes[0].path, "/books/:isbn")
}

///|
test "parse_openapi and import_openapi refuse invalid documents" {
  let bad_cases : Array[String] = [
    "", "{}", "{\"paths\":{}}", "{\"openapi\":\"3.1.0\"}",
  ]
  for raw in bad_cases {
    let refused = try {
      ignore(import_openapi(raw))
      false
    } catch {
      _ => true
    }
    assert_true(refused)
  }
}
