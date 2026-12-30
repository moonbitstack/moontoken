// Copyright 2026 Leo Cheng
// SPDX-License-Identifier: Apache-2.0

///|
fn parse_template(source : String) -> Array[Node] raise @refused.Refused {
  let parts : Array[(Bool, String)] = []
  let mut i = 0
  let n = source.length()
  let mut trim_next = false
  while i < n {
    let mut next_expr = -1
    let mut next_stmt = -1
    let mut next_comm = -1
    let mut j = i
    while j + 1 < n {
      let c0 = source.at(j).to_int().unsafe_to_char()
      let c1 = source.at(j + 1).to_int().unsafe_to_char()
      if c0 == '{' && c1 == '{' {
        next_expr = j
        break
      }
      if c0 == '{' && c1 == '%' {
        next_stmt = j
        break
      }
      if c0 == '{' && c1 == '#' {
        next_comm = j
        break
      }
      j += 1
    }
    let tag_pos = if next_expr >= 0 {
      next_expr
    } else if next_stmt >= 0 {
      next_stmt
    } else if next_comm >= 0 {
      next_comm
    } else {
      n
    }
    if tag_pos > i {
      let mut txt = source.exact_view(start=i, end=tag_pos).to_owned()
      if trim_next {
        txt = txt[:].trim_start().to_owned()
        trim_next = false
      }
      if tag_pos < n &&
        tag_pos + 2 < n &&
        source.at(tag_pos + 2).to_int().unsafe_to_char() == '-' {
        txt = txt[:].trim_end().to_owned()
      }
      if !txt.is_empty() {
        parts.push((false, txt))
      }
    }
    if tag_pos >= n {
      break
    }
    let close_char = if next_expr >= 0 {
      '}'
    } else if next_stmt >= 0 {
      '%'
    } else {
      '#'
    }
    let start_body = tag_pos + 2
    let mut end_body = -1
    let mut k = start_body
    while k + 1 < n {
      if source.at(k).to_int().unsafe_to_char() == close_char &&
        source.at(k + 1).to_int().unsafe_to_char() == '}' {
        end_body = k
        break
      }
      k += 1
    }
    if end_body < 0 {
      raise @refused.Malformed("unclosed template tag", tag_pos)
    }
    let mut inner = source.exact_view(start=start_body, end=end_body)
    if inner.has_prefix("-") {
      inner = inner.exact_view(start=1, end=inner.length())
    }
    if inner.has_suffix("-") {
      trim_next = true
      inner = inner.exact_view(start=0, end=inner.length() - 1)
    }
    let trimmed = inner.trim().to_owned()
    if next_expr >= 0 {
      parts.push((true, "EXPR:" + trimmed))
    } else if next_stmt >= 0 {
      parts.push((true, "STMT:" + trimmed))
    }
    i = end_body + 2
  }
  let idx = Ref(0)
  parse_block(parts, idx, [])
}

///|
fn parse_block(
  parts : Array[(Bool, String)],
  idx : Ref[Int32],
  stops : Array[String],
) -> Array[Node] raise @refused.Refused {
  let nodes : Array[Node] = []
  while idx.val < parts.length() {
    let (is_tag, raw) = parts[idx.val]
    if !is_tag {
      nodes.push(Text(raw))
      idx.val += 1
      continue
    }
    if raw.has_prefix("EXPR:") {
      let body = raw.exact_view(start=5, end=raw.length()).trim()
      nodes.push(Output(parse_expr(body)))
      idx.val += 1
      continue
    }
    let stmt = raw.exact_view(start=5, end=raw.length()).trim().to_owned()
    let head = first_word(stmt)
    if stops.contains(head) {
      return nodes
    }
    idx.val += 1
    if head == "if" {
      let cond_str = stmt.exact_view(start=2, end=stmt.length()).trim()
      let branches : Array[(Expr, Array[Node])] = [
        (
          parse_expr(cond_str),
          parse_block(parts, idx, ["elif", "else", "endif"]),
        ),
      ]
      let mut else_body : Array[Node] = []
      while idx.val < parts.length() {
        let s = parts[idx.val].1
        let st = s.exact_view(start=5, end=s.length()).trim().to_owned()
        let kw = first_word(st)
        idx.val += 1
        if kw == "elif" {
          let ec = st.exact_view(start=4, end=st.length()).trim()
          branches.push(
            (parse_expr(ec), parse_block(parts, idx, ["elif", "else", "endif"])),
          )
        } else if kw == "else" {
          else_body = parse_block(parts, idx, ["endif"])
        } else {
          break
        }
      }
      nodes.push(If(branches, else_body))
    } else if head == "for" {
      let rest = stmt.exact_view(start=3, end=stmt.length()).trim().to_owned()
      let in_pos = match rest.find(" in ") {
        Some(p) => p
        None => raise @refused.Malformed("expected 'in' in for loop", 0)
      }
      let var_name = rest.exact_view(start=0, end=in_pos).trim().to_owned()
      let iter_str = rest.exact_view(start=in_pos + 4, end=rest.length()).trim()
      let body = parse_block(parts, idx, ["endfor"])
      if idx.val < parts.length() {
        idx.val += 1
      }
      nodes.push(For(var_name, parse_expr(iter_str), body))
    } else if head == "set" {
      let rest = stmt.exact_view(start=3, end=stmt.length()).trim().to_owned()
      let eq_pos = match rest.find("=") {
        Some(p) => p
        None => raise @refused.Malformed("expected '=' in set", 0)
      }
      let name = rest.exact_view(start=0, end=eq_pos).trim().to_owned()
      let val_str = rest.exact_view(start=eq_pos + 1, end=rest.length()).trim()
      nodes.push(Set(name, parse_expr(val_str)))
    } else if head == "raise_exception" || stmt.has_prefix("raise_exception(") {
      nodes.push(Raise(parse_expr(stmt[:])))
    }
  }
  nodes
}

///|
fn first_word(s : String) -> String {
  let mut i = 0
  while i < s.length() {
    let c = s.at(i).to_int().unsafe_to_char()
    if c == ' ' || c == '\t' || c == '(' || c == '\n' {
      break
    }
    i += 1
  }
  s.exact_view(start=0, end=i).to_owned()
}

///|
