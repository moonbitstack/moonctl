///|
/// Parse a CSV seed table with header row via `@mooncsv`.
pub fn parse_csv_seed(
  csv_text : StringView,
  dialect~ : @mooncsv.Dialect = @mooncsv.Dialect::csv(),
) -> (Array[String], Array[Array[String]]) raise @mooncsv.Refused {
  let (hdr, records) = @mooncsv.parse_string(csv_text, dialect~)
  let headers = match hdr {
    Some(h) => h.fields().to_owned()
    None => []
  }
  let rows = records.map(r => r.fields().to_owned())
  (headers, rows)
}

///|
fn is_int_literal(s : String) -> Bool {
  if s == "" {
    return false
  }
  let start = if s[0] == '-' { 1 } else { 0 }
  if start >= s.length() {
    return false
  }
  for i = start; i < s.length(); i = i + 1 {
    let c = s[i]
    if c < '0' || c > '9' {
      return false
    }
  }
  true
}

///|
fn is_float_literal(s : String) -> Bool {
  if s == "" {
    return false
  }
  let start = if s[0] == '-' { 1 } else { 0 }
  if start >= s.length() {
    return false
  }
  let mut dots = 0
  let mut digits = 0
  for i = start; i < s.length(); i = i + 1 {
    let c = s[i]
    if c == '.' {
      dots += 1
    } else if c >= '0' && c <= '9' {
      digits += 1
    } else {
      return false
    }
  }
  dots == 1 && digits > 0
}

///|
fn is_bool_literal(s : String) -> Bool {
  s == "true" || s == "false"
}

///|
fn sql_literal(cell : String) -> String {
  let trimmed = @text.trim(cell)
  if trimmed == "" {
    "NULL"
  } else if is_int_literal(trimmed) ||
    is_float_literal(trimmed) ||
    is_bool_literal(trimmed) {
    trimmed
  } else {
    "'" + cell.replace_all(old="'", new="''") + "'"
  }
}

///|
/// Generate parameterized/escaped SQL `INSERT` seed statements from CSV data.
pub fn generate_seed_sql(
  table : String,
  csv_text : StringView,
  dialect~ : @mooncsv.Dialect = @mooncsv.Dialect::csv(),
) -> String raise @mooncsv.Refused {
  let (headers, rows) = parse_csv_seed(csv_text, dialect~)
  if headers.length() == 0 || rows.length() == 0 {
    return ""
  }
  let cols = headers.join(", ")
  let out : Array[String] = []
  for row in rows {
    let vals : Array[String] = []
    for i = 0; i < headers.length(); i = i + 1 {
      let cell = if i < row.length() { row[i] } else { "" }
      vals.push(sql_literal(cell))
    }
    out.push(
      "INSERT INTO " +
      table +
      " (" +
      cols +
      ") VALUES (" +
      vals.join(", ") +
      ");",
    )
  }
  @text.join_lines(out)
}

///|
/// Infer a [`DdlTable`] schema from CSV headers and sample rows, directly
/// composable with `generate_crud_from_ddl`.
pub fn infer_ddl_from_csv(
  table : String,
  csv_text : StringView,
  dialect~ : @mooncsv.Dialect = @mooncsv.Dialect::csv(),
) -> DdlTable raise @mooncsv.Refused {
  let (headers, rows) = parse_csv_seed(csv_text, dialect~)
  let columns : Array[DdlColumn] = []
  for i = 0; i < headers.length(); i = i + 1 {
    let name = @text.trim(headers[i])
    let mut nullable = false
    let mut all_int = true
    let mut all_float = true
    let mut all_bool = true
    let mut saw_non_empty = false
    for row in rows {
      let cell = if i < row.length() { @text.trim(row[i]) } else { "" }
      if cell == "" {
        nullable = true
        continue
      }
      saw_non_empty = true
      if !is_int_literal(cell) {
        all_int = false
      }
      if !is_int_literal(cell) && !is_float_literal(cell) {
        all_float = false
      }
      if !is_bool_literal(cell) {
        all_bool = false
      }
    }
    let type_ = if !saw_non_empty {
      "String"
    } else if all_int {
      "Int64"
    } else if all_float {
      "Double"
    } else if all_bool {
      "Bool"
    } else {
      "String"
    }
    columns.push({
      name,
      type_,
      primary_key: name == "id",
      nullable,
      default_: None,
      unique: false,
    })
  }
  { name: table, columns, indexes: [], foreign_keys: [], }
}

///|
/// Export seed rows back to CSV via `@mooncsv.dumps`.
pub fn export_seed_csv(
  headers : ArrayView[String],
  rows : ArrayView[Array[String]],
  dialect~ : @mooncsv.Dialect = @mooncsv.Dialect::csv(),
) -> String raise @mooncsv.Refused {
  @mooncsv.dumps(rows, headers~, dialect~)
}
