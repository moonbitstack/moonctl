///|
test "parse_csv_seed, generate_seed_sql, and export_seed_csv round-trip" {
  let csv =
    #|id,name,score,active,note
    #|1,Alice,9.5,true,O'Reilly
    #|2,Bob,,false,
  let (headers, rows) = parse_csv_seed(csv)
  assert_eq(headers, ["id", "name", "score", "active", "note"])
  assert_eq(rows.length(), 2)
  let sql = generate_seed_sql("users", csv)
  assert_eq(
    sql.contains(
      "INSERT INTO users (id, name, score, active, note) VALUES (1, 'Alice', 9.5, true, 'O''Reilly');",
    ),
    true,
  )
  assert_eq(
    sql.contains(
      "INSERT INTO users (id, name, score, active, note) VALUES (2, 'Bob', NULL, false, NULL);",
    ),
    true,
  )
  let dumped = export_seed_csv(headers, rows)
  let (h2, r2) = parse_csv_seed(dumped)
  assert_eq(h2, headers)
  assert_eq(r2, rows)
}

///|
test "infer_ddl_from_csv infers types, primary key, and nullability" {
  let csv =
    #|id,name,score,active
    #|1,Alice,9.5,true
    #|2,Bob,,false
  let tbl = infer_ddl_from_csv("users", csv)
  assert_eq(tbl.name, "users")
  assert_eq(tbl.columns.length(), 4)
  assert_eq(tbl.columns[0].name, "id")
  assert_eq(tbl.columns[0].type_, "Int64")
  assert_eq(tbl.columns[0].primary_key, true)
  assert_eq(tbl.columns[1].type_, "String")
  assert_eq(tbl.columns[2].type_, "Double")
  assert_eq(tbl.columns[2].nullable, true)
  assert_eq(tbl.columns[3].type_, "Bool")
}
