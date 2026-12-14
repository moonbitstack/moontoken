// Copyright 2026 Leo Cheng
// SPDX-License-Identifier: Apache-2.0

///|
/// Greedy longest-match-first subword tokenizer matching HuggingFace `WordPiece`.
pub struct WordPiece {
  vocab : Map[String, Int32]
  id_to_token : Array[String]
  unk_token : String
  unk_id : Int32
  continuing_subword_prefix : String
  max_input_chars_per_word : Int32
  split : @split.Split
  normalizer : @normalizer.Normalizer
  cleanup : Bool
}

///|
fn is_low_surrogate(text : StringView, i : Int32) -> Bool {
  if i <= 0 || i >= text.length() {
    return false
  }
  let code = text.at(i).to_int()
  code >= 0xDC00 && code <= 0xDFFF
}

///|
fn scalar_count(text : StringView) -> Int32 {
  let mut count = 0
  let mut i = 0
  let len = text.length()
  while i < len {
    let code = text.at(i).to_int()
    if code >= 0xD800 && code <= 0xDBFF && i + 1 < len {
      let next = text.at(i + 1).to_int()
      if next >= 0xDC00 && next <= 0xDFFF {
        i = i + 2
        count = count + 1
        continue
      }
    }
    i = i + 1
    count = count + 1
  }
  count
}

///|
/// Build a `WordPiece` model from a token-to-ID map and `unk_token`.
pub fn WordPiece::new(
  vocab~ : Map[String, Int32],
  unk_token~ : String = "[UNK]",
  continuing_subword_prefix~ : String = "##",
  max_input_chars_per_word~ : Int32 = 100,
  split~ : @split.Split = @split.Bert,
  normalizer~ : @normalizer.Normalizer = @normalizer.Normalizer::identity(),
  cleanup~ : Bool = true,
) -> WordPiece raise @refused.Refused {
  if max_input_chars_per_word <= 0 {
    raise @refused.Malformed(
      "max_input_chars_per_word must be positive", max_input_chars_per_word,
    )
  }
  let unk_id = match vocab.get(unk_token) {
    Some(id) => id
    None => raise @refused.Absent("unk_token \{unk_token} not in vocab")
  }
  let mut max_id : Int32 = -1
  for _, id in vocab {
    if id < 0 {
      raise @refused.Malformed("negative token id", id)
    }
    if id > max_id {
      max_id = id
    }
  }
  let id_to_token = Array::make(max_id + 1, "")
  for tok, id in vocab {
    id_to_token[id] = tok
  }
  {
    vocab,
    id_to_token,
    unk_token,
    unk_id,
    continuing_subword_prefix,
    max_input_chars_per_word,
    split,
    normalizer,
    cleanup,
  }
}

///|
/// Tokenize a single pre-tokenized word using greedy longest-match-first lookup.
pub fn WordPiece::encode_word(
  self : WordPiece,
  word : StringView,
) -> Array[Int32] {
  let len = word.length()
  if len == 0 {
    return []
  }
  if scalar_count(word) > self.max_input_chars_per_word {
    return [self.unk_id]
  }
  let out : Array[Int32] = []
  let mut start = 0
  while start < len {
    let mut end = len
    let mut matched : Int32? = None
    while start < end {
      if is_low_surrogate(word, end) {
        end = end - 1
        continue
      }
      let slice = word.exact_view(start~, end~).to_owned()
      let candidate = if start > 0 {
        self.continuing_subword_prefix + slice
      } else {
        slice
      }
      match self.vocab.get(candidate) {
        Some(id) => {
          matched = Some(id)
          break
        }
        None => end = end - 1
      }
    }
    match matched {
      Some(id) => {
        out.push(id)
        start = end
      }
      None => return [self.unk_id]
    }
  }
  out
}

///|
/// Normalize, pre-tokenize, and encode `text` into WordPiece token IDs.
pub fn WordPiece::encode(
  self : WordPiece,
  text : StringView,
) -> Array[Int32] raise @refused.Refused {
  let normalized = self.normalizer.apply(text)
  let pieces = self.split.pieces(normalized)
  let out : Array[Int32] = []
  for piece in pieces {
    for id in self.encode_word(piece) {
      out.push(id)
    }
  }
  out
}

///|
/// Return the UTF-8 bytes of token `id` when present in `vocab`.
pub fn WordPiece::token_bytes(self : WordPiece, id : Int32) -> Bytes? {
  if id < 0 || id >= self.id_to_token.length() {
    return None
  }
  let tok = self.id_to_token[id]
  if tok == "" && !self.vocab.contains("") {
    None
  } else {
    Some(@utf8.encode(tok))
  }
}

///|
/// Number of vocabulary slots.
pub fn WordPiece::length(self : WordPiece) -> Int32 {
  self.id_to_token.length()
}

///|
/// Decode WordPiece token IDs back to text, joining continuing subwords.
pub fn WordPiece::decode(
  self : WordPiece,
  ids : ArrayView[Int32],
) -> String raise @refused.Refused {
  let sb = StringBuilder()
  let prefix = self.continuing_subword_prefix
  let prefix_len = prefix.length()
  let mut first = true
  for id in ids {
    if id < 0 || id >= self.id_to_token.length() {
      raise @refused.Missing(id)
    }
    let tok = self.id_to_token[id]
    if tok == "" && !self.vocab.contains("") {
      raise @refused.Missing(id)
    }
    if prefix_len > 0 && tok.has_prefix(prefix) {
      sb.write_string(tok[prefix_len:].to_owned())
    } else {
      if !first {
        sb.write_char(' ')
      }
      sb.write_string(tok)
    }
    first = false
  }
  let raw = sb.to_string()
  if !self.cleanup {
    return raw
  }
  raw
  .replace_all(old=" .", new=".")
  .replace_all(old=" ?", new="?")
  .replace_all(old=" !", new="!")
  .replace_all(old=" ,", new=",")
  .replace_all(old=" ' ", new="'")
  .replace_all(old=" n't", new="n't")
  .replace_all(old=" 'm", new="'m")
  .replace_all(old=" do not", new=" don't")
  .replace_all(old=" 's", new="'s")
  .replace_all(old=" 've", new="'ve")
  .replace_all(old=" 're", new="'re")
}

///|
/// Decode WordPiece token IDs as UTF-8 bytes.
pub fn WordPiece::decode_bytes(
  self : WordPiece,
  ids : ArrayView[Int32],
) -> Bytes raise @refused.Refused {
  @utf8.encode(self.decode(ids))
}
