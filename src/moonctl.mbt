// The surface moonctl had before it was split into packages, re-exported from
// where each name now lives, so `@moonctl.parse` and the rest keep working.

///|
pub using @template {
  type FuncFn,
  type MissingKey,
  type Template,
  type TemplateLibrary,
  type TemplateOptions,
  type Trim,
  type Value,
  default_options,
  parse_option,
  render,
  render_source_with_engine,
  render_with_engine,
}

///|
pub using @style {type Naming, type NamingPolicy, type Style}

///|
pub using @style {default_naming, naming_problems}

///|
pub using @api {
  type Bind,
  type Field,
  type Group,
  type Range,
  type Route,
  type Spec,
  type TypeDef,
  type Diagnostic,
  type Severity,
  deps,
  format,
  has_errors,
  parse,
  parse_all,
  parse_lenient,
  resolve_import,
  validate,
  validate_files,
  validate_source,
}

///|
pub using @client {type Lang, client_file, client_file_name, generate_client}

///|
pub using @cli {
  type Command,
  type Config,
  type Library,
  type TemplateEntry,
  default_branch,
  is_bundled,
  library,
  template_dir,
  bug_report,
  cli_spec,
  command_names,
  commands,
  compare_versions,
  complete_shell,
  completion,
  check_pins_semver,
  config_get,
  config_keys,
  config_set,
  config_text,
  default_config,
  env_report,
  export_templates,
  find_template,
  migrate_config,
  mod_pins,
  parse_cli,
  parse_config,
  pin_module,
  pinned_version,
  satisfies_version,
  subcommands,
  template_detail,
  template_starter,
  template_table,
  templates,
  templates_of,
  upgrade_pins,
  upgrade_pins_checked,
  usage_text,
  validate_version,
}

///|
pub using @gen {
  type TemplateFile,
  binders_parse_text,
  bound_types,
  generate,
  generate_with,
  render_template_dir,
  render_template_file,
  spec_to_value,
}

///|
pub using @proto {
  type Proto,
  type ProtoEnum,
  type ProtoEnumValue,
  type Label,
  type ProtoField,
  type ProtoMessage,
  type ProtoOneof,
  type ProtoService,
  type GatewayRoute,
  type Rpc,
  default_routes,
  gateway_file_name,
  generate_gateway,
  generate_grpc,
  has_method,
  is_param,
  param_name,
  parse_proto,
  parse_route_map,
  proto_reserved_conflicts,
  route_clashes,
  route_shape,
}

///|
pub using @doc {
  type DocVersion,
  generate_doc,
  generate_markdown,
  import_openapi,
  markdown_file_name,
  openapi_document,
  parse_openapi,
  spec_to_api,
  swagger_ui_stub,
}

///|
pub using @gql {generate_gql}

///|
pub using @scaffold {
  generate_mcp_from_spec,
  generate_orm_tree,
  generate_orm_tree_from_ddl,
  gql_dropped_fields,
  mcp_skipped,
}

///|
pub using @model {
  type DataSource,
  type DdlColumn,
  type DdlTable,
  type PgTarget,
  type ReflectedColumn,
  generate_crud,
  generate_crud_from_ddl,
  generate_cached,
  generate_crud_from_reflection,
  generate_migrations,
  generate_mongo,
  generate_model,
  generate_seed_sql,
  export_seed_csv,
  infer_ddl_from_csv,
  kart_cache,
  cache_aside_evict,
  cache_aside_find,
  cache_aside_write,
  cache_file_name,
  migrate_file_name,
  mongo_file_name,
  parse_csv_seed,
  parse_ddl,
  parse_dsn,
  tables_from_reflection,
}

///|
pub using @plugin {
  type GenFile,
  type Plugin,
  gen_files_to_json,
  parse_gen_files,
  plugin_argv,
  plugin_plan,
  plugin_from_json,
  plugin_request,
  safe_path,
  spec_from_json,
  spec_to_json,
}

///|
pub using @agent {generate_agent}

///|
pub using @scaffold {
  type Regen,
  type TreeFile,
  filter_tree,
  generate_gql_tree,
  generate_mcp_tree,
  generate_rpc_tree,
  generate_tree,
  pins,
  validate_pins,
  port,
  scaffold_api,
  scaffold_docker,
  scaffold_gql,
  scaffold_mcp,
  scaffold_kube,
  scaffold_model,
  scaffold_rpc,
  tree_plan,
}

///|
pub using @gql {
  type SdlArg,
  type SdlDef,
  type SdlError,
  type SdlField,
  type SdlKind,
  type SdlSchema,
  parse_sdl,
  sdl_to_spec,
}

///|
pub using @gen {
  type GapAction,
  type GapMode,
  append_missing_stubs,
  gap_path,
  is_generated_path,
  missing_stub_names,
  plan_gap,
}

///|
pub using @proto {
  type BreakingChange,
  type HttpBinding,
  check_breaking,
  parse_http_options,
}

///|
pub using @doc {compose_schema_type, extract_security_schemes, resolve_ref_safe}

///|
pub using @cli {type CliKnobs, type KnobPatch, resolve_knobs}

///|
pub using @cli {
  type DoctorFinding,
  type DoctorInput,
  type DoctorReport,
  type DoctorSeverity,
  check_dead_deps,
  check_generated_drift,
  check_pin_skew,
  check_port_conflicts,
  check_required_configs,
  check_tier_edges,
  fix_doctor,
  format_doctor_json,
  format_doctor_text,
  run_doctor,
}

///|
pub using @sqlc {
  type Catalog,
  type CompiledQuery,
  type QueryKind,
  type SqlQuery,
  type SqlcError,
  type TypedColumn,
  compile_sql,
  emit_queries,
  extract_params,
  infer_query,
  parse_queries,
}

///|
pub using @migrate {
  type Hazard,
  type MigrationPlan,
  type SchemaChange,
  check_hazards,
  checksum_sql,
  diff_tables,
  has_blocking_hazards,
  plan_migration,
  verify_checksum,
}

///|
pub using @deploy {
  type ComposeOptions,
  type KubeOptions,
  emit_compose,
  emit_dockerfile,
  emit_kube,
}

///|
pub using @hub {
  type ApiFrontend,
  type IrField,
  type IrOperation,
  type IrType,
  type ServiceIr,
  compile_ir,
  ir_from_spec,
  trait SpecFrontend,
  trait TargetEmitter,
}
