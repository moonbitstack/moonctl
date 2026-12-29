///|
test "migrate diffs ddl, flags destructive changes, and verifies checksum" {
  let old_ddl =
    #|CREATE TABLE users (
    #|  id INT PRIMARY KEY,
    #|  legacy TEXT
    #|);
  let new_ddl =
    #|CREATE TABLE users (
    #|  id INT PRIMARY KEY,
    #|  email TEXT NOT NULL
    #|);
  let plan = plan_migration("0001", old_ddl, new_ddl)
  assert_true(plan.up_sql.contains("ADD COLUMN email"))
  assert_true(plan.up_sql.contains("DROP COLUMN legacy"))
  assert_true(has_blocking_hazards(plan.hazards))
  assert_true(verify_checksum(plan.checksum, plan.up_sql))
  assert_false(verify_checksum(plan.checksum, plan.up_sql + " -- tampered"))
}
