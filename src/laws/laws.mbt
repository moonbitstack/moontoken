// Copyright 2026 Leo Cheng
// SPDX-License-Identifier: Apache-2.0

///|
/// Advances a WordPiece span start safely within `[0, len]`.
pub fn advance_span(
  start : Int32,
  stop : Int32,
  len : Int32,
) -> Int32 where {
  proof_require: start >= 0 && start < stop && stop <= len,
  proof_ensure: next => next > start && next <= len,
} {
  stop
}

///|
/// Clamps a WordPiece max-chars threshold to at least 1.
pub fn valid_max_chars(
  limit : Int32,
) -> Int32 where {
  proof_ensure: r => r >= 1,
} {
  if limit < 1 {
    1
  } else {
    limit
  }
}

///|
/// Maps an out-of-range or negative token ID to `unk_id` within `[0, vocab_len)`.
pub fn safe_token_id(
  id : Int32,
  unk_id : Int32,
  vocab_len : Int32,
) -> Int32 where {
  proof_require: vocab_len > 0 && unk_id >= 0 && unk_id < vocab_len,
  proof_ensure: r => r >= 0 && r < vocab_len,
} {
  if id >= 0 && id < vocab_len {
    id
  } else {
    unk_id
  }
}

///|
/// Proves `StreamDecoder` pending incomplete UTF-8 byte count never exceeds 3.
pub fn stream_pending_bound(
  pending : Int32,
  seq_need : Int32,
) -> Int32 where {
  proof_require: pending >= 0 &&
  seq_need >= 1 &&
  seq_need <= 4 &&
  pending < seq_need,
  proof_ensure: r => r >= 0 && r <= 3,
} {
  pending
}

///|
/// Proves clamped `TokenSpan` end stays within `[start, text_len]`.
pub fn span_monotonic(
  cursor : Int32,
  tok_len : Int32,
  text_len : Int32,
) -> Int32 where {
  proof_require: cursor >= 0 &&
  cursor <= text_len &&
  tok_len >= 0 &&
  text_len >= 0,
  proof_ensure: stop => stop >= cursor && stop <= text_len,
} {
  if cursor + tok_len > text_len {
    text_len
  } else {
    cursor + tok_len
  }
}

///|
/// Proves `TokenBitset` 64-bit word index `id >> 6` is strictly in-bounds.
pub fn bitset_word_index_safe(
  id : Int32,
  vocab_size : Int32,
) -> Int32 where {
  proof_require: vocab_size > 0 && id >= 0 && id < vocab_size,
  proof_ensure: w => w >= 0 && w < (vocab_size + 63) / 64,
} {
  id / 64
}

///|
/// Proves `TokenBitset` bit offset `id % 64` is strictly inside `[0, 63]`.
pub fn bitset_bit_pos_bound(
  id : Int32,
) -> Int32 where {
  proof_require: id >= 0,
  proof_ensure: b => b >= 0 && b <= 63,
} {
  id % 64
}

///|
/// Proves Unigram Viterbi lattice step strictly advances without exceeding `size`.
pub fn lattice_strictly_increasing(
  pos : Int32,
  step : Int32,
  size : Int32,
) -> Int32 where {
  proof_require: pos >= 0 && pos < size && step >= 1 && pos + step <= size,
  proof_ensure: next => next > pos && next <= size,
} {
  pos + step
}

///|
/// Proves `encode_batch` truncation output length stays within `[0, max_len]`.
pub fn trunc_len_bound(
  seq_len : Int32,
  max_len : Int32,
) -> Int32 where {
  proof_require: seq_len >= 0 && max_len >= 0,
  proof_ensure: out => out >= 0 && out <= max_len && out <= seq_len,
} {
  if seq_len > max_len {
    max_len
  } else {
    seq_len
  }
}

///|
/// Proves Token Healing backtrack split index stays strictly within `[0, n]`.
pub fn heal_backtrack_bound(
  n : Int32,
  backtrack : Int32,
) -> Int32 where {
  proof_require: n >= 0 && backtrack >= 0,
  proof_ensure: split_at => split_at >= 0 && split_at <= n,
} {
  if backtrack > n {
    0
  } else {
    n - backtrack
  }
}
