// Copyright 2026 Leo Cheng
// SPDX-License-Identifier: Apache-2.0

///|
/// Deterministic SplitMix64 counter PRNG returning a uniform Double in `[0, 1)`.
fn next_u01(state : Ref[UInt64]) -> Double {
  state.val = state.val + 0x9E3779B97F4A7C15UL
  let mut z = state.val
  z = (z ^ (z >> 30)) * 0xBF58476D1CE4E5B9UL
  z = (z ^ (z >> 27)) * 0x94D049BB133111EBUL
  ((z ^ (z >> 31)) >> 11).to_double() / 9007199254740992.0
}

///|
/// Collapse consecutive `unk_id` occurrences into a single unknown token.
fn fuse_unk_ids(ids : Array[Int32], unk_id : Int32) -> Array[Int32] {
  if unk_id < 0 {
    return ids
  }
  let fused : Array[Int32] = []
  for id in ids {
    if id != unk_id || fused.is_empty() || fused[fused.length() - 1] != unk_id {
      fused.push(id)
    }
  }
  fused
}

///|
/// Run lowest-rank pair merges over `initial` IDs using `merges` / `results`.
///
/// When `dropout > 0.0`, each eligible adjacent pair at each step is skipped
/// independently with probability `dropout` (Provilkov et al., ACL 2020
/// *BPE-Dropout*). When `dropout <= 0.0`, the result is strictly identical to
/// deterministic optimal BPE merging.
fn merge_token_ids(
  initial : Array[Int32],
  merges : Map[Int32, Map[Int32, Int32]],
  results : Array[Int32],
  seed : UInt64,
  dropout : Double,
) -> Array[Int32] {
  let rng = Ref(seed + 0x9E3779B97F4A7C15UL)
  let mut ids = initial
  while ids.length() > 1 {
    let mut best = -1
    let mut best_rank = -1
    for i = 0; i + 1 < ids.length(); i = i + 1 {
      let rank = match merges.get(ids[i]) {
        Some(inner) => inner.get(ids[i + 1])
        None => None
      }
      match rank {
        Some(rank) =>
          if best_rank < 0 || rank < best_rank {
            if dropout > 0.0 && next_u01(rng) < dropout {
              continue
            }
            best_rank = rank
            best = i
          }
        None => ()
      }
    }
    if best < 0 {
      break
    }
    let joined = results[best_rank]
    let left = ids[best]
    let right = ids[best + 1]
    let next : Array[Int32] = []
    let mut i = 0
    while i < ids.length() {
      if i + 1 < ids.length() && ids[i] == left && ids[i + 1] == right {
        next.push(joined)
        i = i + 2
      } else {
        next.push(ids[i])
        i = i + 1
      }
    }
    ids = next
  }
  ids
}

///|
/// Run lowest-rank byte-span merges with optional *BPE-Dropout* inside the
/// merge loop.
fn merge_bytes_with_dropout(
  ranks : @vocab.Ranks,
  bytes : Bytes,
  seed : UInt64,
  dropout : Double,
) -> Array[Int32] raise @refused.Refused {
  let rng = Ref(seed + 0x9E3779B97F4A7C15UL)
  let n = bytes.length()
  let starts : Array[Int32] = []
  let pair : Array[Int32] = []
  for i = 0; i < n; i = i + 1 {
    starts.push(i)
    let r = if i + 1 < n {
      match ranks.get(bytes[i:i + 2]) {
        Some(v) => v
        None => -1
      }
    } else {
      -1
    }
    pair.push(r)
  }
  starts.push(n)
  pair.push(-1)
  let mut count = n + 1
  while count > 2 {
    let mut best = -1
    let mut at = -1
    for k = 0; k < count - 1; k = k + 1 {
      let rank = pair[k]
      if rank >= 0 && (best < 0 || rank < best) {
        if dropout > 0.0 && next_u01(rng) < dropout {
          continue
        }
        best = rank
        at = k
      }
    }
    if at < 0 {
      break
    }
    ignore(starts.remove(at + 1))
    ignore(pair.remove(at + 1))
    count = count - 1
    if at > 0 {
      pair[at - 1] = match ranks.get(bytes[starts[at - 1]:starts[at + 1]]) {
        Some(v) => v
        None => -1
      }
    }
    if at <= count - 3 {
      pair[at] = match ranks.get(bytes[starts[at]:starts[at + 2]]) {
        Some(v) => v
        None => -1
      }
    } else {
      pair[at] = -1
    }
  }
  let ids : Array[Int32] = []
  for k = 0; k < count - 1; k = k + 1 {
    match ranks.get(bytes[starts[k]:starts[k + 1]]) {
      Some(id) => ids.push(id)
      None => raise @refused.Malformed("a span has no token", starts[k])
    }
  }
  ids
}

///|
/// Return `true` when every byte in `bytes` is 7-bit ASCII (`< 0x80`).
fn is_all_ascii(bytes : Bytes) -> Bool {
  for i = 0; i < bytes.length(); i = i + 1 {
    if bytes[i].to_int() >= 0x80 {
      return false
    }
  }
  true
}
