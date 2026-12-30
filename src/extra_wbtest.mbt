// Copyright 2026 Leo Cheng
// SPDX-License-Identifier: Apache-2.0

///|
test "of_gguf_meta dispatches bert, unigram, and refuses unknown model kind" {
  let bert_tok = Tokenizer::of_gguf_meta(
    tokens=["[UNK]", "[CLS]", "[SEP]", "hello", "world"],
    unk_id=0,
    model_kind="bert",
    bos=Some(1),
    eos=Some(2),
  )
  assert_eq(bert_tok.encode("hello world"), [3, 4])
  let uni_tok = Tokenizer::of_gguf_meta(
    tokens=["<unk>", "h", "e", "l", "o", "he", "llo"],
    scores=[0.0F, -2.0F, -2.0F, -2.0F, -2.0F, -0.5F, -0.5F],
    unk_id=0,
    byte_fallback=false,
    model_kind="unigram",
  )
  assert_eq(uni_tok.encode("hello"), [5, 6])
  let refused = try {
    ignore(Tokenizer::of_gguf_meta(tokens=["a"], model_kind="mystery"))
    false
  } catch {
    @refused.Unsupported(_) => true
    _ => false
  }
  assert_true(refused)
}

///|
test "encode_spans, char_to_token, token_to_chars, and encode_healed" {
  let pairs : Array[(Bytes, Int32)] = []
  for b = 0; b < 256; b = b + 1 {
    pairs.push((Bytes::make(1, b.to_byte()), b))
  }
  pairs.push((b"he", 256))
  pairs.push((b"ll", 257))
  let ranks = @vocab.Ranks::from_pairs(pairs)
  let tok = Tokenizer::byte_bpe(ranks~, split=@split.Whole)
  let spans = tok.encode_spans("hello")
  assert_eq(spans.length(), 3)
  assert_eq(spans[0].start, 0)
  assert_eq(spans[0].end, 2)
  assert_eq(char_to_token(spans, 1), Some(0))
  assert_eq(char_to_token(spans, 4), Some(2))
  assert_eq(token_to_chars(spans, 1), Some((2, 4)))
  // Token Healing backtracks last token 'o' into tail_prefix.
  let healed = tok.encode_healed("hello", backtrack=1)
  assert_eq(healed.committed, [256, 257])
  assert_eq(healed.tail_prefix, b"o")
  assert_eq(healed.backtrack, 1)
  // Zero dropout equals exact encode.
  assert_eq(tok.encode_sample("hello", dropout=0.0), tok.encode("hello"))
  // Real BPE-Dropout with p=1.0 breaks merges down to single bytes.
  assert_eq(tok.encode_sample("hello", seed=7UL, dropout=1.0).length(), 5)
  // Deterministic to_json export.
  let j = tok.to_json()
  assert_true(j.stringify().contains("\"version\":\"1.0\""))
}

///|
test "EncodeConfig merge follows Preset < Config < Flat precedence" {
  let cfg = default_config.merge({
    cache: None,
    cache_limit: Some(512),
    dropout: Some(0.2),
    seed: None,
    max_len: Some(128),
    pad_id: None,
  })
  assert_eq(cfg.cache, Some(true))
  assert_eq(cfg.cache_limit, Some(512))
  assert_eq(cfg.dropout, Some(0.2))
  assert_eq(cfg.seed, Some(42UL))
  assert_eq(cfg.max_len, Some(128))
  let base_merge = @moonknob.Merge::new(Base)
  let kept = EncodeConfig::merge_with(
    default_config,
    {
      cache: Some(false),
      cache_limit: Some(512),
      dropout: None,
      seed: None,
      max_len: Some(64),
      pad_id: None,
    },
    base_merge,
    prefix="tok",
  )
  assert_eq(kept.cache, Some(true))
  assert_eq(kept.cache_limit, Some(1 << 14))
  assert_eq(kept.max_len, Some(64))
  assert_true(base_merge.names().contains("tok.cache_limit"))
}

///|
test "Split::spans returns exact offsets for Whitespace and Qwen3" {
  let ws = @split.Whitespace.spans("  hi   there ")
  assert_eq(ws.length(), 2)
  assert_eq(ws[0].1, 2)
  assert_eq(ws[0].2, 4)
  assert_eq(ws[1].1, 7)
  assert_eq(ws[1].2, 12)
  let q3 = @split.Qwen3.pieces("abc123")
  assert_eq(q3.length(), 4)
}
