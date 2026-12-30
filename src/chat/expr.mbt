// Copyright 2026 Leo Cheng
// SPDX-License-Identifier: Apache-2.0

///|
fn tokenize_expr(src : StringView) -> Array[String] {
  let toks : Array[String] = []
  let mut i = 0
  let n = src.length()
  while i < n {
    let c = src.at(i).to_int().unsafe_to_char()
    if c == ' ' || c == '\t' || c == '\n' || c == '\r' {
      i += 1
    } else if c == '\'' || c == '"' {
      let q = c
      let start = i
      i += 1
      while i < n {
        let ch = src.at(i).to_int().unsafe_to_char()
        if ch == '\\' && i + 1 < n {
          i += 2
        } else if ch == q {
          i += 1
          break
        } else {
          i += 1
        }
      }
      toks.push(src.exact_view(start~, end=i).to_owned())
    } else if i + 1 < n &&
      (
        (c == '=' && src.at(i + 1).to_int().unsafe_to_char() == '=') ||
        (c == '!' && src.at(i + 1).to_int().unsafe_to_char() == '=') ||
        (c == '<' && src.at(i + 1).to_int().unsafe_to_char() == '=') ||
        (c == '>' && src.at(i + 1).to_int().unsafe_to_char() == '=')
      ) {
      toks.push(src.exact_view(start=i, end=i + 2).to_owned())
      i += 2
    } else if c == '.' ||
      c == ',' ||
      c == '|' ||
      c == '(' ||
      c == ')' ||
      c == '[' ||
      c == ']' ||
      c == '+' ||
      c == '-' ||
      c == '*' ||
      c == '<' ||
      c == '>' {
      toks.push(c.to_string())
      i += 1
    } else {
      let start = i
      while i < n {
        let ch = src.at(i).to_int().unsafe_to_char()
        if ch == ' ' ||
          ch == '\t' ||
          ch == '\n' ||
          ch == '.' ||
          ch == ',' ||
          ch == '|' ||
          ch == '(' ||
          ch == ')' ||
          ch == '[' ||
          ch == ']' ||
          ch == '+' ||
          ch == '-' ||
          ch == '*' ||
          ch == '=' ||
          ch == '!' ||
          ch == '<' ||
          ch == '>' ||
          ch == '\'' ||
          ch == '"' {
          break
        }
        i += 1
      }
      toks.push(src.exact_view(start~, end=i).to_owned())
    }
  }
  toks
}

///|
fn parse_expr(src : StringView) -> Expr raise @refused.Refused {
  let toks = tokenize_expr(src)
  let pos = Ref(0)
  parse_or(toks, pos)
}

///|
fn peek(toks : Array[String], pos : Ref[Int32]) -> String {
  if pos.val < toks.length() {
    toks[pos.val]
  } else {
    ""
  }
}

///|
fn parse_or(
  toks : Array[String],
  pos : Ref[Int32],
) -> Expr raise @refused.Refused {
  let mut left = parse_and(toks, pos)
  while peek(toks, pos) == "or" {
    pos.val += 1
    left = Bin("or", left, parse_and(toks, pos))
  }
  left
}

///|
fn parse_and(
  toks : Array[String],
  pos : Ref[Int32],
) -> Expr raise @refused.Refused {
  let mut left = parse_not(toks, pos)
  while peek(toks, pos) == "and" {
    pos.val += 1
    left = Bin("and", left, parse_not(toks, pos))
  }
  left
}

///|
fn parse_not(
  toks : Array[String],
  pos : Ref[Int32],
) -> Expr raise @refused.Refused {
  if peek(toks, pos) == "not" {
    pos.val += 1
    return Unary("not", parse_not(toks, pos))
  }
  parse_cmp(toks, pos)
}

///|
fn parse_cmp(
  toks : Array[String],
  pos : Ref[Int32],
) -> Expr raise @refused.Refused {
  let mut left = parse_add(toks, pos)
  while true {
    let t = peek(toks, pos)
    if t == "==" ||
      t == "!=" ||
      t == "<" ||
      t == ">" ||
      t == "<=" ||
      t == ">=" ||
      t == "in" {
      pos.val += 1
      left = Bin(t, left, parse_add(toks, pos))
    } else if t == "is" {
      pos.val += 1
      let mut neg = false
      if peek(toks, pos) == "not" {
        neg = true
        pos.val += 1
      }
      let test_name = peek(toks, pos)
      pos.val += 1
      left = IsTest(left, test_name, neg)
    } else {
      break
    }
  }
  left
}

///|
fn parse_add(
  toks : Array[String],
  pos : Ref[Int32],
) -> Expr raise @refused.Refused {
  let mut left = parse_filter(toks, pos)
  while peek(toks, pos) == "+" || peek(toks, pos) == "-" {
    let op = peek(toks, pos)
    pos.val += 1
    left = Bin(op, left, parse_filter(toks, pos))
  }
  left
}

///|
fn parse_filter(
  toks : Array[String],
  pos : Ref[Int32],
) -> Expr raise @refused.Refused {
  let mut expr = parse_postfix(toks, pos)
  while peek(toks, pos) == "|" {
    pos.val += 1
    let fname = peek(toks, pos)
    pos.val += 1
    let args : Array[Expr] = []
    if peek(toks, pos) == "(" {
      pos.val += 1
      while peek(toks, pos) != ")" && !peek(toks, pos).is_empty() {
        args.push(parse_or(toks, pos))
        if peek(toks, pos) == "," {
          pos.val += 1
        }
      }
      if peek(toks, pos) == ")" {
        pos.val += 1
      }
    }
    expr = Filter(expr, fname, args)
  }
  expr
}

///|
fn parse_postfix(
  toks : Array[String],
  pos : Ref[Int32],
) -> Expr raise @refused.Refused {
  let mut expr = parse_primary(toks, pos)
  while true {
    let t = peek(toks, pos)
    if t == "." {
      pos.val += 1
      let attr = peek(toks, pos)
      pos.val += 1
      expr = Attr(expr, attr)
    } else if t == "[" {
      pos.val += 1
      let idx_expr = parse_or(toks, pos)
      if peek(toks, pos) == "]" {
        pos.val += 1
      }
      expr = Index(expr, idx_expr)
    } else {
      break
    }
  }
  expr
}

///|
fn unquote_str(tok : String) -> String {
  let inner = tok.exact_view(start=1, end=tok.length() - 1)
  let buf = StringBuilder()
  let mut i = 0
  while i < inner.length() {
    let c = inner.at(i).to_int().unsafe_to_char()
    if c == '\\' && i + 1 < inner.length() {
      let next = inner.at(i + 1).to_int().unsafe_to_char()
      match next {
        'n' => buf.write_char('\n')
        'r' => buf.write_char('\r')
        't' => buf.write_char('\t')
        '\\' => buf.write_char('\\')
        '\'' => buf.write_char('\'')
        '"' => buf.write_char('"')
        other => buf.write_char(other)
      }
      i += 2
    } else {
      buf.write_char(c)
      i += 1
    }
  }
  buf.to_string()
}

///|
fn parse_primary(
  toks : Array[String],
  pos : Ref[Int32],
) -> Expr raise @refused.Refused {
  let t = peek(toks, pos)
  if t.is_empty() {
    return Lit(Null)
  }
  pos.val += 1
  if t == "(" {
    let e = parse_or(toks, pos)
    if peek(toks, pos) == ")" {
      pos.val += 1
    }
    return e
  }
  if t == "[" {
    let items : Array[Expr] = []
    while peek(toks, pos) != "]" && !peek(toks, pos).is_empty() {
      items.push(parse_or(toks, pos))
      if peek(toks, pos) == "," {
        pos.val += 1
      }
    }
    if peek(toks, pos) == "]" {
      pos.val += 1
    }
    return ListLit(items)
  }
  if t.has_prefix("'") || t.has_prefix("\"") {
    return Lit(Str(unquote_str(t)))
  }
  if t == "true" || t == "True" {
    return Lit(Bool(true))
  }
  if t == "false" || t == "False" {
    return Lit(Bool(false))
  }
  if t == "none" || t == "None" {
    return Lit(Null)
  }
  let c0 = t.at(0).to_int()
  if c0 >= 0x30 && c0 <= 0x39 {
    let mut acc = 0
    for i = 0; i < t.length(); i = i + 1 {
      acc = acc * 10 + (t.at(i).to_int() - 0x30)
    }
    return Lit(Int(acc))
  }
  if peek(toks, pos) == "(" {
    pos.val += 1
    let args : Array[Expr] = []
    while peek(toks, pos) != ")" && !peek(toks, pos).is_empty() {
      args.push(parse_or(toks, pos))
      if peek(toks, pos) == "," {
        pos.val += 1
      }
    }
    if peek(toks, pos) == ")" {
      pos.val += 1
    }
    return Call(t, args)
  }
  Var(t)
}

///|
