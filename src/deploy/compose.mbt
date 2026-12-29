///|
/// Options for generating a local development `compose.yaml`.
#derive(Eq, Debug)
pub(all) struct ComposeOptions {
  service : String
  port : Int32
  with_postgres : Bool
  with_redis : Bool
  with_otel : Bool
}

///|
/// Default local stack (`service` + PostgreSQL + Redis + OTel Collector).
pub fn ComposeOptions::default(
  service : String,
  port~ : Int32 = 8080,
) -> ComposeOptions {
  { service, port, with_postgres: true, with_redis: true, with_otel: true, }
}

///|
/// Generate a `compose.yaml` with health checks and startup dependencies.
pub fn emit_compose(opts : ComposeOptions) -> String {
  let svc = if opts.service == "" { "app" } else { opts.service }
  let deps : Array[String] = []
  let mut out = "services:\n" +
    "  " +
    svc +
    ":\n" +
    "    build: .\n" +
    "    ports:\n" +
    "      - \"" +
    opts.port.to_string() +
    ":" +
    opts.port.to_string() +
    "\"\n"
  if opts.with_postgres {
    deps.push("      postgres:\n        condition: service_healthy")
  }
  if opts.with_redis {
    deps.push("      redis:\n        condition: service_healthy")
  }
  if opts.with_otel {
    deps.push("      otel:\n        condition: service_started")
  }
  if deps.length() > 0 {
    out = out + "    depends_on:\n" + @text.join(deps, "\n") + "\n"
  }
  if opts.with_postgres {
    out = out +
      "  postgres:\n" +
      "    image: postgres:17-alpine\n" +
      "    environment:\n" +
      "      POSTGRES_PASSWORD: dev\n" +
      "    healthcheck:\n" +
      "      test: [\"CMD-SHELL\", \"pg_isready -U postgres\"]\n" +
      "      interval: 5s\n" +
      "      retries: 10\n"
  }
  if opts.with_redis {
    out = out +
      "  redis:\n" +
      "    image: redis:7-alpine\n" +
      "    healthcheck:\n" +
      "      test: [\"CMD\", \"redis-cli\", \"ping\"]\n" +
      "      interval: 5s\n" +
      "      retries: 10\n"
  }
  if opts.with_otel {
    out = out +
      "  otel:\n" +
      "    image: otel/opentelemetry-collector-contrib:latest\n" +
      "    ports:\n" +
      "      - \"4317:4317\"\n"
  }
  out
}
