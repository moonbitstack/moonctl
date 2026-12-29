///|
/// Read a `.proto` file and write the moonrpc service tree for it, or with `flat`
/// only the messages, codecs and handler tables to `<stem>_grpc.mbt`.
async fn gen_rpc(input : String, opts : Opts) -> Unit {
  try {
    let proto = @moonctl.parse_proto(@fs.read_file(input).text())
    if opts.flat {
      let out = replace_ext(input, ".proto", "_grpc.mbt")
      @fs.write_file(
        out,
        @moonctl.generate_grpc(proto),
        create_mode=CreateOrTruncate,
      )
      println("mctl: generated " + out + " from " + input)
      return
    }
    write_tree(
      input,
      @moonctl.generate_rpc_tree(
        proto,
        style=@moonctl.Style::parse(opts.style),
        dir=opts.dir,
      ),
    )
  } catch {
    e => println("mctl: error generating from " + input + ": " + e.to_string())
  }
}

///|
/// Read a `.api` spec, parse its `type` blocks, and write moonorm models +
/// `@moonorm.Table` descriptors to `<stem>_model.mbt`.
async fn gen_model(input : String, opts : Opts) -> Unit {
  try {
    let spec = read_spec(input)
    if opts.flat {
      let out = replace_ext(input, ".api", "_model.mbt")
      @fs.write_file(
        out,
        @moonctl.generate_model(spec),
        create_mode=CreateOrTruncate,
      )
      println("mctl: generated " + out + " from " + input)
      return
    }
    write_tree(
      input,
      @moonctl.generate_orm_tree(
        spec,
        style=@moonctl.Style::parse(opts.style),
        dir=opts.dir,
      ),
    )
  } catch {
    e => println("mctl: error generating from " + input + ": " + e.to_string())
  }
}

///|
/// Read a `.api` spec and write a moongql service tree: the `type` blocks as
/// `#gql.type` structs, the routes as root fields, and the rule that turns them
/// into `register(schema, resolvers)`. With `--flat`, the code-first schema
/// builder to `<stem>_schema.mbt`.
async fn gen_gql(input : String, opts : Opts) -> Unit {
  try {
    let spec = read_spec(input)
    if opts.flat {
      let out = replace_ext(input, ".api", "_schema.mbt")
      @fs.write_file(
        out,
        @moonctl.generate_gql(spec),
        create_mode=CreateOrTruncate,
      )
      println("mctl: generated " + out + " from " + input)
      return
    }
    for field in @moonctl.gql_dropped_fields(spec) {
      println(
        "mctl: " +
        field +
        " has no GraphQL type; the field is left out of the schema",
      )
    }
    write_tree(
      input,
      @moonctl.generate_gql_tree(
        spec,
        style=@moonctl.Style::parse(opts.style),
        dir=opts.dir,
      ),
    )
  } catch {
    e => println("mctl: error generating from " + input + ": " + e.to_string())
  }
}

///|
/// Read a `.api` spec and write an MCP server tree whose tools are its routes: one
/// `#mcp.tool` function per route, the request type's fields as the tool's
/// arguments, and the registration moonmcp rebuilds from them.
async fn gen_mcp(input : String, opts : Opts) -> Unit {
  try {
    let spec = read_spec(input)
    for route in @moonctl.mcp_skipped(spec) {
      println(
        "mctl: " +
        route +
        " declares no request type; an MCP tool needs at least one argument, so it is not offered",
      )
    }
    write_tree(
      input,
      @moonctl.generate_mcp_from_spec(
        spec,
        style=@moonctl.Style::parse(opts.style),
        dir=opts.dir,
      ),
    )
  } catch {
    e => println("mctl: error generating from " + input + ": " + e.to_string())
  }
}

///|
/// Read a `.api` spec, and write a moonkoog agent scaffold (one `Tool` per service
/// operation plus a `build_agent` assembly) to `<stem>_agent.mbt`.
async fn gen_agent(input : String) -> Unit {
  let out = replace_ext(input, ".api", "_agent.mbt")
  try {
    let code = @moonctl.generate_agent(read_spec(input))
    @fs.write_file(out, code, create_mode=CreateOrTruncate)
    println("mctl: generated " + out + " from " + input)
  } catch {
    e => println("mctl: error generating from " + input + ": " + e.to_string())
  }
}

///|
/// Read a SQL DDL file, parse its `CREATE TABLE` statements, and write a moonorm
/// data-access layer (models + typed CRUD) to `<stem>_model.mbt`.
async fn gen_crud(input : String, opts : Opts) -> Unit {
  try {
    let source = @fs.read_file(input).text()
    if opts.flat {
      let out = replace_ext(input, ".sql", "_model.mbt")
      @fs.write_file(
        out,
        @moonctl.generate_crud_from_ddl(source),
        create_mode=CreateOrTruncate,
      )
      println("mctl: generated " + out + " from " + input)
      return
    }
    // The module is named after the schema file: a `.sql` file carries no name of
    // its own the way a `.api` spec carries its service.
    let tables = @moonctl.parse_ddl(source)
    write_tree(
      input,
      @moonctl.generate_orm_tree_from_ddl(
        tables,
        @text.to_snake(file_stem(input)),
        style=@moonctl.Style::parse(opts.style),
        dir=opts.dir,
      ),
    )
  } catch {
    e => println("mctl: error generating from " + input + ": " + e.to_string())
  }
}

///|
/// `path` without its directory or its extension: `a/b/c.sql` is `c`.
fn file_stem(path : String) -> String {
  let mut start = 0
  let mut i = 0
  while i < path.length() {
    let c = path[i]
    if c == '/' || c == '\\' {
      start = i + 1
    }
    i = i + 1
  }
  let name = path[start:].to_owned()
  let dot = @text.index_of_str(name, ".")
  if dot > 0 {
    name[0:dot].to_owned()
  } else {
    name
  }
}
