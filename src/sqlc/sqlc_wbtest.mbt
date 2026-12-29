///|
test "sqlc compiles valid queries and rejects unknown columns" {
  let ddl =
    #|CREATE TABLE users (
    #|  id INT PRIMARY KEY,
    #|  email TEXT NOT NULL,
    #|  bio TEXT
    #|);
  let queries =
    #|-- name: GetUser :one
    #|SELECT id, email FROM users WHERE id = $1;
    #|-- name: ListUsers :many
    #|SELECT * FROM users;
    #|-- name: DeleteUser :exec
    #|DELETE FROM users WHERE id = $1;
  let emitted = compile_sql(ddl, queries)
  assert_true(emitted.contains("pub async fn get_user("))
  assert_true(emitted.contains("pub async fn list_users("))
  assert_true(emitted.contains("pub async fn delete_user("))
  assert_true(emitted.contains("&@moondb.AsyncDriver"))
  let bad =
    #|-- name: Bad :one
    #|SELECT nonexistent FROM users;
  let failed = try {
    ignore(compile_sql(ddl, bad))
    false
  } catch {
    UnknownColumn(..) => true
    _ => false
  }
  assert_true(failed)
}
