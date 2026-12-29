///|
/// A statically inferred projection column or query parameter.
#derive(Eq, Debug)
pub(all) struct TypedColumn {
  name : String
  mbt_type : String
  nullable : Bool
}

///|
/// A compiled query ready for code generation.
#derive(Eq, Debug)
pub(all) struct CompiledQuery {
  query : SqlQuery
  table : String
  columns : Array[TypedColumn]
  param_types : Array[String]
}

///|
fn find_keyword_value(sql : String, kw : String) -> String {
  let upper = sql.to_upper()
  let words : Array[String] = []
  let orig : Array[String] = []
  let mut i : Int32 = 0
  let n = sql.length()
  while i < n {
    while i < n && (@text.is_ws(sql[i]) || sql[i] == ',' || sql[i] == ';') {
      i = i + 1
    }
    if i >= n {
      break
    }
    let start = i
    while i < n && !@text.is_ws(sql[i]) && sql[i] != ',' && sql[i] != ';' {
      i = i + 1
    }
    words.push(upper[start:i].to_owned())
    orig.push(sql[start:i].to_owned())
  }
  for idx = 0; idx + 1 < words.length(); idx = idx + 1 {
    if words[idx] == kw {
      return orig[idx + 1]
    }
  }
  ""
}

///|
fn extract_select_list(sql : String) -> Array[String] {
  let upper = sql.to_upper()
  let mut s_pos : Int32 = -1
  let mut f_pos : Int32 = -1
  for i = 0; i + 6 <= upper.length(); i = i + 1 {
    if s_pos < 0 && upper[i:i + 6].to_owned() == "SELECT" {
      s_pos = i + 6
    } else if s_pos >= 0 &&
      i + 4 <= upper.length() &&
      upper[i:i + 4].to_owned() == "FROM" {
      f_pos = i
      break
    }
  }
  if s_pos < 0 || f_pos <= s_pos {
    return []
  }
  let body = @text.trim(sql[s_pos:f_pos].to_owned())
  let out : Array[String] = []
  for part in @text.split_char(body, ',') {
    let p = @text.trim(part)
    if p != "" {
      out.push(p)
    }
  }
  out
}

///|
fn strip_alias(expr : String) -> String {
  let parts = @text.split_char(expr, '.')
  let last = @text.trim(parts[parts.length() - 1])
  let words = @text.split_char(last, ' ')
  @text.trim(words[0])
}

///|
/// Type-check and infer result columns for one `SqlQuery` against a `Catalog`.
pub fn infer_query(
  catalog : Catalog,
  query : SqlQuery,
) -> CompiledQuery raise SqlcError {
  let upper = query.sql.to_upper()
  let is_select = @text.starts_with(upper, "SELECT")
  let table = if is_select {
    find_keyword_value(query.sql, "FROM")
  } else if @text.starts_with(upper, "INSERT") {
    find_keyword_value(query.sql, "INTO")
  } else if @text.starts_with(upper, "UPDATE") {
    find_keyword_value(query.sql, "UPDATE")
  } else if @text.starts_with(upper, "DELETE") {
    find_keyword_value(query.sql, "FROM")
  } else {
    ""
  }
  let left_join_table = find_keyword_value(query.sql, "LEFT")
  let has_left_join = left_join_table.to_upper() == "JOIN"
  let columns : Array[TypedColumn] = []
  if is_select {
    if table == "" {
      raise UnknownTable(query=query.name, table="")
    }
    let tbl = match catalog.table(table) {
      Some(t) => t
      None => raise UnknownTable(query=query.name, table~)
    }
    let sel = extract_select_list(query.sql)
    if sel.length() == 1 && sel[0] == "*" {
      for c in tbl.columns {
        columns.push({
          name: c.name,
          mbt_type: if c.nullable {
            c.type_ + "?"
          } else {
            c.type_
          },
          nullable: c.nullable,
        })
      }
    } else {
      for item in sel {
        let col_name = strip_alias(item)
        match catalog.column(table, col_name) {
          Some(c) => {
            let nullable = c.nullable || has_left_join
            columns.push({
              name: c.name,
              mbt_type: if nullable {
                c.type_ + "?"
              } else {
                c.type_
              },
              nullable,
            })
          }
          None => raise UnknownColumn(query=query.name, table~, column=col_name)
        }
      }
    }
  }
  let param_types : Array[String] = []
  for _p in query.params {
    param_types.push("String")
  }
  { query, table, columns, param_types, }
}
