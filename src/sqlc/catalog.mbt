///|
/// Schema catalog built from `@model.DdlTable` definitions for static query checks.
pub(all) struct Catalog {
  tables : Map[String, @model.DdlTable]
}

///|
/// Build a `Catalog` from parsed DDL tables (case-insensitive table names).
pub fn Catalog::from_tables(tables : Array[@model.DdlTable]) -> Catalog {
  let map : Map[String, @model.DdlTable] = Map([])
  for t in tables {
    map[t.name.to_lower()] = t
  }
  { tables: map, }
}

///|
/// Build a `Catalog` directly from SQL DDL source.
pub fn Catalog::from_ddl(ddl_source : String) -> Catalog {
  Catalog::from_tables(@model.parse_ddl(ddl_source))
}

///|
/// Look up a table by name (case-insensitive).
pub fn Catalog::table(self : Catalog, name : String) -> @model.DdlTable? {
  self.tables.get(name.to_lower())
}

///|
/// Look up a column on a table (case-insensitive).
pub fn Catalog::column(
  self : Catalog,
  table : String,
  col : String,
) -> @model.DdlColumn? {
  match self.table(table) {
    Some(t) => {
      let target = col.to_lower()
      for c in t.columns {
        if c.name.to_lower() == target {
          return Some(c)
        }
      }
      None
    }
    None => None
  }
}
