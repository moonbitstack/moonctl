///|
/// A generated reversible SQL migration plus its deterministic checksum.
#derive(Eq, Debug)
pub(all) struct MigrationPlan {
  version : String
  up_sql : String
  down_sql : String
  checksum : String
  hazards : Array[Hazard]
}

///|
/// FNV-1a 64-bit hex fingerprint for migration ledger integrity verification.
pub fn checksum_sql(sql : String) -> String {
  let mut h : UInt64 = 0xcbf29ce484222325UL
  for i = 0; i < sql.length(); i = i + 1 {
    h = h ^ sql[i].to_int().to_uint64()
    h = h * 0x100000001b3UL
  }
  h.to_string()
}

///|
/// Verify a stored migration checksum against current file content.
pub fn verify_checksum(expected : String, sql : String) -> Bool {
  checksum_sql(sql) == expected
}

///|
fn sql_type_of(mbt_type : String) -> String {
  match mbt_type {
    "Int" | "Int32" => "INT"
    "Int64" => "BIGINT"
    "Double" | "Float" => "DOUBLE PRECISION"
    "Bool" => "BOOLEAN"
    "Bytes" => "BLOB"
    _ => "TEXT"
  }
}

///|
fn emit_create_table_sql(t : @model.DdlTable) -> String {
  let cols : Array[String] = []
  for c in t.columns {
    let mut part = c.name + " " + sql_type_of(c.type_)
    if c.primary_key {
      part = part + " PRIMARY KEY"
    }
    if !c.nullable && !c.primary_key {
      part = part + " NOT NULL"
    }
    cols.push(part)
  }
  "CREATE TABLE " + t.name + " (" + @text.join(cols, ", ") + ");"
}

///|
/// Render a declarative `MigrationPlan` (`up.sql` / `down.sql` + hazards + checksum).
pub fn plan_migration(
  version : String,
  current_ddl : String,
  target_ddl : String,
) -> MigrationPlan {
  let cur = @model.parse_ddl(current_ddl)
  let tgt = @model.parse_ddl(target_ddl)
  let changes = diff_tables(cur, tgt)
  let hazards = check_hazards(changes)
  let up_lines : Array[String] = []
  let down_lines : Array[String] = []
  for ch in changes {
    match ch {
      CreateTable(t) => {
        up_lines.push(emit_create_table_sql(t))
        down_lines.push("DROP TABLE IF EXISTS " + t.name + ";")
      }
      DropTable(name) => {
        up_lines.push("DROP TABLE " + name + ";")
        down_lines.push("-- irreversible: restore table " + name)
      }
      AddColumn(table~, column~) => {
        let nn = if column.nullable { "" } else { " NOT NULL" }
        up_lines.push(
          "ALTER TABLE " +
          table +
          " ADD COLUMN " +
          column.name +
          " " +
          sql_type_of(column.type_) +
          nn +
          ";",
        )
        down_lines.push(
          "ALTER TABLE " + table + " DROP COLUMN " + column.name + ";",
        )
      }
      DropColumn(table~, column~) => {
        up_lines.push("ALTER TABLE " + table + " DROP COLUMN " + column + ";")
        down_lines.push(
          "-- irreversible: restore column " + table + "." + column,
        )
      }
      AddIndex(table~, index~) => {
        let uniq = if index.unique { "UNIQUE " } else { "" }
        up_lines.push(
          "CREATE " +
          uniq +
          "INDEX " +
          index.name +
          " ON " +
          table +
          " (" +
          @text.join(index.columns, ", ") +
          ");",
        )
        down_lines.push("DROP INDEX IF EXISTS " + index.name + ";")
      }
    }
  }
  let up_sql = @text.join(up_lines, "\n")
  let down_sql = @text.join(down_lines, "\n")
  { version, up_sql, down_sql, checksum: checksum_sql(up_sql), hazards, }
}
