// Copyright 2026 Leo Cheng
// SPDX-License-Identifier: Apache-2.0

///|
/// How a token's spelling turns back into text.
#derive(Eq)
pub(all) enum Decoding {
  /// The spelling is the byte-level alphabet, so every character stands for one byte.
  Alphabet
  /// The spelling uses U+2581 where the text had a space.
  Marker
  /// The spelling is the text.
  Plain
}

///|
pub extend Decoding with Eq::{equal, not_equal}

///|
/// A model that merges neighbouring tokens in the order a list of rules gives.
pub struct WordBpe {
  vocab : Map[String, Int32]
  text_of : Map[Int32, String]
  chars : Map[Char, Int32]
  merges : Map[Int32, Map[Int32, Int32]]
  results : Array[Int32]
  unk_id : Int32
  byte_ids : Array[Int32]
  byte_fallback : Bool
  fuse_unk : Bool
  ignore_merges : Bool
  decoding : Decoding
  normalizer : @normalizer.Normalizer
  split : @split.Split
  alphabet : Array[Char]
  reverse : Map[Int32, Int32]
}

///|
/// Settings of a word-level byte-pair model.
pub(all) struct WordOptions {
  /// The id of the token that stands in for a character the vocabulary lacks.
  unk_id : Int32
  /// Whether a character the vocabulary lacks is spelled out as bytes.
  byte_fallback : Bool
  /// Whether a token chooses the whole word over the merges that would cut it.
  ignore_merges : Bool
}

///|
/// Default word-level BPE options.
pub let word_options : WordOptions = {
  unk_id: -1,
  byte_fallback: false,
  ignore_merges: false,
}

///|
/// The byte-level GPT-2 alphabet mapping each byte to a printable character.
pub fn byte_alphabet() -> Array[Char] {
  let alphabet : Array[Char] = Array::make(256, ' ')
  let mut extra = 0
  for b = 0; b < 256; b = b + 1 {
    if (b >= 0x21 && b <= 0x7E) || (b >= 0xA1 && b <= 0xAC) || b >= 0xAE {
      alphabet[b] = b.unsafe_to_char()
    }
  }
  for b = 0; b < 256; b = b + 1 {
    if !((b >= 0x21 && b <= 0x7E) || (b >= 0xA1 && b <= 0xAC) || b >= 0xAE) {
      alphabet[b] = (256 + extra).unsafe_to_char()
      extra = extra + 1
    }
  }
  alphabet
}

///|
/// Builds a model from a vocabulary and the merges between its tokens.
pub fn WordBpe::new(
  vocab~ : Array[(String, Int32)],
  merges~ : Array[(String, String)],
  options~ : WordOptions = word_options,
  decoding~ : Decoding = Plain,
  normalizer~ : @normalizer.Normalizer = @normalizer.Normalizer::identity(),
  split~ : @split.Split = @split.Whole,
) -> WordBpe raise @refused.Refused {
  let by_text : Map[String, Int32] = Map([])
  let text_of : Map[Int32, String] = Map([])
  let chars : Map[Char, Int32] = Map([])
  let mut size = 0
  for entry in vocab {
    let (text, id) = entry
    if text.is_empty() {
      raise @refused.Malformed("a token is empty", 0)
    }
    by_text.set(text, id)
    text_of.set(id, text)
    let single = text[:].to_array()
    if single.length() == 1 && !chars.contains(single[0]) {
      chars.set(single[0], id)
    }
    if id + 1 > size {
      size = id + 1
    }
  }
  let rules : Map[Int32, Map[Int32, Int32]] = Map([])
  let results : Array[Int32] = []
  for i = 0; i < merges.length(); i = i + 1 {
    let (left, right) = merges[i]
    let left_id = match by_text.get(left) {
      Some(id) => id
      None =>
        raise @refused.Absent("a merge names a token the vocabulary lacks")
    }
    let right_id = match by_text.get(right) {
      Some(id) => id
      None =>
        raise @refused.Absent("a merge names a token the vocabulary lacks")
    }
    let joined = match by_text.get(left + right) {
      Some(id) => id
      None =>
        raise @refused.Absent("a merge names a result the vocabulary lacks")
    }
    let inner = match rules.get(left_id) {
      Some(inner) => inner
      None => {
        let inner : Map[Int32, Int32] = Map([])
        rules.set(left_id, inner)
        inner
      }
    }
    inner.set(right_id, results.length())
    results.push(joined)
  }
  let byte_ids : Array[Int32] = Array::make(256, -1)
  if options.byte_fallback {
    let hex = "0123456789ABCDEF"
    for b = 0; b < 256; b = b + 1 {
      let text = "<0x" +
        hex[(b >> 4) & 15].to_string() +
        hex[b & 15].to_string() +
        ">"
      match by_text.get(text) {
        Some(id) => byte_ids[b] = id
        None =>
          raise @refused.Absent(
            "a byte token is missing while byte fallback is on",
          )
      }
    }
  }
  let alphabet = byte_alphabet()
  let reverse : Map[Int32, Int32] = Map([])
  for b = 0; b < 256; b = b + 1 {
    reverse.set(alphabet[b].to_int(), b)
  }
  {
    vocab: by_text,
    text_of,
    chars,
    merges: rules,
    results,
    unk_id: options.unk_id,
    byte_ids,
    byte_fallback: options.byte_fallback,
    fuse_unk: true,
    ignore_merges: options.ignore_merges,
    decoding,
    normalizer,
    split,
    alphabet,
    reverse,
  }
}

///|
/// How many tokens the vocabulary has.
pub fn WordBpe::length(self : WordBpe) -> Int32 {
  self.vocab.length()
}

///|
/// The spelling of one token.
pub fn WordBpe::token_bytes(self : WordBpe, id : Int32) -> Bytes? {
  match self.text_of.get(id) {
    Some(text) => Some(@utf8.encode(text))
    None => None
  }
}

///|
fn WordBpe::word_ids(
  self : WordBpe,
  word : Bytes,
) -> Array[Int32] raise @refused.Refused {
  let ids : Array[Int32] = []
  if self.decoding == Alphabet {
    for i = 0; i < word.length(); i = i + 1 {
      let b = word[i].to_int() & 0xFF
      match self.chars.get(self.alphabet[b]) {
        Some(id) => ids.push(id)
        None => ids.push(self.id_for_byte(b))
      }
    }
  } else {
    let text = @utf8.decode_lossy(word[:])
    for c in text {
      match self.chars.get(c) {
        Some(id) => ids.push(id)
        None =>
          if self.byte_fallback {
            for byte in @utf8.encode(c.to_string())[:] {
              ids.push(self.id_for_byte(byte.to_int() & 0xFF))
            }
          } else {
            ids.push(self.unknown())
          }
      }
    }
  }
  ids
}

///|
fn WordBpe::id_for_byte(
  self : WordBpe,
  b : Int32,
) -> Int32 raise @refused.Refused {
  if self.byte_fallback {
    let id = self.byte_ids[b]
    if id >= 0 {
      return id
    }
  }
  self.unknown()
}

///|
fn WordBpe::unknown(self : WordBpe) -> Int32 raise @refused.Refused {
  if self.unk_id < 0 {
    raise @refused.Absent(
      "a character has no token and the model has no unknown",
    )
  }
  self.unk_id
}

///|
fn WordBpe::merged(
  self : WordBpe,
  word : Bytes,
  seed : UInt64,
  dropout : Double,
) -> Array[Int32] raise @refused.Refused {
  if self.ignore_merges && dropout <= 0.0 {
    match self.vocab.get(@utf8.decode_lossy(word[:])) {
      Some(id) => return [id]
      None => ()
    }
  }
  let raw = self.word_ids(word)
  let ids = merge_token_ids(raw, self.merges, self.results, seed, dropout)
  if self.fuse_unk {
    fuse_unk_ids(ids, self.unk_id)
  } else {
    ids
  }
}

///|
/// The tokens of `text`.
pub fn WordBpe::encode(
  self : WordBpe,
  text : StringView,
) -> Array[Int32] raise @refused.Refused {
  let out : Array[Int32] = []
  for word in self.split.pieces(self.normalizer.apply(text)) {
    for id in self.merged(@utf8.encode(word), 0UL, 0.0) {
      out.push(id)
    }
  }
  out
}

///|
/// Deterministic *BPE-Dropout* encoding inside the merge loop.
/// With `dropout <= 0.0`, matches `encode(text)`.
pub fn WordBpe::encode_dropout(
  self : WordBpe,
  text : StringView,
  seed~ : UInt64 = 42UL,
  dropout~ : Double = 0.1,
) -> Array[Int32] raise @refused.Refused {
  if dropout <= 0.0 {
    return self.encode(text)
  }
  let out : Array[Int32] = []
  let mut idx = 0UL
  for word in self.split.pieces(self.normalizer.apply(text)) {
    let word_seed = seed ^ (idx * 0x9E3779B97F4A7C15UL)
    for id in self.merged(@utf8.encode(word), word_seed, dropout) {
      out.push(id)
    }
    idx += 1UL
  }
  out
}

///|
/// The tokens of one word, without cutting it first.
pub fn WordBpe::encode_word(
  self : WordBpe,
  word : StringView,
) -> Array[Int32] raise @refused.Refused {
  self.merged(@utf8.encode(word), 0UL, 0.0)
}

///|
/// The bytes a list of tokens stands for.
pub fn WordBpe::decode_bytes(
  self : WordBpe,
  ids : ArrayView[Int32],
) -> Bytes raise @refused.Refused {
  let out : Array[Byte] = []
  for id in ids {
    match self.text_of.get(id) {
      Some(text) =>
        match self.decoding {
          Alphabet =>
            for c in text {
              match self.reverse.get(c.to_int()) {
                Some(b) => out.push(b.to_byte())
                None =>
                  for byte in @utf8.encode(c.to_string())[:] {
                    out.push(byte)
                  }
              }
            }
          Marker =>
            for c in text {
              if c.to_int() == 0x2581 {
                out.push(b' ')
              } else {
                for byte in @utf8.encode(c.to_string())[:] {
                  out.push(byte)
                }
              }
            }
          Plain =>
            for byte in @utf8.encode(text)[:] {
              out.push(byte)
            }
        }
      None => raise @refused.Missing(id)
    }
  }
  Bytes::from_array(out)
}

///|
/// The text a list of tokens stands for.
pub fn WordBpe::decode(
  self : WordBpe,
  ids : ArrayView[Int32],
) -> String raise @refused.Refused {
  @utf8.decode_lossy(self.decode_bytes(ids)[:])
}

///|
/// How many tokens the vocabulary has.
pub fn WordBpe::size(self : WordBpe) -> Int32 {
  self.vocab.length()
}
