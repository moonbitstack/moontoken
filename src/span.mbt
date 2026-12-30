// Copyright 2026 Leo Cheng
// SPDX-License-Identifier: Apache-2.0

///|
/// Token ID paired with its monotonic UTF-8 byte offset span `[start, end)` in the source string.
#derive(Eq, @debug.Debug)
pub(all) struct TokenSpan {
  id : Int32
  start : Int32
  end : Int32
  text : String
}

///|
/// Encode `text` and return monotonic non-overlapping UTF-8 byte spans `[start, end)` clamped to `text`.
pub fn Tokenizer::encode_spans(
  self : Tokenizer,
  text : StringView,
  special? : @special.Policy,
) -> Array[TokenSpan] raise Refused {
  let src_bytes = @utf8.encode(text)
  let src_len = src_bytes.length()
  let ids = self.encode(text, special?)
  let out : Array[TokenSpan] = []
  let mut cursor = 0
  for id in ids {
    let raw = match self.token_bytes(id) {
      Some(bs) => bs
      None => b""
    }
    let len = raw.length()
    let start = if cursor > src_len { src_len } else { cursor }
    let end_raw = start + len
    let end = if end_raw > src_len { src_len } else { end_raw }
    out.push({ id, start, end, text: @utf8.decode_lossy(raw[:]), })
    cursor = end
  }
  out
}

///|
/// Return the index of the token span containing UTF-8 byte offset `byte_pos`.
pub fn char_to_token(spans : Array[TokenSpan], byte_pos : Int32) -> Int32? {
  for i = 0; i < spans.length(); i = i + 1 {
    if byte_pos >= spans[i].start && byte_pos < spans[i].end {
      return Some(i)
    }
  }
  None
}

///|
/// Return the `(start, end)` UTF-8 byte range covered by token index `idx`.
pub fn token_to_chars(spans : Array[TokenSpan], idx : Int32) -> (Int32, Int32)? {
  if idx < 0 || idx >= spans.length() {
    None
  } else {
    Some((spans[idx].start, spans[idx].end))
  }
}

///|
/// Deterministic seeded subword-regularized encoding (true BPE-Dropout / Unigram FFBS).
pub fn Tokenizer::encode_sample(
  self : Tokenizer,
  text : StringView,
  seed~ : UInt64 = 42UL,
  dropout~ : Double = 0.1,
  special? : @special.Policy,
) -> Array[Int32] raise Refused {
  if dropout <= 0.0 {
    return self.encode(text, special?)
  }
  let policy = match special {
    Some(p) => p
    None => self.policy
  }
  if !policy.recognizes() || self.specials.length() == 0 {
    return self.model.encode_sample(text, seed, dropout)
  }
  let out : Array[Int32] = []
  let mut at = 0
  let mut seg = 0UL
  while at < text.length() {
    let hit = match self.specials.find(text, at) {
      Some(hit) => hit
      None => break
    }
    if hit.start > at {
      let head = text.exact_view(start=at, end=hit.start)
      let seg_seed = seed ^ (seg * 0x9E3779B97F4A7C15UL)
      for id in self.model.encode_sample(head, seg_seed, dropout) {
        out.push(id)
      }
      seg += 1UL
    }
    if !policy.allows(hit.text[:]) {
      raise @refused.Disallowed(hit.text, hit.start)
    }
    out.push(hit.id)
    at = hit.start + hit.text.length()
  }
  if at < text.length() {
    let tail = text.exact_view(start=at, end=text.length())
    let seg_seed = seed ^ (seg * 0x9E3779B97F4A7C15UL)
    for id in self.model.encode_sample(tail, seg_seed, dropout) {
      out.push(id)
    }
  }
  out
}

///|
/// Prompt-boundary *Token Healing*: encode `text` and backtrack up to `backtrack`
/// trailing tokens into `tail_prefix` bytes for prefix-constrained continuation.
pub fn Tokenizer::encode_healed(
  self : Tokenizer,
  text : StringView,
  backtrack~ : Int32 = 1,
  special? : @special.Policy,
) -> @bpe.HealedPrompt raise Refused {
  let ids = self.encode(text, special?)
  @bpe.heal_prefix(ids, fn(id) { self.token_bytes(id) }, backtrack~)
}
