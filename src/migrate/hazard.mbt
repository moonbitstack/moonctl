///|
/// A destructive or lock-risk migration warning detected before execution.
#derive(Eq, Debug)
pub(all) struct Hazard {
  severity : String
  code : String
  message : String
}

///|
/// Inspect schema changes for destructive operations that require
/// `--allow-destructive` before running against a live database.
pub fn check_hazards(changes : Array[SchemaChange]) -> Array[Hazard] {
  let hazards : Array[Hazard] = []
  for ch in changes {
    match ch {
      DropTable(name) =>
        hazards.push({
          severity: "error",
          code: "DROP_TABLE",
          message: "dropping table `" + name + "` permanently deletes all rows",
        })
      DropColumn(table~, column~) =>
        hazards.push({
          severity: "error",
          code: "DROP_COLUMN",
          message: "dropping column `" + table + "." + column + "` loses data",
        })
      AddColumn(table~, column~) =>
        if !column.nullable && !column.primary_key {
          hazards.push({
            severity: "warning",
            code: "NOT_NULL_NO_DEFAULT",
            message: "adding NOT NULL column `" +
            table +
            "." +
            column.name +
            "` without a default may fail on non-empty tables",
          })
        }
      _ => ()
    }
  }
  hazards
}

///|
/// Whether any hazard blocks automatic execution without `--allow-destructive`.
pub fn has_blocking_hazards(hazards : Array[Hazard]) -> Bool {
  for h in hazards {
    if h.severity == "error" {
      return true
    }
  }
  false
}
