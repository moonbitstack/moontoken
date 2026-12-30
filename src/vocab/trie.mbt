// Copyright 2026 Leo Cheng
// SPDX-License-Identifier: Apache-2.0

///|
/// Compact 64-bit word-packed bitset over token IDs `[0, vocab_size)`.
///
/// Bitwise union, intersection, and clear operate 64 tokens per word with zero
/// heap allocations after construction.
pub struct TokenBitset {
  words : FixedArray[UInt64]
  vocab_size : Int32
}

///|
/// Allocate an empty `TokenBitset` covering `vocab_size` token IDs.
pub fn TokenBitset::new(vocab_size : Int32) -> TokenBitset {
  let cap = if vocab_size <= 0 { 0 } else { (vocab_size + 63) >> 6 }
  { words: FixedArray::make(cap, 0UL), vocab_size, }
}

///|
/// Return the number of token slots this bitset covers.
pub fn TokenBitset::length(self : TokenBitset) -> Int32 {
  self.vocab_size
}

///|
/// Return the number of 64-bit words backing this bitset.
pub fn TokenBitset::word_count(self : TokenBitset) -> Int32 {
  self.words.length()
}

///|
/// Set token `id` to allowed. Out-of-range IDs are ignored.
pub fn TokenBitset::set(self : TokenBitset, id : Int32) -> Unit {
  if id >= 0 && id < self.vocab_size {
    let w = id >> 6
    let b = id & 63
    self.words[w] = self.words[w] | (1UL << b)
  }
}

///|
/// Test whether token `id` is allowed.
#alias("_[_]")
pub fn TokenBitset::test_bit(self : TokenBitset, id : Int32) -> Bool {
  if id < 0 || id >= self.vocab_size {
    return false
  }
  let w = id >> 6
  let b = id & 63
  (self.words[w] & (1UL << b)) != 0UL
}

///|
/// Clear all bits in place with zero allocations.
pub fn TokenBitset::clear(self : TokenBitset) -> Unit {
  for i = 0; i < self.words.length(); i = i + 1 {
    self.words[i] = 0UL
  }
}

///|
/// Compute `self = self | other` in place over the shared word prefix.
pub fn TokenBitset::or_inplace(self : TokenBitset, other : TokenBitset) -> Unit {
  let n = if self.words.length() < other.words.length() {
    self.words.length()
  } else {
    other.words.length()
  }
  for i = 0; i < n; i = i + 1 {
    self.words[i] = self.words[i] | other.words[i]
  }
}

///|
/// Compute `self = self & other` in place over the shared word prefix.
pub fn TokenBitset::and_inplace(
  self : TokenBitset,
  other : TokenBitset,
) -> Unit {
  let n = if self.words.length() < other.words.length() {
    self.words.length()
  } else {
    other.words.length()
  }
  for i = 0; i < n; i = i + 1 {
    self.words[i] = self.words[i] & other.words[i]
  }
  for i = n; i < self.words.length(); i = i + 1 {
    self.words[i] = 0UL
  }
}

///|
/// Return a deep copy of this bitset.
pub fn TokenBitset::copy(self : TokenBitset) -> TokenBitset {
  let out = FixedArray::make(self.words.length(), 0UL)
  for i = 0; i < self.words.length(); i = i + 1 {
    out[i] = self.words[i]
  }
  { words: out, vocab_size: self.vocab_size, }
}

///|
/// Count how many bits are set across the entire bitset.
pub fn TokenBitset::popcount(self : TokenBitset) -> Int32 {
  let mut total = 0
  for i = 0; i < self.words.length(); i = i + 1 {
    let mut x = self.words[i]
    while x != 0UL {
      x = x & (x - 1UL)
      total += 1
    }
  }
  total
}

///|
/// Compare two bitsets for exact bit-by-bit equality.
pub fn TokenBitset::equal(self : TokenBitset, other : TokenBitset) -> Bool {
  if self.vocab_size != other.vocab_size ||
    self.words.length() != other.words.length() {
    return false
  }
  for i = 0; i < self.words.length(); i = i + 1 {
    if self.words[i] != other.words[i] {
      return false
    }
  }
  true
}

///|
/// Flat byte-level prefix trie indexing a vocabulary for fast constrained-decoding token masks.
pub struct VocabTrie {
  children : Array[Map[Byte, Int32]]
  tokens_at : Array[Array[Int32]]
  vocab_size : Int32
  token_bytes_table : Array[Bytes]
}

///|
/// Build a `VocabTrie` from `(token_id, byte_sequence)` pairs.
pub fn VocabTrie::from_entries(
  entries : Array[(Int32, Bytes)],
  vocab_size~ : Int32,
) -> VocabTrie {
  let children : Array[Map[Byte, Int32]] = [Map([])]
  let tokens_at : Array[Array[Int32]] = [[]]
  let table : Array[Bytes] = Array::make(
    if vocab_size > 0 {
      vocab_size
    } else {
      0
    },
    b"",
  )
  for item in entries {
    let (id, bs) = item
    if id >= 0 && id < vocab_size {
      table[id] = bs
    }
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
  { children, tokens_at, vocab_size, token_bytes_table: table, }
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
/// Populate a packed `TokenBitset` marking every token whose first byte is in `allowed_first_bytes`.
pub fn VocabTrie::allowed_bitset(
  self : VocabTrie,
  allowed_first_bytes : Array[Byte],
) -> TokenBitset {
  let mask = TokenBitset::new(self.vocab_size)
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
          mask.set(id)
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
