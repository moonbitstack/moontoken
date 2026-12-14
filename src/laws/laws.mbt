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
