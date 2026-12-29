///|
/// Cardinality annotation on a `sqlc`-style query comment.
#derive(Eq, Debug)
pub(all) enum QueryKind {
  One
  Many
  Exec
  ExecRows
  CopyFrom
}

///|
/// One parsed SQL query from a `queries.sql` file.
#derive(Eq, Debug)
pub(all) struct SqlQuery {
  name : String
  kind : QueryKind
  sql : String
  params : Array[String]
}

///|
/// Errors raised while parsing or type-checking SQL queries.
#derive(Eq, Debug)
pub(all) suberror SqlcError {
  InvalidHeader(line~ : Int32, msg~ : String)
  UnknownTable(query~ : String, table~ : String)
  UnknownColumn(query~ : String, table~ : String, column~ : String)
  ParamMismatch(query~ : String, msg~ : String)
}

///|
fn parse_kind(raw : String) -> QueryKind? {
  match raw {
    ":one" => Some(One)
    ":many" => Some(Many)
    ":exec" => Some(Exec)
    ":execrows" => Some(ExecRows)
    ":copyfrom" => Some(CopyFrom)
    _ => None
  }
}

///|
/// Extract bound parameter placeholders (`$1`, `?`, or `@name`) from SQL text.
pub fn extract_params(sql : String) -> Array[String] {
  let out : Array[String] = []
  let mut in_str = false
  let mut i : Int32 = 0
  let n = sql.length()
  while i < n {
    let c = sql[i]
    if c == '\'' {
      in_str = !in_str
      i = i + 1
      continue
    }
    if in_str {
      i = i + 1
      continue
    }
    if c == '?' {
      out.push("p" + (out.length() + 1).to_string())
      i = i + 1
    } else if c == '$' && i + 1 < n && sql[i + 1] >= '0' && sql[i + 1] <= '9' {
      let start = i
      i = i + 1
      while i < n && sql[i] >= '0' && sql[i] <= '9' {
        i = i + 1
      }
      let p = sql[start:i].to_owned()
      if !out.contains(p) {
        out.push(p)
      }
    } else if c == '@' && i + 1 < n && is_sql_ident(sql[i + 1]) {
      let start = i + 1
      i = i + 1
      while i < n && is_sql_ident(sql[i]) {
        i = i + 1
      }
      let p = sql[start:i].to_owned()
      if !out.contains(p) {
        out.push(p)
      }
    } else {
      i = i + 1
    }
  }
  out
}

///|
fn is_sql_ident(c : UInt16) -> Bool {
  (c >= 'a' && c <= 'z') ||
  (c >= 'A' && c <= 'Z') ||
  (c >= '0' && c <= '9') ||
  c == '_'
}

///|
/// Parse a `queries.sql` document containing `-- name: FnName :kind` blocks.
pub fn parse_queries(source : String) -> Array[SqlQuery] raise SqlcError {
  let out : Array[SqlQuery] = []
  let lines = @text.split_char(source, '\n')
  let mut cur_name = ""
  let mut cur_kind : QueryKind? = None
  let mut buf = ""
  let flush = fn() {
    match cur_kind {
      Some(kind) => {
        let sql = @text.trim(buf)
        if sql != "" {
          out.push({ name: cur_name, kind, sql, params: extract_params(sql), })
        }
      }
      None => ()
    }
    cur_name = ""
    cur_kind = None
    buf = ""
  }
  for idx = 0; idx < lines.length(); idx = idx + 1 {
    let no : Int32 = idx + 1
    let line = @text.trim(lines[idx])
    if @text.starts_with(line, "-- name:") {
      flush()
      let rest = @text.trim(line[8:].to_owned())
      let parts = @text.split_char(rest, ' ')
      let words : Array[String] = []
      for p in parts {
        let w = @text.trim(p)
        if w != "" {
          words.push(w)
        }
      }
      if words.length() != 2 {
        raise InvalidHeader(
          line=no,
          msg="expected `-- name: FnName :one|:many|:exec|:execrows|:copyfrom`",
        )
      }
      match parse_kind(words[1]) {
        Some(k) => {
          cur_name = words[0]
          cur_kind = Some(k)
        }
        None =>
          raise InvalidHeader(
            line=no,
            msg="unknown query kind \"" + words[1] + "\"",
          )
      }
    } else if @text.starts_with(line, "--") || line == "" {
      continue
    } else if cur_kind is Some(_) {
      buf = if buf == "" { line } else { buf + " " + line }
    }
  }
  flush()
  out
}
