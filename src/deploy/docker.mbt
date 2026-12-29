///|
/// Generate a multi-stage, non-root `Dockerfile` for a MoonBit service binary.
pub fn emit_dockerfile(
  service : String,
  port~ : Int32 = 8080,
  base_image~ : String = "debian:bookworm-slim",
) -> String {
  let svc = if service == "" { "app" } else { service }
  "FROM ghcr.io/moonbitlang/moon:latest AS build\n" +
  "WORKDIR /src\n" +
  "COPY moon.mod ./\n" +
  "COPY src ./src\n" +
  "RUN moon build --target native --release\n\n" +
  "FROM " +
  base_image +
  " AS runtime\n" +
  "RUN useradd --system --uid 10001 --create-home app\n" +
  "WORKDIR /app\n" +
  "COPY --from=build /src/_build/native/release/build/cmd/" +
  svc +
  "/" +
  svc +
  ".exe /app/" +
  svc +
  "\n" +
  "USER app\n" +
  "EXPOSE " +
  port.to_string() +
  "\n" +
  "HEALTHCHECK --interval=15s --timeout=3s CMD [\"/app/" +
  svc +
  "\", \"health\"]\n" +
  "ENTRYPOINT [\"/app/" +
  svc +
  "\"]\n"
}
