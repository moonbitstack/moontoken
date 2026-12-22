// Copyright 2026 Leo Cheng
// SPDX-License-Identifier: Apache-2.0

///|
/// Compact byte-level prefix trie indexing a vocabulary for fast constrained-decoding token masks.
pub struct VocabTrie {
  children : Array[Map[Byte, Int32]]
  tokens_at : Array[Array[Int32]]
  vocab_size : Int32
}

///|
/// Build a `VocabTrie` from `(token_id, byte_sequence)` pairs.
pub fn VocabTrie::from_entries(
  entries : Array[(Int32, Bytes)],
  vocab_size~ : Int32,
) -> VocabTrie {
  let children : Array[Map[Byte, Int32]] = [Map([])]
  let tokens_at : Array[Array[Int32]] = [[]]
  for item in entries {
    let (id, bs) = item
    let mut node = 0
    for i = 0; i < bs.length(); i = i + 1 {
      let b = bs[i]
      let next = match children[node].get(b) {
        Some(child) => child
        None => {
          let child = children.length()
          children.push(Map([]))
          tokens_at.push([])
          children[node].set(b, child)
          child
        }
      }
      node = next
    }
    tokens_at[node].push(id)
  }
  { children, tokens_at, vocab_size, }
}

///|
/// Return the number of trie nodes allocated.
pub fn VocabTrie::node_count(self : VocabTrie) -> Int32 {
  self.children.length()
}

///|
/// Return the token IDs whose byte spelling exactly matches `prefix`.
pub fn VocabTrie::exact(self : VocabTrie, prefix : BytesView) -> Array[Int32] {
  let mut node = 0
  for i = 0; i < prefix.length(); i = i + 1 {
    match self.children[node].get(prefix[i]) {
      Some(child) => node = child
      None => return []
    }
  }
  self.tokens_at[node].copy()
}

///|
/// Populate a boolean mask marking every token whose first byte is in `allowed_first_bytes`.
pub fn VocabTrie::allowed_prefix_mask(
  self : VocabTrie,
  allowed_first_bytes : Array[Byte],
) -> Array[Bool] {
  let mask = Array::make(self.vocab_size, false)
  let stack : Array[Int32] = []
  for b in allowed_first_bytes {
    match self.children[0].get(b) {
      Some(child) => stack.push(child)
      None => ()
    }
  }
  while !stack.is_empty() {
    match stack.pop() {
      Some(node) => {
        for id in self.tokens_at[node] {
          if id >= 0 && id < self.vocab_size {
            mask[id] = true
          }
        }
        for _, child in self.children[node] {
          stack.push(child)
        }
      }
      None => break
    }
  }
  mask
}

///|
/// Walk the trie along `prefix` and invoke `visit` with every token ID matching `prefix` or extending it.
pub fn VocabTrie::prefix_walk(
  self : VocabTrie,
  prefix : BytesView,
  visit : (Int32) -> Unit,
) -> Unit {
  let mut node = 0
  for i = 0; i < prefix.length(); i = i + 1 {
    match self.children[node].get(prefix[i]) {
      Some(child) => node = child
      None => return
    }
  }
  let stack : Array[Int32] = [node]
  while !stack.is_empty() {
    match stack.pop() {
      Some(cur) => {
        for id in self.tokens_at[cur] {
          visit(id)
        }
        for _, child in self.children[cur] {
          stack.push(child)
        }
      }
      None => break
    }
  }
}
