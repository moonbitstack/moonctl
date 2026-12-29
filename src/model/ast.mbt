// The `model` sub-command's SQL front end: parse a `CREATE TABLE` DDL and emit a
// moonorm data-access layer for it. goctl reads a live MySQL/Postgres schema (or a
// `.sql` file) and generates a model with typed CRUD; this is the `.sql`-file half
// of that, transliterated. The generated code compiles against moonbitstack/moonorm +
// moonbitstack/moondb, and its statements are all parameterised, so a generated CRUD call
// is injection-safe by construction.

///|
/// One parsed column of a `CREATE TABLE` statement: the SQL column `name`, the
/// MoonBit `type_` its SQL type maps to (`Int`/`Int64`/`String`/`Double`/`Bool`/
/// `Bytes`), whether it is a primary key, whether it accepts NULL, its literal
/// `DEFAULT` clause if any (kept as source text — it is emitted into DDL comments,
/// never bound), and whether the column itself carries `UNIQUE`.
pub(all) struct DdlColumn {
  name : String
  type_ : String
  mut primary_key : Bool
  nullable : Bool
  default_ : String?
  unique : Bool
}

///|
/// An index the DDL asked for, from `CREATE INDEX`, a `UNIQUE`/`KEY` table
/// constraint, or a column's own `UNIQUE`: the `name` the DDL gave it (empty when
/// it left the naming to the database), the `columns` it covers in order, and
/// whether it is `unique`.
pub(all) struct DdlIndex {
  name : String
  columns : Array[String]
  unique : Bool
}

///|
/// A foreign key: the referencing `columns` on this table, the `ref_table` and
/// `ref_columns` they point at, and the referential actions the DDL asked for
/// (`""` when it named none).
pub(all) struct DdlForeignKey {
  columns : Array[String]
  ref_table : String
  ref_columns : Array[String]
  on_delete : String
  on_update : String
}

///|
/// A parsed `CREATE TABLE`: the SQL table `name`, its ordered `columns`, the
/// `indexes` declared for it, and the `foreign_keys` its columns take part in.
pub(all) struct DdlTable {
  name : String
  columns : Array[DdlColumn]
  indexes : Array[DdlIndex]
  foreign_keys : Array[DdlForeignKey]
}

///|
/// Map a SQL column type keyword onto the MoonBit scalar it round-trips as. The set
/// the `.api` model generator already handles (`Int`/`Int64`/`String`/`Double`/
/// `Bool`/`Bytes`), reached from the SQL side: `INTEGER`/`BIGINT` → `Int`/`Int64`,
/// `TEXT` → `String`, `REAL` → `Double`, `BLOB` → `Bytes`, `BOOLEAN` → `Bool`, with
/// the common vendor spellings folded in. An unknown type falls back to `String`
/// (SQLite gives an undeclared column TEXT-ish affinity), so an exotic type still
/// produces a compilable model rather than failing the whole file.
fn map_sql_type(t : String) -> String {
  match t {
    "integer"
    | "int"
    | "int4"
    | "int2"
    | "smallint"
    | "tinyint"
    | "mediumint"
    | "serial" => "Int32"
    "bigint" | "int8" | "bigserial" => "Int64"
    "text"
    | "varchar"
    | "char"
    | "character"
    | "varying"
    | "clob"
    | "string"
    | "nvarchar"
    | "nchar"
    | "uuid"
    | "json"
    | "jsonb" => "String"
    "real"
    | "double"
    | "float"
    | "float4"
    | "float8"
    | "numeric"
    | "decimal"
    | "money" => "Double"
    "blob" | "bytea" | "binary" | "varbinary" => "Bytes"
    "boolean" | "bool" => "Bool"
    _ => "String"
  }
}

///|
/// Whether `c` ends a DDL token (whitespace or one of the structural delimiters).
fn is_ddl_delim(c : UInt16) -> Bool {
  @text.is_ws(c) || c == '(' || c == ')' || c == ','
}

///|
/// Tokenise a SQL DDL source into words and the structural tokens `(` `)` `,`.
/// Line (`--`) and block (`/* */`) comments are dropped; double-quoted, backtick-
/// and bracket-quoted identifiers become a single bare-name token; a single-quoted
/// string literal is kept verbatim (quotes included) so a `DEFAULT 'x'` survives.
fn ddl_tokens(s : String) -> Array[String] {
  let out : Array[String] = []
  let n = s.length()
  let mut i = 0
  while i < n {
    let c = s[i]
    if @text.is_ws(c) {
      i = i + 1
    } else if c == '-' && i + 1 < n && s[i + 1] == '-' {
      while i < n && s[i] != '\n' {
        i = i + 1
      }
    } else if c == '/' && i + 1 < n && s[i + 1] == '*' {
      i = i + 2
      while i + 1 < n && !(s[i] == '*' && s[i + 1] == '/') {
        i = i + 1
      }
      i = i + 2
    } else if c == '(' || c == ')' || c == ',' {
      out.push(s[i:i + 1].to_owned())
      i = i + 1
    } else if c == '"' || c == '`' {
      let start = i + 1
      let mut j = start
      while j < n && s[j] != c {
        j = j + 1
      }
      out.push(s[start:j].to_owned())
      i = j + 1
    } else if c == '[' {
      let start = i + 1
      let mut j = start
      while j < n && s[j] != ']' {
        j = j + 1
      }
      out.push(s[start:j].to_owned())
      i = j + 1
    } else if c == '\'' {
      let start = i
      let mut j = i + 1
      while j < n && s[j] != '\'' {
        j = j + 1
      }
      out.push(s[start:j + 1].to_owned())
      i = j + 1
    } else {
      let start = i
      while i < n && !is_ddl_delim(s[i]) {
        i = i + 1
      }
      out.push(s[start:i].to_owned())
    }
  }
  out
}

///|
/// Split a `CREATE TABLE` body (the tokens between the outer parentheses) into its
/// top-level comma-separated definitions, tracking parenthesis depth so a type size
/// (`NUMERIC(10, 2)`) or a `PRIMARY KEY (a, b)` list is not split on its inner comma.
fn split_defs(body : Array[String]) -> Array[Array[String]] {
  let defs : Array[Array[String]] = []
  let mut cur : Array[String] = []
  let mut depth = 0
  for tok in body {
    if tok == "(" {
      depth = depth + 1
      cur.push(tok)
    } else if tok == ")" {
      depth = depth - 1
      cur.push(tok)
    } else if tok == "," && depth == 0 {
      defs.push(cur)
      cur = []
    } else {
      cur.push(tok)
    }
  }
  if cur.length() > 0 {
    defs.push(cur)
  }
  defs
}

///|
/// Whether `w` is a keyword that ends a foreign key's referential action list.
fn ends_actions(w : String) -> Bool {
  w == "on" ||
  w == "not" ||
  w == "deferrable" ||
  w == "initially" ||
  w == "match"
}

///|
/// The items inside the first `( … )` at or after `from`, and the index just past
/// its closing paren. Nesting is tracked, so an index on an expression
/// (`(lower(name))`) yields the outer words only — a column list is what the
/// caller can annotate.
fn ddl_paren_items(seg : Array[String], from : Int32) -> (Array[String], Int32) {
  let out : Array[String] = []
  let n = seg.length()
  let mut i = from
  while i < n && seg[i] != "(" {
    i = i + 1
  }
  if i >= n {
    return (out, n)
  }
  let mut depth = 0
  while i < n {
    let t = seg[i]
    if t == "(" {
      depth = depth + 1
    } else if t == ")" {
      depth = depth - 1
      if depth == 0 {
        return (out, i + 1)
      }
    } else if depth == 1 && t != "," {
      out.push(t)
    }
    i = i + 1
  }
  (out, n)
}

///|
/// The referential actions from `from` on, as `(on_delete, on_update, next)` —
/// spelt the way the DDL spelt them, since they are emitted into DDL verbatim.
/// `next` is always the end of the definition.
fn ddl_actions(seg : Array[String], from : Int32) -> (String, String, Int32) {
  let n = seg.length()
  let mut i = from
  let mut on_delete = ""
  let mut on_update = ""
  while i < n {
    if seg[i].to_lower() == "on" && i + 1 < n {
      let what = seg[i + 1].to_lower()
      let mut j = i + 2
      let mut action = ""
      while j < n && !ends_actions(seg[j].to_lower()) {
        action = if action == "" { seg[j] } else { action + " " + seg[j] }
        j = j + 1
      }
      if what == "delete" {
        on_delete = action
      } else if what == "update" {
        on_update = action
      }
      i = j
    } else {
      i = i + 1
    }
  }
  (on_delete, on_update, n)
}
