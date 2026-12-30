// Copyright 2026 Leo Cheng
// SPDX-License-Identifier: Apache-2.0

///|
/// The code point at a UTF-16 offset.
fn char_at(text : StringView, i : Int32) -> Char {
  let n = text.at(i).to_int()
  if n >= 0xD800 && n <= 0xDBFF && i + 1 < text.length() {
    let v = text.at(i + 1).to_int()
    if v >= 0xDC00 && v <= 0xDFFF {
      return (0x10000 + (n - 0xD800) * 0x400 + (v - 0xDC00)).unsafe_to_char()
    }
  }
  n.unsafe_to_char()
}

///|
/// The offset just past the code point that starts at `i`.
fn step(text : StringView, i : Int32) -> Int32 {
  let n = text.at(i).to_int()
  if n >= 0xD800 && n <= 0xDBFF && i + 1 < text.length() {
    let v = text.at(i + 1).to_int()
    if v >= 0xDC00 && v <= 0xDFFF {
      return i + 2
    }
  }
  i + 1
}

///|
fn ascii_lower(c : Char) -> Char {
  let n = c.to_int()
  if n >= 0x41 && n <= 0x5A {
    return (n + 32).unsafe_to_char()
  }
  c
}

///|
/// The length of `(?i:'s|'t|'re|'ve|'m|'ll|'d)` at `i`, or 0 when there is none.
fn contraction_len(text : StringView, i : Int32, len : Int32) -> Int32 {
  if i >= len || char_at(text, i) != '\'' {
    return 0
  }
  let j = step(text, i)
  if j >= len {
    return 0
  }
  let first = ascii_lower(char_at(text, j))
  if first == 's' || first == 't' || first == 'm' || first == 'd' {
    return step(text, j) - i
  }
  if (first == 'l' || first == 'v' || first == 'r') && j + 1 < len {
    let second = ascii_lower(char_at(text, j + 1))
    if (first == 'l' && second == 'l') ||
      (first == 'v' && second == 'e') ||
      (first == 'r' && second == 'e') {
      return j + 2 - i
    }
  }
  0
}

///|
/// The end of `i` extended by a contraction when one starts there.
fn with_contraction(text : StringView, i : Int32, len : Int32) -> Int32 {
  let width = contraction_len(text, i, len)
  if width == 0 {
    i
  } else {
    i + width
  }
}

///|
/// The end of the longest run from `i` of characters `accept` takes.
fn run_end(
  text : StringView,
  i : Int32,
  len : Int32,
  accept : (Char) -> Bool,
) -> Int32 {
  let mut e = i
  while e < len && accept(char_at(text, e)) {
    e = step(text, e)
  }
  e
}

///|
/// The end of the whitespace run at `i`, and the start of its last character.
fn space_run(text : StringView, i : Int32, len : Int32) -> (Int32, Int32) {
  let mut e = i
  let mut last = i
  while e < len && is_space(char_at(text, e)) {
    last = e
    e = step(text, e)
  }
  (e, last)
}

///|
/// Punctuation, symbols and everything else that is neither whitespace nor a
/// letter nor a number, which is what `[^\s\p{L}\p{N}]` collects.
fn is_other(c : Char) -> Bool {
  !(is_space(c) || is_letter(c) || is_number(c))
}

///|
fn is_line_break(c : Char) -> Bool {
  c == '\r' || c == '\n'
}

///|
/// `[\r\n/]`, the tail the `o200k_base` punctuation rule keeps.
fn is_line_or_slash(c : Char) -> Bool {
  c == '\r' || c == '\n' || c == '/'
}

///|
/// `[^\r\n\p{L}\p{N}]?`, the single character the case-aware rules may take
/// ahead of a word.
fn is_word_prefix(c : Char) -> Bool {
  !(is_cr(c) || is_lf(c) || is_letter(c) || is_number(c))
}

///|
/// `[\p{Lu}\p{Lt}\p{Lm}\p{Lo}\p{M}]*[\p{Ll}\p{Lm}\p{Lo}\p{M}]+` followed by an
/// optional contraction.
fn capitals_then_word(text : StringView, start : Int32, len : Int32) -> Int32 {
  let capitals = run_end(text, start, len, is_upper_class)
  let mut k = capitals
  while k >= start {
    if k < len && is_lower_class(char_at(text, k)) {
      return with_contraction(text, run_end(text, k, len, is_lower_class), len)
    }
    if k == start {
      break
    }
    k -= 1
  }
  -1
}

///|
/// `[\p{Lu}\p{Lt}\p{Lm}\p{Lo}\p{M}]+[\p{Ll}\p{Lm}\p{Lo}\p{M}]*` followed by an
/// optional contraction.
fn word_then_rest(text : StringView, start : Int32, len : Int32) -> Int32 {
  let capitals = run_end(text, start, len, is_upper_class)
  if capitals == start {
    return -1
  }
  with_contraction(text, run_end(text, capitals, len, is_lower_class), len)
}

///|
/// The end of the `o200k_base` match at `i`.
fn o200k_end(text : StringView, i : Int32, len : Int32) -> Int32 {
  let c = char_at(text, i)
  let prefixed = is_word_prefix(c) && i + 1 < len
  let after = if prefixed { step(text, i) } else { i }
  if prefixed {
    let e = capitals_then_word(text, after, len)
    if e >= 0 {
      return e
    }
  }
  let e = capitals_then_word(text, i, len)
  if e >= 0 {
    return e
  }
  if prefixed {
    let e = word_then_rest(text, after, len)
    if e >= 0 {
      return e
    }
  }
  let e = word_then_rest(text, i, len)
  if e >= 0 {
    return e
  }
  if is_number(c) {
    let mut e = i
    let mut n = 0
    while n < 3 && e < len && is_number(char_at(text, e)) {
      e = step(text, e)
      n += 1
    }
    return e
  }
  if c == ' ' && after < len && is_other(char_at(text, after)) {
    return run_end(
      text,
      run_end(text, after, len, is_other),
      len,
      is_line_or_slash,
    )
  }
  if is_other(c) {
    return run_end(text, run_end(text, i, len, is_other), len, is_line_or_slash)
  }
  let (stop, last) = space_run(text, i, len)
  let mut k = last
  while k >= i {
    if is_line_break(char_at(text, k)) {
      return run_end(text, k, len, is_line_break)
    }
    if k == i {
      break
    }
    k -= 1
  }
  if stop == len {
    return stop
  }
  if last > i {
    return last
  }
  stop
}

///|
/// The end of the `cl100k_base` match at `i`.
fn cl100k_end(text : StringView, i : Int32, len : Int32) -> Int32 {
  let c = char_at(text, i)
  let width = contraction_len(text, i, len)
  if width > 0 {
    return i + width
  }
  let after = if is_word_prefix(c) { step(text, i) } else { i }
  if after < len && is_letter(char_at(text, after)) {
    return run_end(text, after, len, is_letter)
  }
  if is_number(c) {
    let mut e = i
    let mut n = 0
    while n < 3 && e < len && is_number(char_at(text, e)) {
      e = step(text, e)
      n += 1
    }
    return e
  }
  if c == ' ' && after < len && is_other(char_at(text, after)) {
    return run_end(
      text,
      run_end(text, after, len, is_other),
      len,
      is_line_break,
    )
  }
  if is_other(c) {
    return run_end(text, run_end(text, i, len, is_other), len, is_line_break)
  }
  let (stop, last) = space_run(text, i, len)
  if stop == len {
    return stop
  }
  let mut k = last
  while k >= i {
    if is_line_break(char_at(text, k)) {
      return step(text, k)
    }
    if k == i {
      break
    }
    k -= 1
  }
  if last > i {
    return last
  }
  stop
}

///|
/// The end of the `r50k`/`gpt2` match at `i`.
fn gpt2_end(text : StringView, i : Int32, len : Int32) -> Int32 {
  let c = char_at(text, i)
  if c == '\'' {
    let j = step(text, i)
    if j < len {
      let first = char_at(text, j)
      let lower = ascii_lower(first) == first
      if lower && contraction_len(text, i, len) > 0 {
        return i + contraction_len(text, i, len)
      }
    }
  }
  let after = if c == ' ' { step(text, i) } else { i }
  if after < len && is_letter(char_at(text, after)) {
    return run_end(text, after, len, is_letter)
  }
  if after < len && is_number(char_at(text, after)) {
    return run_end(text, after, len, is_number)
  }
  if after < len && is_other(char_at(text, after)) {
    return run_end(text, after, len, is_other)
  }
  let (stop, last) = space_run(text, i, len)
  if stop == len {
    return stop
  }
  if last > i {
    return last
  }
  stop
}
