// Copyright 2026 Leo Cheng
// SPDX-License-Identifier: Apache-2.0

///|
/// Result of prompt-boundary *Token Healing* (`heal_prefix`).
///
/// The last `backtrack` tokens of the encoded prompt are rolled back into
/// `tail_prefix` bytes so the first generated token can be constrained to start
/// with `tail_prefix` via `VocabTrie::prefix_walk`.
pub(all) struct HealedPrompt {
  committed : Array[Int32]
  tail_prefix : Bytes
  backtrack : Int32
}

///|
/// Backtrack up to `backtrack` trailing tokens from `ids`, collecting their
/// decoded bytes into `tail_prefix`.
pub fn heal_prefix(
  ids : Array[Int32],
  token_bytes : (Int32) -> Bytes?,
  backtrack~ : Int32 = 1,
) -> HealedPrompt {
  let n = ids.length()
  let take = if backtrack <= 0 {
    0
  } else if backtrack > n {
    n
  } else {
    backtrack
  }
  let split_at = n - take
  let committed : Array[Int32] = Array::makei(split_at, fn(i) { ids[i] })
  let tail : Array[Byte] = []
  for i = split_at; i < n; i = i + 1 {
    match token_bytes(ids[i]) {
      Some(bs) =>
        for j = 0; j < bs.length(); j = j + 1 {
          tail.push(bs[j])
        }
      None => ()
    }
  }
  { committed, tail_prefix: Bytes::from_array(tail), backtrack: take, }
}
