// Copyright 2026 Leo Cheng
// SPDX-License-Identifier: Apache-2.0

///|
/// How text is cut into the words a model is applied to.
///
/// The named rules are the published pre-tokenizers of the byte-level
/// encodings: `r50k`/`p50k`/`gpt2`, `cl100k_base`, `o200k_base`, `Llama3`,
/// `Qwen2`/`Qwen3`, `DeepSeek` and `Gemma`. They are linear scanners rather
/// than regular expressions because the patterns lean on lookahead and
/// possessive quantifiers.
pub(all) enum Split {
  /// The whole text is one word.
  Whole
  /// `'(?:[sdmt]|ll|ve|re)| ?\p{L}++| ?\p{N}++| ?[^\s\p{L}\p{N}]++|\s++$|\s+(?!\S)|\s`
  Gpt2
  /// `'(?i:[sdmt]|ll|ve|re)|[^\r\n\p{L}\p{N}]?+\p{L}++|\p{N}{1,3}+| ?[^\s\p{L}\p{N}]++[\r\n]*+|\s++$|\s*[\r\n]|\s+(?!\S)|\s`
  Cl100k
  /// The `o200k_base` rule, separating runs of capitals from lower-case letters.
  O200k
  /// Llama-3 pre-tokenizer: case-insensitive contractions and 1-3 digit runs.
  Llama3
  /// Qwen2 / Qwen2.5 / Qwen3 pre-tokenizer: single-digit splitting with contractions.
  Qwen2
  /// Qwen3 alias matching single-digit splitting with contractions.
  Qwen3
  /// DeepSeek pre-tokenizer: single-digit splitting isolating punctuation and CJK runs.
  DeepSeek
  /// Gemma pre-tokenizer: SentencePiece metaspace word-break splitting.
  Gemma
  /// Runs of non-whitespace; the whitespace between them is dropped.
  Whitespace
  /// A word starts at every U+2581, the marker that whitespace becomes during normalization.
  Metaspace
  /// Byte-level splitting with optional leading space flag.
  ByteLevel(Bool)
  /// Isolate punctuation characters as standalone pieces.
  Punctuation
  /// Digits on their own, either one by one or as runs.
  Digits(Digits)
  /// BERT pre-tokenizer: drops whitespace and isolates punctuation as single pieces.
  Bert
  /// The rules applied one after another.
  Sequence(Array[Split])
}

///|
/// Whether digits are cut one at a time or as a run.
pub(all) struct Digits {
  individual : Bool
}

///|
/// Digits cut one at a time, which is what the GPT-2 family does.
pub let digits_individual : Digits = { individual: true, }

///|
/// Digits kept in a run, so a number costs one token until it meets a merge.
pub let digits_run : Digits = { individual: false, }

///|
/// Appends the words of `text` under `rule` to `out`.
fn split_into(rule : Split, text : StringView, out : Array[StringView]) -> Unit {
  let len = text.length()
  match rule {
    Whole => out.push(text)
    Cl100k | Llama3 => {
      let mut i = 0
      while i < len {
        let e = cl100k_end(text, i, len)
        out.push(text.exact_view(start=i, end=e))
        i = e
      }
    }
    Qwen2 | Qwen3 | DeepSeek => {
      let mid : Array[StringView] = []
      split_into(Cl100k, text, mid)
      for piece in mid {
        split_into(Digits(digits_individual), piece, out)
      }
    }
    O200k => {
      let mut i = 0
      while i < len {
        let e = o200k_end(text, i, len)
        out.push(text.exact_view(start=i, end=e))
        i = e
      }
    }
    Gpt2 | ByteLevel(_) => {
      let mut i = 0
      while i < len {
        let e = gpt2_end(text, i, len)
        out.push(text.exact_view(start=i, end=e))
        i = e
      }
    }
    Whitespace => {
      let mut i = 0
      while i < len {
        if is_space(char_at(text, i)) {
          i = step(text, i)
          continue
        }
        let e = run_end(text, i, len, fn(c) { !is_space(c) })
        out.push(text.exact_view(start=i, end=e))
        i = e
      }
    }
    Metaspace | Gemma => {
      let mut i = 0
      let mut start = 0
      let mut started = false
      while i < len {
        if char_at(text, i).to_int() == 0x2581 {
          if started {
            out.push(text.exact_view(start~, end=i))
          }
          start = i
          started = true
        }
        i = step(text, i)
      }
      if i > start {
        out.push(text.exact_view(start~, end=i))
      }
    }
    Punctuation => {
      let mut i = 0
      while i < len {
        let c = char_at(text, i)
        if is_bert_punct(c) {
          let e = step(text, i)
          out.push(text.exact_view(start=i, end=e))
          i = e
        } else {
          let e = run_end(text, i, len, fn(ch) { !is_bert_punct(ch) })
          out.push(text.exact_view(start=i, end=e))
          i = e
        }
      }
    }
    Digits(d) => {
      let mut i = 0
      while i < len {
        let e = if is_number(char_at(text, i)) {
          if d.individual {
            step(text, i)
          } else {
            run_end(text, i, len, is_number)
          }
        } else {
          run_end(text, i, len, fn(c) { !is_number(c) })
        }
        out.push(text.exact_view(start=i, end=e))
        i = e
      }
    }
    Bert => {
      let mut i = 0
      while i < len {
        let c = char_at(text, i)
        if is_space(c) {
          i = step(text, i)
        } else if is_bert_punct(c) {
          let e = step(text, i)
          out.push(text.exact_view(start=i, end=e))
          i = e
        } else {
          let e = run_end(text, i, len, fn(ch) {
            !is_space(ch) && !is_bert_punct(ch)
          })
          out.push(text.exact_view(start=i, end=e))
          i = e
        }
      }
    }
    Sequence(rules) => {
      let mut current : Array[StringView] = [text]
      for rule in rules {
        let next : Array[StringView] = []
        for piece in current {
          split_into(rule, piece, next)
        }
        current = next
      }
      for piece in current {
        out.push(piece)
      }
    }
  }
}

///|
/// The words of `text`, in order.
pub fn Split::pieces(self : Split, text : StringView) -> Array[StringView] {
  let out : Array[StringView] = []
  split_into(self, text, out)
  out
}

///|
/// The words of `text` paired with their exact UTF-16 offset span `[start, end)`.
pub fn Split::spans(
  self : Split,
  text : StringView,
) -> Array[(StringView, Int32, Int32)] {
  let parts = self.pieces(text)
  let out : Array[(StringView, Int32, Int32)] = []
  let mut cursor = 0
  for part in parts {
    let plen = part.length()
    if plen == 0 {
      continue
    }
    // Locate exact occurrence at or after cursor (handles Whitespace/Bert skipping spaces).
    let mut found = cursor
    while found + plen <= text.length() {
      let mut matched = true
      for k = 0; k < plen; k = k + 1 {
        if text.at(found + k).to_int() != part.at(k).to_int() {
          matched = false
          break
        }
      }
      if matched {
        break
      }
      found += 1
    }
    if found + plen <= text.length() {
      out.push((part, found, found + plen))
      cursor = found + plen
    } else {
      out.push((part, cursor, cursor + plen))
      cursor += plen
    }
  }
  out
}
