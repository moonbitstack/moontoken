// Copyright 2026 Leo Cheng
// SPDX-License-Identifier: Apache-2.0

///|
/// Settings that change the work rather than the result.
pub(all) struct Options {
  /// Remember the tokens of the words already seen.
  cache : Bool
  /// Maximum number of words remembered before clearing the cache.
  cache_limit : Int32
}

///|
/// Default ByteBpe options: cache on, bounded at 16384 words.
pub let options : Options = { cache: true, cache_limit: 1 << 14, }

///|
/// A byte-level byte-pair encoder with ASCII fast path, bounded `@moonstl` LRU
/// cache, and optional BPE-Dropout.
pub struct ByteBpe {
  ranks : @vocab.Ranks
  split : @split.Split
  cache : @stlfn.Memoized[String, Array[Int32]]?
  options : Options
}

///|
/// Builds an encoder over a table of ranks.
pub fn ByteBpe::new(
  ranks~ : @vocab.Ranks,
  split~ : @split.Split,
  options~ : Options = options,
) -> ByteBpe raise @refused.Refused {
  let missing = ranks.missing_bytes()
  if !missing.is_empty() {
    raise @refused.Malformed("a single byte has no token", missing[0])
  }
  let cache = if options.cache && options.cache_limit > 0 {
    let compute = fn(w : String) -> Array[Int32] {
      let bs = @utf8.encode(w)
      merge_bytes_with_dropout(ranks, bs, 0UL, 0.0) catch {
        _ => []
      }
    }
    Some(
      @stlfn.Memoized::new_lru(capacity=options.cache_limit, compute) catch {
        _ => raise @refused.Malformed("invalid cache limit", 0)
      },
    )
  } else {
    None
  }
  { ranks, split, cache, options, }
}

///|
/// Hit, miss, capacity, and occupancy stats for the bounded LRU word cache.
pub fn ByteBpe::cache_stats(self : ByteBpe) -> @stlfn.MemoStats? {
  match self.cache {
    Some(lru) => Some(lru.stats())
    None => None
  }
}

///|
fn ByteBpe::word_into(
  self : ByteBpe,
  word : StringView,
  ids : Array[Int32],
) -> Unit raise @refused.Refused {
  if word.is_empty() {
    return
  }
  let bytes = @utf8.encode(word)
  match self.ranks.get(bytes[:]) {
    Some(id) => {
      ids.push(id)
      return
    }
    None => ()
  }
  let merged = match self.cache {
    Some(lru) => {
      let cached = lru.call(word.to_owned())
      if cached.is_empty() {
        merge_bytes_with_dropout(self.ranks, bytes, 0UL, 0.0)
      } else {
        cached
      }
    }
    None =>
      if is_all_ascii(bytes) && bytes.length() == 1 {
        match self.ranks.get(bytes[:]) {
          Some(id) => [id]
          None => merge_bytes_with_dropout(self.ranks, bytes, 0UL, 0.0)
        }
      } else {
        merge_bytes_with_dropout(self.ranks, bytes, 0UL, 0.0)
      }
  }
  for id in merged {
    ids.push(id)
  }
}

///|
/// The tokens of `text`.
pub fn ByteBpe::encode(
  self : ByteBpe,
  text : StringView,
) -> Array[Int32] raise @refused.Refused {
  let ids : Array[Int32] = []
  for word in self.split.pieces(text) {
    self.word_into(word, ids)
  }
  ids
}

///|
/// Deterministic *BPE-Dropout* encoding inside the merge loop.
/// With `dropout <= 0.0`, matches `encode(text)`.
pub fn ByteBpe::encode_dropout(
  self : ByteBpe,
  text : StringView,
  seed~ : UInt64 = 42UL,
  dropout~ : Double = 0.1,
) -> Array[Int32] raise @refused.Refused {
  if dropout <= 0.0 {
    return self.encode(text)
  }
  let ids : Array[Int32] = []
  let mut idx = 0UL
  for word in self.split.pieces(text) {
    if word.is_empty() {
      continue
    }
    let bytes = @utf8.encode(word)
    let word_seed = seed ^ (idx * 0x9E3779B97F4A7C15UL)
    for id in merge_bytes_with_dropout(self.ranks, bytes, word_seed, dropout) {
      ids.push(id)
    }
    idx += 1UL
  }
  ids
}

///|
/// The tokens of one word, without cutting it first.
pub fn ByteBpe::encode_word(
  self : ByteBpe,
  word : StringView,
) -> Array[Int32] raise @refused.Refused {
  let ids : Array[Int32] = []
  self.word_into(word, ids)
  ids
}

///|
/// How many tokens the vocabulary has.
pub fn ByteBpe::length(self : ByteBpe) -> Int32 {
  self.ranks.length()
}

///|
/// The bytes one token stands for.
pub fn ByteBpe::token_bytes(self : ByteBpe, id : Int32) -> Bytes? {
  self.ranks.token(id)
}

///|
/// The bytes a list of tokens stands for.
pub fn ByteBpe::decode_bytes(
  self : ByteBpe,
  ids : ArrayView[Int32],
) -> Bytes raise @refused.Refused {
  let out : Array[Byte] = []
  for id in ids {
    match self.ranks.token(id) {
      Some(bytes) =>
        for i = 0; i < bytes.length(); i = i + 1 {
          out.push(bytes[i])
        }
      None => raise @refused.Missing(id)
    }
  }
  Bytes::from_array(out)
}

///|
/// The text a list of tokens stands for, with U+FFFD standing in for invalid UTF-8.
pub fn ByteBpe::decode(
  self : ByteBpe,
  ids : ArrayView[Int32],
) -> String raise @refused.Refused {
  @utf8.decode_lossy(self.decode_bytes(ids)[:])
}
