///|
/// Parse one column definition (`name TYPE [flags…]`): map the type, and read the
/// `PRIMARY KEY`, `NOT NULL`, `DEFAULT`, `UNIQUE` and `REFERENCES` flags. A trailing
/// type size (`VARCHAR (255)`) is skipped. `PRIMARY KEY` implies `NOT NULL`. The
/// second half of the pair is the foreign key a `REFERENCES` clause declared.
fn parse_column_def(seg : Array[String]) -> (DdlColumn, DdlForeignKey?) {
  let name = seg[0]
  let sql_type = if seg.length() >= 2 { seg[1].to_lower() } else { "text" }
  let mb = map_sql_type(sql_type)
  let mut pk = false
  let mut nullable = true
  let mut unique = false
  let mut default_ : String? = None
  let mut ref_table = ""
  let mut ref_cols : Array[String] = []
  let mut on_delete = ""
  let mut on_update = ""
  let mut k = 2
  if k < seg.length() && seg[k] == "(" {
    let (_, after) = ddl_paren_items(seg, k)
    k = after
  }
  while k < seg.length() {
    let w = seg[k].to_lower()
    if w == "primary" && k + 1 < seg.length() && seg[k + 1].to_lower() == "key" {
      pk = true
      nullable = false
      k = k + 2
    } else if w == "not" &&
      k + 1 < seg.length() &&
      seg[k + 1].to_lower() == "null" {
      nullable = false
      k = k + 2
    } else if w == "default" && k + 1 < seg.length() {
      default_ = Some(seg[k + 1])
      k = k + 2
    } else if w == "unique" {
      unique = true
      k = k + 1
    } else if w == "references" && k + 1 < seg.length() {
      ref_table = seg[k + 1]
      k = k + 2
      if k < seg.length() && seg[k] == "(" {
        let (cols, after) = ddl_paren_items(seg, k)
        ref_cols = cols
        k = after
      }
      let (del, upd, next) = ddl_actions(seg, k)
      on_delete = del
      on_update = upd
      k = next
    } else {
      k = k + 1
    }
  }
  let fk = if ref_table == "" {
    None
  } else {
    Some({
      columns: [name],
      ref_table,
      ref_columns: ref_cols,
      on_delete,
      on_update,
    })
  }
  ({ name, type_: mb, primary_key: pk, nullable, default_, unique, }, fk)
}

///|
/// A `constraint <name> …` definition without its leading `constraint <name>`.
fn strip_constraint(seg : Array[String]) -> Array[String] {
  if seg.length() >= 2 && seg[0].to_lower() == "constraint" {
    seg[2:].to_owned()
  } else {
    seg
  }
}

///|
/// A `FOREIGN KEY ( … ) REFERENCES …` definition (with or without a leading
/// `constraint <name>`), or `None` when the definition is not one.
fn parse_fk_def(seg : Array[String]) -> DdlForeignKey? {
  let n = seg.length()
  let mut i = 0
  if i < n && seg[i].to_lower() == "constraint" {
    i = i + 2
  }
  if i >= n || seg[i].to_lower() != "foreign" {
    return None
  }
  i = i + 1
  if i < n && seg[i].to_lower() == "key" {
    i = i + 1
  }
  let (cols, after) = ddl_paren_items(seg, i)
  i = after
  if cols.length() == 0 || i >= n || seg[i].to_lower() != "references" {
    return None
  }
  i = i + 1
  if i >= n {
    return None
  }
  let ref_table = seg[i]
  i = i + 1
  let mut ref_cols : Array[String] = []
  if i < n && seg[i] == "(" {
    let (cols2, after2) = ddl_paren_items(seg, i)
    ref_cols = cols2
    i = after2
  }
  let (on_delete, on_update, _) = ddl_actions(seg, i)
  Some({
    columns: cols,
    ref_table,
    ref_columns: ref_cols,
    on_delete,
    on_update,
  })
}

///|
/// A `UNIQUE`/`KEY`/`INDEX` definition (with or without a leading
/// `constraint <name>`), or `None` when the definition is not one.
fn parse_index_def(seg : Array[String]) -> DdlIndex? {
  let n = seg.length()
  let mut i = 0
  let mut unique = false
  if i < n && seg[i].to_lower() == "unique" {
    unique = true
    i = i + 1
  }
  if i >= n {
    return None
  }
  let word = seg[i].to_lower()
  if word == "key" || word == "index" {
    i = i + 1
  } else if !unique {
    return None
  }
  let mut name = ""
  if i < n && seg[i] != "(" {
    name = seg[i]
    i = i + 1
  }
  let (cols, _) = ddl_paren_items(seg, i)
  if cols.length() == 0 {
    return None
  }
  Some({ name, columns: cols, unique, })
}

///|
/// Parse a `CREATE TABLE`'s body definitions into columns, indexes and foreign
/// keys. A `PRIMARY KEY (col, …)` table constraint flips the referenced columns'
/// `primary_key`; a `UNIQUE`/`KEY`/`INDEX` constraint becomes a `DdlIndex`, a
/// `FOREIGN KEY … REFERENCES …` a `DdlForeignKey`, and a `CHECK` is read past — it
/// constrains values rather than naming a column.
fn parse_table_body(name : String, body : Array[String]) -> DdlTable {
  let columns : Array[DdlColumn] = []
  let indexes : Array[DdlIndex] = []
  let fks : Array[DdlForeignKey] = []
  let pk_names : Array[String] = []
  for seg in split_defs(body) {
    if seg.length() == 0 {
      continue
    }
    let head = seg[0].to_lower()
    if head == "primary" && seg.length() >= 2 && seg[1].to_lower() == "key" {
      let (cols, _) = ddl_paren_items(seg, 2)
      for c in cols {
        pk_names.push(c)
      }
    } else if head == "foreign" ||
      head == "constraint" ||
      head == "unique" ||
      head == "check" ||
      head == "key" ||
      head == "index" {
      let bare = strip_constraint(seg)
      match parse_fk_def(bare) {
        Some(fk) => fks.push(fk)
        None =>
          match parse_index_def(bare) {
            Some(ix) => indexes.push(ix)
            None => ()
          }
      }
    } else {
      let (col, fk) = parse_column_def(seg)
      columns.push(col)
      match fk {
        Some(f) => fks.push(f)
        None => ()
      }
    }
  }
  for pkname in pk_names {
    for c in columns {
      if c.name == pkname {
        c.primary_key = true
      }
    }
  }
  { name, columns, indexes, foreign_keys: fks, }
}

///|
/// Parse a SQL DDL script into its `CREATE TABLE` definitions. Recognises `CREATE
/// TABLE [IF NOT EXISTS] name ( … )` (quoted or bare name) and `CREATE [UNIQUE]
/// INDEX [IF NOT EXISTS] name ON table ( … )`, skipping any other statement. Column
/// types, primary keys (column- or table-level), `NOT NULL`, `UNIQUE`, `DEFAULT`
/// and `REFERENCES` clauses are captured, plus the table's own index and foreign-key
/// constraints — everything needed to emit a moonorm model and its relations.
pub fn parse_ddl(source : String) -> Array[DdlTable] {
  let toks = ddl_tokens(source)
  let tables : Array[DdlTable] = []
  let loose : Array[(String, DdlIndex)] = []
  let n = toks.length()
  let mut i = 0
  while i < n {
    if toks[i].to_lower() != "create" {
      i = i + 1
      continue
    }
    let mut j = i + 1
    let mut unique = false
    if j < n && toks[j].to_lower() == "unique" {
      unique = true
      j = j + 1
    }
    if j >= n {
      break
    }
    let what = toks[j].to_lower()
    if what == "table" {
      j = j + 1
      while j < n &&
            (
              toks[j].to_lower() == "if" ||
              toks[j].to_lower() == "not" ||
              toks[j].to_lower() == "exists"
            ) {
        j = j + 1
      }
      if j >= n {
        break
      }
      let tname = toks[j]
      j = j + 1
      if j < n && toks[j] == "(" {
        j = j + 1
        let body : Array[String] = []
        let mut depth = 1
        while j < n && depth > 0 {
          let t = toks[j]
          if t == "(" {
            depth = depth + 1
            body.push(t)
          } else if t == ")" {
            depth = depth - 1
            if depth > 0 {
              body.push(t)
            }
          } else {
            body.push(t)
          }
          j = j + 1
        }
        tables.push(parse_table_body(tname, body))
        i = j
      } else {
        i = j
      }
    } else if what == "index" {
      j = j + 1
      while j < n &&
            (
              toks[j].to_lower() == "if" ||
              toks[j].to_lower() == "not" ||
              toks[j].to_lower() == "exists"
            ) {
        j = j + 1
      }
      if j >= n {
        break
      }
      let iname = toks[j]
      j = j + 1
      if j < n && toks[j].to_lower() == "on" {
        j = j + 1
        if j >= n {
          break
        }
        let tname = toks[j]
        j = j + 1
        let (cols, after) = ddl_paren_items(toks, j)
        if cols.length() > 0 {
          loose.push((tname, { name: iname, columns: cols, unique, }))
        }
        i = after
      } else {
        i = j
      }
    } else {
      i = j
    }
  }
  for entry in loose {
    let target = entry.0.to_lower()
    for t in tables {
      if t.name.to_lower() == target {
        t.indexes.push(entry.1)
      }
    }
  }
  tables
}
