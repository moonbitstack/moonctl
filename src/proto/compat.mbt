///|
/// A wire-compatibility breaking change reported by `check_breaking` (`buf`-style).
#derive(Eq, Debug)
pub(all) struct BreakingChange {
  rule : String
  message : String
}

///|
/// Compare two parsed `.proto` specifications and report wire-breaking changes:
/// removed messages/services/RPCs, changed field numbers or types, removed
/// fields, or streaming-mode changes.
pub fn check_breaking(old : Proto, new_ : Proto) -> Array[BreakingChange] {
  let out : Array[BreakingChange] = []
  let new_msgs : Map[String, ProtoMessage] = Map([])
  for m in new_.messages {
    new_msgs[m.name] = m
  }
  for om in old.messages {
    match new_msgs.get(om.name) {
      None =>
        out.push({
          rule: "MESSAGE_NO_DELETE",
          message: "message `" + om.name + "` was deleted",
        })
      Some(nm) => {
        let new_fields : Map[String, ProtoField] = Map([])
        for f in nm.fields {
          new_fields[f.name] = f
        }
        for of_ in om.fields {
          match new_fields.get(of_.name) {
            None =>
              out.push({
                rule: "FIELD_NO_DELETE",
                message: "field `" + om.name + "." + of_.name + "` was deleted",
              })
            Some(nf) => {
              if nf.number != of_.number {
                out.push({
                  rule: "FIELD_SAME_NUMBER",
                  message: "field `" +
                  om.name +
                  "." +
                  of_.name +
                  "` changed tag from " +
                  of_.number.to_string() +
                  " to " +
                  nf.number.to_string(),
                })
              }
              if nf.proto != of_.proto {
                out.push({
                  rule: "FIELD_SAME_TYPE",
                  message: "field `" +
                  om.name +
                  "." +
                  of_.name +
                  "` changed type from " +
                  of_.proto +
                  " to " +
                  nf.proto,
                })
              }
              if nf.label != of_.label {
                out.push({
                  rule: "FIELD_SAME_CARDINALITY",
                  message: "field `" +
                  om.name +
                  "." +
                  of_.name +
                  "` changed label",
                })
              }
            }
          }
        }
      }
    }
  }
  let new_svcs : Map[String, ProtoService] = Map([])
  for s in new_.services {
    new_svcs[s.name] = s
  }
  for os in old.services {
    match new_svcs.get(os.name) {
      None =>
        out.push({
          rule: "SERVICE_NO_DELETE",
          message: "service `" + os.name + "` was deleted",
        })
      Some(ns) => {
        let new_rpcs : Map[String, Rpc] = Map([])
        for r in ns.rpcs {
          new_rpcs[r.name] = r
        }
        for orpc in os.rpcs {
          match new_rpcs.get(orpc.name) {
            None =>
              out.push({
                rule: "RPC_NO_DELETE",
                message: "rpc `" + os.name + "." + orpc.name + "` was deleted",
              })
            Some(nrpc) => {
              if nrpc.client_streaming != orpc.client_streaming ||
                nrpc.server_streaming != orpc.server_streaming {
                out.push({
                  rule: "RPC_SAME_STREAMING",
                  message: "rpc `" +
                  os.name +
                  "." +
                  orpc.name +
                  "` changed streaming mode",
                })
              }
              if nrpc.request != orpc.request || nrpc.response != orpc.response {
                out.push({
                  rule: "RPC_SAME_TYPES",
                  message: "rpc `" +
                  os.name +
                  "." +
                  orpc.name +
                  "` changed request/response type",
                })
              }
            }
          }
        }
      }
    }
  }
  out
}

///|
/// An inline `option (google.api.http)` annotation extracted from a `.proto` file.
#derive(Eq, Debug)
pub(all) struct HttpBinding {
  verb : String
  path : String
  body : String
}

///|
/// Extract inline `option (google.api.http)` bindings (`get: "/..."`,
/// `post: "/..."`, `body: "*"`) from raw `.proto` source.
pub fn parse_http_options(source : String) -> Array[HttpBinding] {
  let out : Array[HttpBinding] = []
  let lines = @text.split_char(source, '\n')
  let mut in_opt = false
  let mut verb = ""
  let mut path = ""
  let mut body = ""
  for raw_line in lines {
    let line = @text.trim(raw_line)
    if @text.starts_with(line, "option (google.api.http)") {
      in_opt = true
      verb = ""
      path = ""
      body = ""
      continue
    }
    if in_opt {
      if @text.starts_with(line, "}") {
        if verb != "" && path != "" {
          out.push({ verb, path, body, })
        }
        in_opt = false
        continue
      }
      for v in ["get", "post", "put", "delete", "patch"] {
        if @text.starts_with(line, v + ":") {
          let rest = @text.trim(line[v.length() + 1:].to_owned())
          let trimmed = if @text.ends_with(rest, ";") {
            @text.trim(rest[0:rest.length() - 1].to_owned())
          } else {
            rest
          }
          verb = v
          path = unquote_http(trimmed)
        }
      }
      if @text.starts_with(line, "body:") {
        let rest = @text.trim(line[5:].to_owned())
        let trimmed = if @text.ends_with(rest, ";") {
          @text.trim(rest[0:rest.length() - 1].to_owned())
        } else {
          rest
        }
        body = unquote_http(trimmed)
      }
    }
  }
  out
}

///|
fn unquote_http(s : String) -> String {
  if s.length() >= 2 && @text.starts_with(s, "\"") && @text.ends_with(s, "\"") {
    s[1:s.length() - 1].to_owned()
  } else {
    s
  }
}
