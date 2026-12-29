///|
/// One declarative schema change between current and target DDL tables.
pub(all) enum SchemaChange {
  CreateTable(@model.DdlTable)
  DropTable(String)
  AddColumn(table~ : String, column~ : @model.DdlColumn)
  DropColumn(table~ : String, column~ : String)
  AddIndex(table~ : String, index~ : @model.DdlIndex)
}

///|
fn find_table_by_name(
  tables : Array[@model.DdlTable],
  name : String,
) -> @model.DdlTable? {
  let target = name.to_lower()
  for t in tables {
    if t.name.to_lower() == target {
      return Some(t)
    }
  }
  None
}

///|
fn has_col(table : @model.DdlTable, name : String) -> Bool {
  let target = name.to_lower()
  for c in table.columns {
    if c.name.to_lower() == target {
      return true
    }
  }
  false
}

///|
fn has_idx(table : @model.DdlTable, name : String) -> Bool {
  let target = name.to_lower()
  for i in table.indexes {
    if i.name.to_lower() == target {
      return true
    }
  }
  false
}

///|
/// Compute the ordered list of schema changes needed to move `current` to `target`.
pub fn diff_tables(
  current : Array[@model.DdlTable],
  target : Array[@model.DdlTable],
) -> Array[SchemaChange] {
  let changes : Array[SchemaChange] = []
  for t in target {
    match find_table_by_name(current, t.name) {
      None => changes.push(CreateTable(t))
      Some(old) => {
        for c in t.columns {
          if !has_col(old, c.name) {
            changes.push(AddColumn(table=t.name, column=c))
          }
        }
        for c in old.columns {
          if !has_col(t, c.name) {
            changes.push(DropColumn(table=t.name, column=c.name))
          }
        }
        for idx in t.indexes {
          if !has_idx(old, idx.name) {
            changes.push(AddIndex(table=t.name, index=idx))
          }
        }
      }
    }
  }
  for old in current {
    if find_table_by_name(target, old.name) is None {
      changes.push(DropTable(old.name))
    }
  }
  changes
}
