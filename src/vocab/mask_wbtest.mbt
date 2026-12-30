// Copyright 2026 Leo Cheng
// SPDX-License-Identifier: Apache-2.0

///|
test "TokenBitset basic ops and word-packed bitwise math" {
  let a = TokenBitset::new(130)
  let b = TokenBitset::new(130)
  assert_eq(a.word_count(), 3)
  a.set(0)
  a.set(63)
  a.set(64)
  a.set(129)
  assert_true(a[0])
  assert_true(a[63])
  assert_true(a[64])
  assert_true(a[129])
  assert_false(a[62])
  assert_eq(a.popcount(), 4)
  b.set(63)
  b.set(100)
  let u = a.copy()
  u.or_inplace(b)
  assert_eq(u.popcount(), 5)
  assert_true(u[100])
  let inter = a.copy()
  inter.and_inplace(b)
  assert_eq(inter.popcount(), 1)
  assert_true(inter[63])
  inter.clear()
  assert_eq(inter.popcount(), 0)
}

///|
test "MaskCompiler matches brute-force FSM scan bit-for-bit" {
  let entries : Array[(Int32, Bytes)] = [
    (0, b"{"),
    (1, b"}"),
    (2, b"\"name\""),
    (3, b"\"age\""),
    (4, b":"),
    (5, b"123"),
    (6, b"45"),
    (7, b" "),
    (8, b"abc"),
    (9, b"\"a"),
    (10, b"true"),
    (11, b"false"),
  ]
  let trie = VocabTrie::from_entries(entries, vocab_size=12)
  let compiler = MaskCompiler::new(trie)
  // State 0: expect '{', ' ', or '"'; State 1: inside string/key, allow letters or '"'; State 2: digits/':'.
  let next_byte = fn(st : Int32, byte : Byte) -> Int32? {
    let b = byte.to_int()
    match st {
      0 =>
        if b == '{'.to_int() {
          Some(2)
        } else if b == ' '.to_int() {
          Some(0)
        } else if b == '"'.to_int() {
          Some(1)
        } else {
          None
        }
      1 =>
        if b >= 'a'.to_int() && b <= 'z'.to_int() {
          Some(1)
        } else if b == '"'.to_int() {
          Some(2)
        } else {
          None
        }
      2 =>
        if b == ':'.to_int() ||
          (b >= '0'.to_int() && b <= '9'.to_int()) ||
          b == '}'.to_int() {
          Some(2)
        } else {
          None
        }
      _ => None
    }
  }
  for st = 0; st < 3; st = st + 1 {
    let fast = compiler.compile_mask(st, next_byte)
    let ref_mask = trie.reference_fsm_mask(st, next_byte)
    assert_true(fast.equal(ref_mask))
  }
  assert_eq(compiler.cached_states(), 3)
}

///|
test "AdaptiveTokenMask residual dynamic state filtering" {
  let entries : Array[(Int32, Bytes)] = [(0, b"a"), (1, b"ab"), (2, b"b")]
  let trie = VocabTrie::from_entries(entries, vocab_size=3)
  let compiler = MaskCompiler::new(trie)
  let next_byte = fn(st : Int32, byte : Byte) -> Int32? {
    let b = byte.to_int()
    match (st, b) {
      (0, 97) => Some(1) // 'a' -> 1
      (1, 98) => Some(2) // 'b' -> 2 (dynamic)
      (0, 98) => Some(2) // 'b' -> 2 (dynamic)
      _ => None
    }
  }
  let mask = compiler.compile_state(0, next_byte, dynamic_state=fn(s) { s == 2 })
  assert_true(mask.accepted()[0])
  assert_false(mask.accepted()[1])
  assert_eq(mask.residual().length(), 2)
  let out = TokenBitset::new(3)
  mask.materialize_into(out, fn(s) { s == 2 })
  assert_eq(out.popcount(), 3)
}
