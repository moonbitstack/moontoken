// Copyright 2026 Leo Cheng
// SPDX-License-Identifier: Apache-2.0

///|
test "TK04/TK06/TK14/TK15 StreamDecoder, VocabTrie, encode_batch, and of_gguf_meta" {
  // TK06 VocabTrie prefix mask matches brute-force scan
  let entries : Array[(Int32, Bytes)] = [
    (0, b"apple"),
    (1, b"apricot"),
    (2, b"banana"),
    (3, b"cherry"),
    (4, b"avocado"),
  ]
  let trie = @vocab.VocabTrie::from_entries(entries, vocab_size=5)
  assert_eq(trie.exact(b"apple"[:]), [0])
  let walked : Array[Int32] = []
  trie.prefix_walk(b"ap"[:], fn(id) { walked.push(id) })
  walked.sort()
  assert_eq(walked, [0, 1])
  let mask = trie.allowed_prefix_mask([b'a', b'c'])
  assert_eq(mask, [true, true, false, true, true])
  // TK14 StreamDecoder buffers multi-byte UTF-8 Emoji across single-byte tokens without U+FFFD
  let pairs : Array[(Bytes, Int32)] = []
  for b = 0; b < 256; b = b + 1 {
    pairs.push((Bytes::make(1, b.to_byte()), b))
  }
  pairs.push((b"hi", 256))
  let ranks = @vocab.Ranks::from_pairs(pairs)
  let tok = @moontoken.Tokenizer::byte_bpe(ranks~, split=@split.Whole)
  let sd = @moontoken.StreamDecoder::new(tok)
  // U+1F600 😀 in UTF-8: F0 9F 98 80
  let s1 = sd.push(0xF0)
  let s2 = sd.push(0x9F)
  let s3 = sd.push(0x98)
  assert_eq(s1, "")
  assert_eq(s2, "")
  assert_eq(s3, "")
  assert_eq(sd.pending_len(), 3)
  let s4 = sd.push(0x80)
  assert_eq(sd.pending_len(), 0)
  assert_eq(s4, "😀")
  assert_eq(sd.flush(), "")
  // TK15 encode_batch right and left padding & truncation
  let br = tok.encode_batch(
    ["hi", "abcd"],
    pad_id=99,
    pad_side=@moontoken.Right,
  )
  assert_eq(br.input_ids.length(), 2)
  assert_eq(br.attention_mask[0], [1, 0, 0, 0])
  assert_eq(br.attention_mask[1], [1, 1, 1, 1])
  let bl = tok.encode_batch(
    ["hi", "abcd"],
    max_len=2,
    pad_id=99,
    trunc_side=@moontoken.Left,
    pad_side=@moontoken.Left,
  )
  assert_eq(bl.input_ids[0], [99, 256])
  assert_eq(bl.attention_mask[0], [0, 1])
  assert_eq(bl.input_ids[1], [b'c'.to_int(), b'd'.to_int()])
  // TK04 Tokenizer::of_gguf_meta
  let gt = @moontoken.Tokenizer::of_gguf_meta(
    tokens=["<unk>", "▁hello", "▁world", "h", "e", "l", "o"],
    byte_fallback=false,
  )
  assert_eq(gt.length(), 7)
}
