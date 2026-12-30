// Copyright 2026 Leo Cheng
// SPDX-License-Identifier: Apache-2.0

///|
/// Byte-offset alignment table mapping each normalized UTF-8 byte position
/// back to its source UTF-8 byte span `[src_start[i], src_end[i])`.
pub struct NormAlignment {
  src_start : Array[Int32]
  src_end : Array[Int32]
  src_len : Int32
}

///|
/// Build an identity alignment where every byte maps to itself.
pub fn NormAlignment::identity(byte_len : Int32) -> NormAlignment {
  let src_start : Array[Int32] = Array::makei(byte_len, fn(i) { i })
  let src_end : Array[Int32] = Array::makei(byte_len, fn(i) { i + 1 })
  { src_start, src_end, src_len: byte_len, }
}

///|
/// Map a normalized UTF-8 byte span `[norm_start, norm_end)` back to its
/// enclosing original source UTF-8 byte span `(start, end)`.
pub fn NormAlignment::map_span(
  self : NormAlignment,
  norm_start : Int32,
  norm_end : Int32,
) -> (Int32, Int32) {
  let n = self.src_start.length()
  if n == 0 {
    return (0, 0)
  }
  let s_idx = if norm_start < 0 {
    0
  } else if norm_start >= n {
    n - 1
  } else {
    norm_start
  }
  let e_raw = if norm_end <= norm_start { norm_start + 1 } else { norm_end }
  let e_idx = if e_raw - 1 < 0 {
    0
  } else if e_raw - 1 >= n {
    n - 1
  } else {
    e_raw - 1
  }
  let mut lo = self.src_start[s_idx]
  let mut hi = self.src_end[e_idx]
  if lo < 0 {
    lo = 0
  }
  if hi < lo {
    hi = lo
  }
  if hi > self.src_len {
    hi = self.src_len
  }
  (lo, hi)
}

///|
/// Return the source byte length covered by this alignment.
pub fn NormAlignment::source_len(self : NormAlignment) -> Int32 {
  self.src_len
}

///|
/// Apply a rule-based normalizer and return `(bytes, alignment)`.
fn Normalizer::apply_rule_aligned(
  self : Normalizer,
  input : Bytes,
) -> (Bytes, NormAlignment) raise @refused.Refused {
  let out : Array[Byte] = []
  let starts : Array[Int32] = []
  let ends : Array[Int32] = []
  if input.length() == 0 {
    return (b"", NormAlignment::identity(0))
  }
  let spaces : Bytes = if self.escape_whitespaces {
    b"\xE2\x96\x81"
  } else {
    b" "
  }
  let mut at = 0
  if self.remove_extra_whitespaces {
    while at < input.length() {
      let (chunk, width) = self.prefix(input, at)
      if chunk.length() != 1 || chunk[0] != b' ' {
        break
      }
      at = at + width
    }
  }
  if at >= input.length() {
    return (b"", { src_start: [], src_end: [], src_len: input.length(), })
  }
  if !self.treat_whitespace_as_suffix && self.add_dummy_prefix {
    for i = 0; i < spaces.length(); i = i + 1 {
      out.push(spaces[i])
      starts.push(at)
      ends.push(at)
    }
  }
  let mut previous_was_space = self.remove_extra_whitespaces
  while at < input.length() {
    let (chunk, width) = self.prefix(input, at)
    let mut from = 0
    if previous_was_space {
      while from < chunk.length() && chunk[from] == b' ' {
        from = from + 1
      }
    }
    if from < chunk.length() {
      for i = from; i < chunk.length(); i = i + 1 {
        if chunk[i] == b' ' {
          for k = 0; k < spaces.length(); k = k + 1 {
            out.push(spaces[k])
            starts.push(at)
            ends.push(at + width)
          }
        } else {
          out.push(chunk[i])
          starts.push(at)
          ends.push(at + width)
        }
      }
      previous_was_space = chunk[chunk.length() - 1] == b' '
    }
    at = at + width
    if !self.remove_extra_whitespaces {
      previous_was_space = false
    }
  }
  if self.remove_extra_whitespaces {
    while out.length() >= spaces.length() {
      let mut tail = true
      for i = 0; i < spaces.length(); i = i + 1 {
        if out[out.length() - spaces.length() + i] != spaces[i] {
          tail = false
          break
        }
      }
      if !tail {
        break
      }
      for i = 0; i < spaces.length(); i = i + 1 {
        ignore(out.pop())
        ignore(starts.pop())
        ignore(ends.pop())
      }
    }
  }
  if self.treat_whitespace_as_suffix && self.add_dummy_prefix {
    let end_pos = input.length()
    for i = 0; i < spaces.length(); i = i + 1 {
      out.push(spaces[i])
      starts.push(end_pos)
      ends.push(end_pos)
    }
  }
  (
    Bytes::from_array(out),
    { src_start: starts, src_end: ends, src_len: input.length(), },
  )
}
