///|
/// Go's notion of truth: false, zero, empty string/list/dict and nil are falsy.
fn truthy(v : Value) -> Bool {
  match v {
    Null => false
    Missing => false
    Bool(b) => b
    Int(n) => n != 0L
    Float(f) => f != 0.0
    Str(s) => s.length() != 0
    List(xs) => xs.length() != 0
    Dict(m) => m.length() != 0
  }
}

///|
fn str_cmp(a : String, b : String) -> Int32 {
  let la = a.length()
  let lb = b.length()
  let mut i = 0
  while i < la && i < lb {
    let ca = a[i].to_int()
    let cb = b[i].to_int()
    if ca != cb {
      return if ca < cb { -1 } else { 1 }
    }
    i += 1
  }
  if la == lb {
    0
  } else if la < lb {
    -1
  } else {
    1
  }
}

///|
fn sorted_keys(m : Map[String, Value]) -> Array[String] {
  let keys : Array[String] = []
  for k, _ in m {
    keys.push(k)
  }
  for i = 1; i < keys.length(); i = i + 1 {
    let key = keys[i]
    let mut j = i - 1
    while j >= 0 && str_cmp(keys[j], key) > 0 {
      keys[j + 1] = keys[j]
      j -= 1
    }
    keys[j + 1] = key
  }
  keys
}

///|
/// Render a `Value` to its output string, as Go's template does when a pipeline
/// value is printed. A `Null` (including a missing key) prints as the empty
/// string.
fn to_output(v : Value) -> String {
  match v {
    Null => ""
    Missing => "<no value>"
    Bool(b) => if b { "true" } else { "false" }
    Int(n) => n.to_string()
    Float(f) => f.to_string()
    Str(s) => s
    List(xs) => {
      let sb = StringBuilder()
      sb.write_string("[")
      for i = 0; i < xs.length(); i = i + 1 {
        if i > 0 {
          sb.write_string(" ")
        }
        sb.write_string(to_output(xs[i]))
      }
      sb.write_string("]")
      sb.to_string()
    }
    Dict(m) => {
      let sb = StringBuilder()
      sb.write_string("map[")
      let keys = sorted_keys(m)
      for i = 0; i < keys.length(); i = i + 1 {
        if i > 0 {
          sb.write_string(" ")
        }
        sb.write_string(keys[i])
        sb.write_string(":")
        sb.write_string(to_output(m.get(keys[i]).unwrap()))
      }
      sb.write_string("]")
      sb.to_string()
    }
  }
}

///|
fn follow(
  v : Value,
  chain : Array[String],
  missing : MissingKey,
) -> Value raise Refused {
  let mut cur = v
  for f in chain {
    cur = match cur {
      Dict(m) =>
        match m.get(f) {
          Some(x) => x
          None =>
            match missing {
              Zero => Null
              Literal => Missing
              Error =>
                raise ExecError("the template data has no field '" + f + "'")
            }
        }
      Null => Null
      Missing => Missing
      _ =>
        raise ExecError("cannot access field '" + f + "' of a non-object value")
    }
  }
  cur
}

///|
fn eval_arg(
  env : Env,
  a : Arg,
  dot : Value,
  vars : Map[String, Value],
) -> Value raise Refused {
  match a {
    Dot => dot
    Field(chain) => follow(dot, chain, env.missing_key)
    Var(name, chain) => {
      let base = if name == "" {
        env.root
      } else {
        match vars.get(name) {
          Some(v) => v
          None => raise ExecError("undefined variable $" + name)
        }
      }
      follow(base, chain, env.missing_key)
    }
    StrLit(s) => Str(s)
    IntLit(n) => Int(n)
    FloatLit(f) => Float(f)
    BoolLit(b) => Bool(b)
    NilLit => Null
    Sub(cmds) => eval_pipeline(env, cmds, dot, vars)
  }
}

///|
fn eval_command(
  env : Env,
  cmd : Command,
  dot : Value,
  vars : Map[String, Value],
  piped : Value?,
) -> Value raise Refused {
  let args : Array[Value] = []
  for a in cmd.args {
    args.push(eval_arg(env, a, dot, vars))
  }
  match cmd.fn_ {
    Some(name) => {
      match piped {
        Some(p) => args.push(p)
        None => ()
      }
      match env.funcs.get(name) {
        Some(f) => f(args)
        None => raise ExecError("function '" + name + "' is not defined")
      }
    }
    None => {
      match piped {
        Some(_) => raise ExecError("cannot pipe a value into a non-function")
        None => ()
      }
      if args.length() != 1 {
        raise ExecError("value command must have exactly one argument")
      }
      args[0]
    }
  }
}

///|
fn eval_pipeline(
  env : Env,
  cmds : Array[Command],
  dot : Value,
  vars : Map[String, Value],
) -> Value raise Refused {
  let mut acc : Value? = None
  for cmd in cmds {
    acc = Some(eval_command(env, cmd, dot, vars, acc))
  }
  match acc {
    Some(v) => v
    None => raise ExecError("empty pipeline")
  }
}

///|
fn render_nodes(
  env : Env,
  nodes : Array[Node],
  dot : Value,
  vars : Map[String, Value],
  sb : StringBuilder,
) -> Unit raise Refused {
  for node in nodes {
    match node {
      Text(t) => sb.write_string(t)
      Action(cmds) =>
        sb.write_string(to_output(eval_pipeline(env, cmds, dot, vars)))
      Assign(name, cmds) => vars[name] = eval_pipeline(env, cmds, dot, vars)
      IfNode(cmds, then_nodes, else_nodes) => {
        let v = eval_pipeline(env, cmds, dot, vars)
        let child = vars.copy()
        if truthy(v) {
          render_nodes(env, then_nodes, dot, child, sb)
        } else {
          render_nodes(env, else_nodes, dot, child, sb)
        }
      }
      WithNode(cmds, body, else_nodes) => {
        let v = eval_pipeline(env, cmds, dot, vars)
        let child = vars.copy()
        if truthy(v) {
          render_nodes(env, body, v, child, sb)
        } else {
          render_nodes(env, else_nodes, dot, child, sb)
        }
      }
      RangeNode(cmds, key_var, val_var, body, else_nodes) => {
        let v = eval_pipeline(env, cmds, dot, vars)
        match v {
          List(xs) =>
            if xs.length() == 0 {
              render_nodes(env, else_nodes, dot, vars.copy(), sb)
            } else {
              for i = 0; i < xs.length(); i = i + 1 {
                let child = vars.copy()
                match key_var {
                  Some(k) => child[k] = Int(i.to_int64())
                  None => ()
                }
                match val_var {
                  Some(nm) => child[nm] = xs[i]
                  None => ()
                }
                render_nodes(env, body, xs[i], child, sb)
              }
            }
          Dict(m) => {
            let keys = sorted_keys(m)
            if keys.length() == 0 {
              render_nodes(env, else_nodes, dot, vars.copy(), sb)
            } else {
              for key in keys {
                let value = m.get(key).unwrap()
                let child = vars.copy()
                match key_var {
                  Some(k) => child[k] = Str(key)
                  None => ()
                }
                match val_var {
                  Some(nm) => child[nm] = value
                  None => ()
                }
                render_nodes(env, body, value, child, sb)
              }
            }
          }
          Null => render_nodes(env, else_nodes, dot, vars.copy(), sb)
          _ =>
            raise ExecError("range: cannot iterate over a non-list/dict value")
        }
      }
    }
  }
}

// ── Pipeline function library ────────────────────────────────────────────────
