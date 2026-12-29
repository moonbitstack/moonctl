///|
fn TokCursor::expect_rparen(self : TokCursor) -> Unit raise Refused {
  if self.pos < self.toks.length() {
    match self.toks[self.pos] {
      TRparen => self.pos += 1
      _ => raise ParseError("expected ')'")
    }
  } else {
    raise ParseError("expected ')'")
  }
}

///|
fn TokCursor::parse_command(self : TokCursor) -> Command raise Refused {
  if self.pos >= self.toks.length() {
    raise ParseError("expected a command")
  }
  match self.toks[self.pos] {
    TStr(s) => {
      self.pos += 1
      { fn_: None, args: [StrLit(s)], }
    }
    TLparen => {
      self.pos += 1
      let sub = self.parse_pipeline()
      self.expect_rparen()
      { fn_: None, args: [Sub(sub)], }
    }
    TWord(w) => {
      self.pos += 1
      if is_value_word(w) {
        { fn_: None, args: [classify_value(w)], }
      } else {
        let args : Array[Arg] = []
        let mut stop = false
        while !stop {
          if self.pos >= self.toks.length() {
            break
          }
          match self.toks[self.pos] {
            TPipe => stop = true
            TRparen => stop = true
            TStr(s) => {
              args.push(StrLit(s))
              self.pos += 1
            }
            TLparen => {
              self.pos += 1
              let sub = self.parse_pipeline()
              self.expect_rparen()
              args.push(Sub(sub))
            }
            TWord(aw) => {
              args.push(classify_value(aw))
              self.pos += 1
            }
            TComma => raise ParseError("unexpected ',' in arguments")
            TAssign => raise ParseError("unexpected ':=' in arguments")
            TEq => raise ParseError("unexpected '=' in arguments")
          }
        }
        { fn_: Some(w), args, }
      }
    }
    _ => raise ParseError("unexpected token; expected a command")
  }
}

///|
fn TokCursor::parse_pipeline(self : TokCursor) -> Array[Command] raise Refused {
  let cmds : Array[Command] = []
  for ;; {
    cmds.push(self.parse_command())
    if self.pos < self.toks.length() {
      match self.toks[self.pos] {
        TPipe => self.pos += 1
        _ => break
      }
    } else {
      break
    }
  }
  cmds
}

///|
/// Parse the pipeline that starts at token `start`, requiring every token to be
/// consumed.
fn pipeline_from(
  toks : Array[Tok],
  start : Int32,
) -> Array[Command] raise Refused {
  let tc = { toks, pos: start, }
  let cmds = tc.parse_pipeline()
  if tc.pos != toks.length() {
    raise ParseError("unexpected trailing tokens in action")
  }
  cmds
}

// ── Parsing: pieces → node tree ──────────────────────────────────────────────

///|
priv struct Parser {
  pieces : Array[Piece]
  mut pos : Int32
}

///|
fn first_word(toks : Array[Tok]) -> String {
  if toks.length() == 0 {
    return ""
  }
  match toks[0] {
    TWord(w) => w
    _ => ""
  }
}

///|
fn is_word(t : Tok, s : String) -> Bool {
  match t {
    TWord(w) => w == s
    _ => false
  }
}

///|
fn find_tassign(toks : Array[Tok]) -> Int32 {
  for i = 0; i < toks.length(); i = i + 1 {
    match toks[i] {
      TAssign => return i
      _ => ()
    }
  }
  -1
}

///|
fn is_assignment(toks : Array[Tok]) -> Bool {
  if toks.length() < 2 {
    return false
  }
  let starts_var = match toks[0] {
    TWord(w) => w.length() > 0 && w[0] == '$'
    _ => false
  }
  if !starts_var {
    return false
  }
  match toks[1] {
    TAssign => true
    TEq => true
    _ => false
  }
}

///|
fn build_assign(toks : Array[Tok]) -> Node raise Refused {
  let name = match toks[0] {
    TWord(w) => w[1:].to_owned()
    _ => raise ParseError("malformed variable assignment")
  }
  Assign(name, pipeline_from(toks, 2))
}

///|
fn drop_first(toks : Array[Tok]) -> Array[Tok] {
  let out : Array[Tok] = []
  for i = 1; i < toks.length(); i = i + 1 {
    out.push(toks[i])
  }
  out
}

///|
fn Parser::parse_if(self : Parser, toks : Array[Tok]) -> Node raise Refused {
  let pipe = pipeline_from(toks, 1)
  let (then_nodes, term) = self.parse_list()
  let tterm = lex_action(term)
  let kw = first_word(tterm)
  let else_nodes : Array[Node] = if kw == "end" {
    []
  } else if kw == "else" {
    if tterm.length() >= 2 && is_word(tterm[1], "if") {
      [self.parse_if(drop_first(tterm))]
    } else {
      let (e, term2) = self.parse_list()
      if first_word(lex_action(term2)) != "end" {
        raise ParseError("expected {{end}} to close {{if}}")
      }
      e
    }
  } else {
    raise ParseError("expected {{else}} or {{end}} to close {{if}}")
  }
  IfNode(pipe, then_nodes, else_nodes)
}

///|
fn Parser::parse_range(self : Parser, toks : Array[Tok]) -> Node raise Refused {
  let assign_idx = find_tassign(toks)
  let mut key_var : String? = None
  let mut val_var : String? = None
  let pipe = if assign_idx >= 0 {
    let names : Array[String] = []
    for i = 1; i < assign_idx; i = i + 1 {
      match toks[i] {
        TWord(w) =>
          if w.length() > 0 && w[0] == '$' {
            names.push(w[1:].to_owned())
          } else {
            raise ParseError("range: expected a $variable")
          }
        TComma => ()
        _ => raise ParseError("range: malformed variable list")
      }
    }
    if names.length() == 1 {
      val_var = Some(names[0])
    } else if names.length() == 2 {
      key_var = Some(names[0])
      val_var = Some(names[1])
    } else {
      raise ParseError("range: expected 1 or 2 variables before ':='")
    }
    pipeline_from(toks, assign_idx + 1)
  } else {
    pipeline_from(toks, 1)
  }
  let (body, term) = self.parse_list()
  let kw = first_word(lex_action(term))
  let els : Array[Node] = if kw == "end" {
    []
  } else if kw == "else" {
    let (e, term2) = self.parse_list()
    if first_word(lex_action(term2)) != "end" {
      raise ParseError("range: expected {{end}}")
    }
    e
  } else {
    raise ParseError("range: expected {{else}} or {{end}}")
  }
  RangeNode(pipe, key_var, val_var, body, els)
}

///|
fn Parser::parse_with(self : Parser, toks : Array[Tok]) -> Node raise Refused {
  let pipe = pipeline_from(toks, 1)
  let (body, term) = self.parse_list()
  let kw = first_word(lex_action(term))
  let els : Array[Node] = if kw == "end" {
    []
  } else if kw == "else" {
    let (e, term2) = self.parse_list()
    if first_word(lex_action(term2)) != "end" {
      raise ParseError("with: expected {{end}}")
    }
    e
  } else {
    raise ParseError("with: expected {{else}} or {{end}}")
  }
  WithNode(pipe, body, els)
}

///|
/// Parse a node list until a `{{end}}` or `{{else}}` (returned as the terminator
/// body) or end of input (empty terminator).
fn Parser::parse_list(self : Parser) -> (Array[Node], String) raise Refused {
  let nodes : Array[Node] = []
  for ;; {
    if self.pos >= self.pieces.length() {
      return (nodes, "")
    }
    match self.pieces[self.pos] {
      PText(t) => {
        nodes.push(Text(t))
        self.pos += 1
      }
      PAction(body) => {
        let toks = lex_action(body)
        let kw = first_word(toks)
        if kw == "end" || kw == "else" {
          self.pos += 1
          return (nodes, body)
        } else if kw == "if" {
          self.pos += 1
          nodes.push(self.parse_if(toks))
        } else if kw == "range" {
          self.pos += 1
          nodes.push(self.parse_range(toks))
        } else if kw == "with" {
          self.pos += 1
          nodes.push(self.parse_with(toks))
        } else if is_assignment(toks) {
          self.pos += 1
          nodes.push(build_assign(toks))
        } else {
          self.pos += 1
          nodes.push(Action(pipeline_from(toks, 0)))
        }
      }
    }
  }
}

// ── Execution ────────────────────────────────────────────────────────────────

///|
priv struct Env {
  root : Value
  funcs : Map[String, FuncFn]
  missing_key : MissingKey
}
