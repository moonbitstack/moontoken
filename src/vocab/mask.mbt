// Copyright 2026 Leo Cheng
// SPDX-License-Identifier: Apache-2.0

///|
/// Precompiled adaptive token mask for one automaton state (XGrammar-style).
///
/// Splits the vocabulary into:
/// - `accepted`: a packed `TokenBitset` of tokens whose byte sequence is fully
///   accepted starting at this state with zero runtime traversal.
/// - `residual`: a small list of `(token_id, next_state)` pairs for tokens that
///   are valid prefixes or depend on dynamic post-state acceptance.
pub struct AdaptiveTokenMask {
  state : Int32
  accepted : TokenBitset
  residual : Array[(Int32, Int32)]
}

///|
/// Return the automaton state this mask was compiled for.
pub fn AdaptiveTokenMask::state(self : AdaptiveTokenMask) -> Int32 {
  self.state
}

///|
/// Return the precomputed context-independent legal `TokenBitset`.
pub fn AdaptiveTokenMask::accepted(self : AdaptiveTokenMask) -> TokenBitset {
  self.accepted
}

///|
/// Return the residual `(token_id, next_state)` list requiring dynamic checks.
pub fn AdaptiveTokenMask::residual(
  self : AdaptiveTokenMask,
) -> Array[(Int32, Int32)] {
  self.residual
}

///|
/// Write the complete legal token mask for this state into `out`, filtering
/// residual tokens with `is_allowed(next_state)`.
pub fn AdaptiveTokenMask::materialize_into(
  self : AdaptiveTokenMask,
  out : TokenBitset,
  is_allowed : (Int32) -> Bool,
) -> Unit {
  out.clear()
  out.or_inplace(self.accepted)
  for pair in self.residual {
    let (id, next_state) = pair
    if is_allowed(next_state) {
      out.set(id)
    }
  }
}

///|
/// Return a freshly allocated legal `TokenBitset` for this state.
pub fn AdaptiveTokenMask::materialize(
  self : AdaptiveTokenMask,
  is_allowed : (Int32) -> Bool,
) -> TokenBitset {
  let out = self.accepted.copy()
  for pair in self.residual {
    let (id, next_state) = pair
    if is_allowed(next_state) {
      out.set(id)
    }
  }
  out
}

///|
/// Offline adaptive vocabulary bitset compiler over a `VocabTrie`.
///
/// Given a byte-level finite state machine transition closure
/// `next_byte(state, byte) -> Int32?`, `MaskCompiler` compiles each state once
/// into an `AdaptiveTokenMask` so runtime generation only performs O(1) bitset
/// OR operations instead of rescanning the full vocabulary.
pub struct MaskCompiler {
  trie : VocabTrie
  masks : Map[Int32, AdaptiveTokenMask]
}

///|
/// Create a `MaskCompiler` backed by `trie`.
pub fn MaskCompiler::new(trie : VocabTrie) -> MaskCompiler {
  { trie, masks: Map([]), }
}

///|
/// Compile (or fetch from cache) the `AdaptiveTokenMask` for `state` under
/// `next_byte`.
///
/// Tokens with empty byte spellings are skipped. A token `t` is placed into
/// `accepted` when every byte of `t` has a defined transition from `state`
/// leading to a destination state. If `dynamic_state` is supplied and returns
/// `true` for a destination state, the token is also recorded in `residual` so
/// pushdown/context-dependent acceptance can be resolved at decode time.
pub fn MaskCompiler::compile_state(
  self : MaskCompiler,
  state : Int32,
  next_byte : (Int32, Byte) -> Int32?,
  dynamic_state? : (Int32) -> Bool,
) -> AdaptiveTokenMask {
  match self.masks.get(state) {
    Some(cached) => return cached
    None => ()
  }
  let accepted = TokenBitset::new(self.trie.vocab_size)
  let residual : Array[(Int32, Int32)] = []
  let stack : Array[(Int32, Int32)] = [(0, state)]
  while !stack.is_empty() {
    match stack.pop() {
      Some((node, cur_state)) => {
        if node != 0 {
          let is_dyn = match dynamic_state {
            Some(pred) => pred(cur_state)
            None => false
          }
          for id in self.trie.tokens_at[node] {
            if is_dyn {
              residual.push((id, cur_state))
            } else {
              accepted.set(id)
            }
          }
        }
        for b, child in self.trie.children[node] {
          match next_byte(cur_state, b) {
            Some(dst) => stack.push((child, dst))
            None => ()
          }
        }
      }
      None => break
    }
  }
  let mask : AdaptiveTokenMask = { state, accepted, residual, }
  self.masks.set(state, mask)
  mask
}

///|
/// Directly compute the exact legal `TokenBitset` for `state` without caching.
pub fn MaskCompiler::compile_mask(
  self : MaskCompiler,
  state : Int32,
  next_byte : (Int32, Byte) -> Int32?,
) -> TokenBitset {
  self.compile_state(state, next_byte).accepted
}

///|
/// Brute-force reference mask computation that tests every token independently
/// against `next_byte`. Used for differential verification against
/// `MaskCompiler::compile_mask`.
pub fn VocabTrie::reference_fsm_mask(
  self : VocabTrie,
  state : Int32,
  next_byte : (Int32, Byte) -> Int32?,
) -> TokenBitset {
  let out = TokenBitset::new(self.vocab_size)
  for id = 0; id < self.vocab_size; id = id + 1 {
    let bs = self.token_bytes_table[id]
    if bs.length() == 0 {
      continue
    }
    let mut cur = state
    let mut ok = true
    for i = 0; i < bs.length(); i = i + 1 {
      match next_byte(cur, bs[i]) {
        Some(dst) => cur = dst
        None => {
          ok = false
          break
        }
      }
    }
    if ok {
      out.set(id)
    }
  }
  out
}

///|
/// Return the number of automaton states currently cached.
pub fn MaskCompiler::cached_states(self : MaskCompiler) -> Int32 {
  self.masks.length()
}

///|
/// Clear all cached compiled state masks.
pub fn MaskCompiler::clear_cache(self : MaskCompiler) -> Unit {
  self.masks.clear()
}
