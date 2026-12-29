///|
/// The single-column primary key of a table, or `None` when the table has no
/// primary key or a composite one (the by-id CRUD helpers key on a single column).
fn single_pk(t : DdlTable) -> DdlColumn? {
  let pks : Array[DdlColumn] = []
  for c in t.columns {
    if c.primary_key {
      pks.push(c)
    }
  }
  if pks.length() == 1 {
    Some(pks[0])
  } else {
    None
  }
}

///|
/// Emit the `struct` for a parsed table.
fn emit_ddl_struct(t : DdlTable, struct_name : String) -> String {
  let mut out = "///|\n/// `" +
    struct_name +
    "` model (generated from the `" +
    t.name +
    "` table).\npub(all) struct " +
    struct_name +
    " {\n"
  for c in t.columns {
    out = out + "  " + c.name + " : " + c.type_ + "\n"
  }
  out + "}\n\n"
}

///|
/// The foreign key a column takes part in, when the DDL declared one for it.
pub fn ddl_fk_of(t : DdlTable, column : String) -> DdlForeignKey? {
  for fk in t.foreign_keys {
    for c in fk.columns {
      if c == column {
        return Some(fk)
      }
    }
  }
  None
}

///|
/// Emit the `@moonorm.Model[T]` value and the `@moonorm.Table` descriptor for a
/// parsed table. `vp` is the MoonBit value-name prefix; `sql` is the literal SQL
/// table name bound into the model.
fn emit_ddl_model(
  t : DdlTable,
  struct_name : String,
  vp : String,
  sql : String,
) -> String {
  let col_lines : Array[String] = []
  for c in t.columns {
    let cls = match storage_class(c.type_) {
      Some(x) => x
      None => "TextType"
    }
    let flags = StringBuilder()
    if c.primary_key {
      flags.write_string(", primary_key=true")
    } else if !c.nullable {
      flags.write_string(", nullable=false")
    }
    if c.unique {
      flags.write_string(", unique=true")
    }
    match ddl_fk_of(t, c.name) {
      Some(fk) => {
        let target = match fk.ref_columns {
          [] => ""
          [one, ..] => one
        }
        flags.write_string(
          ", references=(" +
          @text.quote(fk.ref_table) +
          ", " +
          @text.quote(target) +
          ")",
        )
        if fk.on_delete != "" {
          flags.write_string(", on_delete=" + @text.quote(fk.on_delete))
        }
        if fk.on_update != "" {
          flags.write_string(", on_update=" + @text.quote(fk.on_update))
        }
      }
      None => ()
    }
    col_lines.push(
      "    @moonorm.column(" +
      @text.quote(c.name) +
      ", " +
      cls +
      flags.to_string() +
      "),",
    )
  }
  let from_fields : Array[String] = []
  for i = 0; i < t.columns.length(); i = i + 1 {
    let c = t.columns[i]
    from_fields.push("    " + c.name + ": " + row_read(c.type_, i) + ",")
  }
  let to_pairs : Array[String] = []
  for c in t.columns {
    to_pairs.push(
      "    (" +
      @text.quote(c.name) +
      ", " +
      value_ctor(c.type_, "r." + c.name) +
      "),",
    )
  }
  let mut index_arg = ""
  if t.indexes.length() > 0 {
    let lines : Array[String] = []
    for ix in t.indexes {
      let parts : Array[String] = [
        "[" + ix.columns.map(@text.quote).join(", ") + "]",
      ]
      if ix.name != "" {
        parts.push("name=" + @text.quote(ix.name))
      }
      if ix.unique {
        parts.push("unique=true")
      }
      lines.push("    @moonorm.index(" + parts.join(", ") + "),")
    }
    index_arg = "\n  indexes=[\n" + @text.join_lines(lines) + "\n  ],"
  }
  "///|\n/// Declarative model for `" +
  sql +
  "`: declared columns, a `@moondb.Row` decoder, and the column projection an\n/// INSERT binds.\npub let " +
  vp +
  "_model : @moonorm.Model[" +
  struct_name +
  "] = @moonorm.Model::new(\n  " +
  @text.quote(sql) +
  ",\n  [\n" +
  @text.join_lines(col_lines) +
  "\n  ],\n  row => {\n" +
  @text.join_lines(from_fields) +
  "\n  },\n  r => [\n" +
  @text.join_lines(to_pairs) +
  "\n  ]," +
  index_arg +
  "\n)\n\n" +
  "///|\n/// Table metadata for `" +
  sql +
  "` (name + column list).\npub let " +
  vp +
  "_table : @moonorm.Table = " +
  vp +
  "_model.table_descriptor()\n\n"
}

///|
/// Emit the `<vp>_up` / `<vp>_down` migration pair: create the table idempotently
/// through the model, drop it by name.
fn emit_ddl_migration(vp : String, sql : String, model_expr : String) -> String {
  "///|\n/// Migration up: create the `" +
  sql +
  "` table (idempotent).\npub fn " +
  vp +
  "_up(sess : @moonorm.Session) -> @moondb.ExecResult raise @moondb.DbError {\n  sess.create_table(" +
  model_expr +
  ", if_not_exists=true)\n}\n\n" +
  "///|\n/// Migration down: drop the `" +
  sql +
  "` table.\npub fn " +
  vp +
  "_down(sess : @moonorm.Session) -> @moondb.ExecResult raise @moondb.DbError {\n  sess.execute(" +
  @text.quote("DROP TABLE IF EXISTS " + sql) +
  ", [])\n}\n\n"
}

///|
/// Emit the typed CRUD helpers for a table. `insert` and `all` are always emitted;
/// `find_by_id`, `update` and `delete_by_id` need a single-column primary key (and
/// `update` also needs at least one non-key column to SET). Every statement is
/// parameterised — the id and every bound column travel as `?` placeholders.
fn emit_ddl_crud(
  t : DdlTable,
  struct_name : String,
  vp : String,
  sql : String,
  model_expr : String,
  nullable_aware~ : Bool = false,
) -> String {
  let bind = (c : DdlColumn, expr : String) => {
    if nullable_aware && c.nullable && !c.primary_key {
      // The annotated form declares a nullable column optional, so `None` has to
      // travel as SQL `NULL` rather than as a value of the column's type.
      "match " +
      expr +
      " {\n      Some(v) => " +
      value_ctor(c.type_, "v") +
      ",\n      None => @moondb.Null,\n    }"
    } else {
      value_ctor(c.type_, expr)
    }
  }
  let mut out = "///|\n/// Insert a `" +
    struct_name +
    "` record.\npub fn " +
    vp +
    "_insert(sess : @moonorm.Session, record : " +
    struct_name +
    ") -> @moondb.ExecResult raise @moondb.DbError {\n  sess.insert_record(" +
    model_expr +
    ", record)\n}\n\n"
  out = out +
    "///|\n/// Every `" +
    sql +
    "` row.\npub fn " +
    vp +
    "_all(sess : @moonorm.Session) -> Array[" +
    struct_name +
    "] raise @moondb.DbError {\n  sess.all(" +
    model_expr +
    ")\n}\n\n"
  match single_pk(t) {
    None => out
    Some(pk) => {
      let id_ctor = value_ctor(pk.type_, "id")
      out = out +
        "///|\n/// Fetch the `" +
        sql +
        "` row whose `" +
        pk.name +
        "` is `id`, or `None`.\npub fn " +
        vp +
        "_find_by_id(sess : @moonorm.Session, id : " +
        pk.type_ +
        ") -> " +
        struct_name +
        "? raise @moondb.DbError {\n  let rows = sess.fetch_as(" +
        model_expr +
        ", " +
        model_expr +
        ".select().where_(" +
        @text.quote(pk.name) +
        ", \"=\", " +
        id_ctor +
        ").limit(1))\n  if rows.length() == 0 {\n    None\n  } else {\n    Some(rows[0])\n  }\n}\n\n"
      out = out +
        "///|\n/// Delete the `" +
        sql +
        "` row whose `" +
        pk.name +
        "` is `id`.\npub fn " +
        vp +
        "_delete_by_id(sess : @moonorm.Session, id : " +
        pk.type_ +
        ") -> @moondb.ExecResult raise @moondb.DbError {\n  sess.remove(@moonorm.delete(" +
        @text.quote(sql) +
        ").where_(" +
        @text.quote(pk.name) +
        ", \"=\", " +
        id_ctor +
        "))\n}\n\n"
      let sets : Array[String] = []
      for c in t.columns {
        if !c.primary_key {
          sets.push(
            ".set(" +
            @text.quote(c.name) +
            ", " +
            bind(c, "record." + c.name) +
            ")",
          )
        }
      }
      if sets.length() > 0 {
        let mut chain = "@moonorm.update(" + @text.quote(sql) + ")"
        for s in sets {
          chain = chain + s
        }
        chain = chain +
          ".where_(" +
          @text.quote(pk.name) +
          ", \"=\", " +
          bind(pk, "record." + pk.name) +
          ")"
        out = out +
          "///|\n/// Update the `" +
          sql +
          "` row matching `record`'s primary key.\npub fn " +
          vp +
          "_update(sess : @moonorm.Session, record : " +
          struct_name +
          ") -> @moondb.ExecResult raise @moondb.DbError {\n  sess.modify(" +
          chain +
          ")\n}\n\n"
      }
      out
    }
  }
}

///|
/// Generate a moonorm data-access layer from parsed DDL: for every table, the record
/// `struct`, its `@moonorm.Model` (columns + `from_row` + `to_columns`), a
/// `@moonorm.Table` descriptor, an up/down migration pair, and typed CRUD
/// (`insert`/`all`, plus `find_by_id`/`update`/`delete_by_id` when the table has a
/// single-column primary key). The output compiles against `moonbitstack/moonorm` +
/// `moonbitstack/moondb`; a consuming package imports both. This is the `.sql`-schema
/// counterpart of goctl's `model mysql ddl`.
pub fn generate_crud(tables : Array[DdlTable]) -> String {
  let mut out = "// Code generated by moonctl. DO NOT EDIT.\n\n"
  for t in tables {
    let struct_name = @text.to_pascal(t.name)
    let vp = @text.to_snake(t.name)
    let sql = t.name
    out = out + emit_ddl_struct(t, struct_name)
    out = out + emit_ddl_model(t, struct_name, vp, sql)
    let model_expr = vp + "_model"
    out = out + emit_ddl_migration(vp, sql, model_expr)
    out = out + emit_ddl_crud(t, struct_name, vp, sql, model_expr)
  }
  out
}

///|
/// The typed CRUD helpers for one table, against the model `model_expr` names.
/// `nullable_aware` binds an optional field of a nullable column as SQL `NULL`,
/// which is what the annotated form's optional types need.
pub fn crud_for(
  t : DdlTable,
  model_expr : String,
  nullable_aware~ : Bool = false,
) -> String {
  emit_ddl_crud(
    t,
    @text.to_pascal(t.name),
    @text.to_snake(t.name),
    t.name,
    model_expr,
    nullable_aware~,
  )
}

///|
/// The `<table>_up` / `<table>_down` migration pair for one table, against the
/// model `model_expr` names.
pub fn migration_for(t : DdlTable, model_expr : String) -> String {
  emit_ddl_migration(@text.to_snake(t.name), t.name, model_expr)
}

///|
/// Parse a SQL DDL script and generate its moonorm data-access layer in one step.
pub fn generate_crud_from_ddl(source : String) -> String {
  generate_crud(parse_ddl(source))
}
