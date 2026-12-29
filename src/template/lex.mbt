///|
/// Index of the `}}` that closes an action started at `from`, skipping `"…"` and
/// `` `…` `` string literals so a `}}` inside a string is not mistaken for the
/// delimiter. Returns `-1` if unterminated.
fn find_close(src : String, from : Int32) -> Int32 {
  let n = src.length()
  let mut i = from
  while i < n {
    let c = src[i]
    if c == '"' {
      i += 1
      while i < n && src[i] != '"' {
        if src[i] == '\\' {
          i += 2
        } else {
          i += 1
        }
      }
      i += 1
    } else if c == '`' {
      i += 1
      while i < n && src[i] != '`' {
        i += 1
      }
      i += 1
    } else if c == '}' && i + 1 < n && src[i + 1] == '}' {
      return i
    } else {
      i += 1
    }
  }
  -1
}

///|
fn trim_left_ws(s : String) -> String {
  let n = s.length()
  let mut a = 0
  while a < n && @text.is_ws(s[a]) {
    a += 1
  }
  s[a:n].to_owned()
}

///|
fn trim_right_ws(s : String) -> String {
  let mut b = s.length()
  while b > 0 && @text.is_ws(s[b - 1]) {
    b -= 1
  }
  s[0:b].to_owned()
}

///|
/// Split `src` into literal-text and action pieces, honouring `{{- -}}`
/// whitespace-trim markers and dropping `{{/* comments */}}`.
fn scan_with(src : String, trim : Trim) -> Array[Piece] raise Refused {
  let pieces : Array[Piece] = []
  let n = src.length()
  let mut i = 0
  let mut text_start = 0
  let mut trim_next_left = false
  while i < n {
    if src[i] == '{' && i + 1 < n && src[i + 1] == '{' {
      let mut body_start = i + 2
      let mut left_trim_prev = false
      if body_start < n &&
        src[body_start] == '-' &&
        body_start + 1 < n &&
        @text.is_ws(src[body_start + 1]) {
        left_trim_prev = true
        body_start += 1
      }
      let mut t = src[text_start:i].to_owned()
      if trim_next_left {
        t = trim_left_ws(t)
      }
      if left_trim_prev {
        t = trim_right_ws(t)
      }
      if t != "" {
        pieces.push(PText(t))
      }
      trim_next_left = false
      let close = find_close(src, body_start)
      if close < 0 {
        raise ParseError("unclosed action, missing '}}'")
      }
      let mut body_end = close
      let mut right_trim_next = false
      if body_end - 1 >= body_start &&
        src[body_end - 1] == '-' &&
        body_end - 2 >= body_start &&
        @text.is_ws(src[body_end - 2]) {
        right_trim_next = true
        body_end -= 1
      }
      let body = @text.trim(src[body_start:body_end].to_owned())
      if @text.starts_with(body, "/*") {
        // comment — emit nothing
        ()
      } else {
        pieces.push(PAction(body))
      }
      trim_next_left = right_trim_next
      i = close + 2
      text_start = i
    } else {
      i += 1
    }
  }
  let mut t = src[text_start:n].to_owned()
  if trim_next_left {
    t = trim_left_ws(t)
  }
  if t != "" {
    pieces.push(PText(t))
  }
  trim_pieces(pieces, trim)
}

///|
/// The text up to and including its first newline, dropped when nothing but
/// whitespace stands before that newline — the blank line an action sat on.
fn trim_leading_blank_line(s : String) -> String {
  let mut i = 0
  while i < s.length() && @text.is_ws(s[i]) && s[i] != '\n' {
    i = i + 1
  }
  if i < s.length() && s[i] == '\n' {
    s[i + 1:].to_owned()
  } else {
    s
  }
}

///|
/// The text after its last newline, dropped when nothing but whitespace follows
/// that newline, keeping the newline itself.
fn trim_trailing_blank_line(s : String) -> String {
  let mut b = s.length()
  while b > 0 && @text.is_ws(s[b - 1]) && s[b - 1] != '\n' {
    b = b - 1
  }
  if b > 0 && s[b - 1] == '\n' {
    s[0:b].to_owned()
  } else {
    s
  }
}

///|
/// Apply a blanket trimming policy to the text between actions. `Markers` leaves
/// the pieces as the template wrote them; `Actions` trims every run of whitespace
/// that touches an action; `BlankLines` drops the lines that hold nothing but the
/// action, and keeps the spaces it shares with other text.
fn trim_pieces(pieces : Array[Piece], trim : Trim) -> Array[Piece] {
  if trim is Markers {
    return pieces
  }
  let n = pieces.length()
  let out : Array[Piece] = []
  for i = 0; i < n; i = i + 1 {
    match pieces[i] {
      PText(t) => {
        let mut s = t
        if i > 0 && pieces[i - 1] is PAction(_) {
          s = if trim is Actions {
            trim_left_ws(s)
          } else {
            trim_leading_blank_line(s)
          }
        }
        if i + 1 < n && pieces[i + 1] is PAction(_) {
          s = if trim is Actions {
            trim_right_ws(s)
          } else {
            trim_trailing_blank_line(s)
          }
        }
        out.push(PText(s))
      }
      action => out.push(action)
    }
  }
  out
}

// ── Lexing: action body → tokens ─────────────────────────────────────────────

///|
priv enum Tok {
  TWord(String)
  TStr(String)
  TPipe
  TLparen
  TRparen
  TAssign
  TEq
  TComma
}

///|
/// Tokenise one action body: identifiers/fields/variables/numbers become
/// `TWord`, quoted and raw strings become `TStr`, and `|`, `(`, `)`, `,`, `:=`,
/// `=` become their own tokens.
fn lex_action(body : String) -> Array[Tok] raise Refused {
  let toks : Array[Tok] = []
  let n = body.length()
  let mut i = 0
  while i < n {
    let c = body[i]
    if @text.is_ws(c) {
      i += 1
    } else if c == '|' {
      toks.push(TPipe)
      i += 1
    } else if c == '(' {
      toks.push(TLparen)
      i += 1
    } else if c == ')' {
      toks.push(TRparen)
      i += 1
    } else if c == ',' {
      toks.push(TComma)
      i += 1
    } else if c == ':' && i + 1 < n && body[i + 1] == '=' {
      toks.push(TAssign)
      i += 2
    } else if c == '=' {
      toks.push(TEq)
      i += 1
    } else if c == '"' {
      i += 1
      let sb = StringBuilder()
      let mut done = false
      while !done {
        if i >= n {
          raise ParseError("unterminated string literal")
        }
        let ch = body[i]
        if ch == '"' {
          i += 1
          done = true
        } else if ch == '\\' && i + 1 < n {
          let e = body[i + 1]
          let code = if e == 'n' {
            10
          } else if e == 't' {
            9
          } else if e == 'r' {
            13
          } else {
            e.to_int()
          }
          sb.write_char(code.unsafe_to_char())
          i += 2
        } else {
          sb.write_char(ch.to_int().unsafe_to_char())
          i += 1
        }
      }
      toks.push(TStr(sb.to_string()))
    } else if c == '`' {
      i += 1
      let start = i
      while i < n && body[i] != '`' {
        i += 1
      }
      if i >= n {
        raise ParseError("unterminated raw string literal")
      }
      toks.push(TStr(body[start:i].to_owned()))
      i += 1
    } else {
      let start = i
      while i < n {
        let d = body[i]
        if @text.is_ws(d) ||
          d == '|' ||
          d == '(' ||
          d == ')' ||
          d == ',' ||
          d == '"' ||
          d == '`' ||
          d == '=' ||
          (d == ':' && i + 1 < n && body[i + 1] == '=') {
          break
        }
        i += 1
      }
      toks.push(TWord(body[start:i].to_owned()))
    }
  }
  toks
}

// ── Parsing: tokens → commands ───────────────────────────────────────────────
