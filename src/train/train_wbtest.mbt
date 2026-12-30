// Copyright 2026 Leo Cheng
// SPDX-License-Identifier: Apache-2.0

///|
test "BpeTrainer trains deterministic WordBpe within vocab budget" {
  let corpus : Array[StringView] = [
    "low low low low lower lower newest newest newest", "widest widest widest new new low",
  ]
  let trainer = BpeTrainer::new(vocab_size=30, min_frequency=2)
  let model = trainer.train(corpus)
  assert_true(model.length() <= 30)
  let ids = model.encode("lowest")
  assert_true(ids.length() > 0)
  assert_eq(model.decode(ids[:]), "lowest")
}

///|
test "WordPieceTrainer trains deterministic WordPiece model" {
  let corpus : Array[StringView] = [
    "play playing played player", "work working worked worker",
  ]
  let trainer = WordPieceTrainer::new(vocab_size=40, min_frequency=2)
  let wp = trainer.train(corpus)
  let ids = wp.encode("playing")
  assert_true(ids.length() > 0)
}

///|
test "UnigramTrainer EM pruning builds valid Unigram model" {
  let corpus : Array[StringView] = [
    "aaaa bbbb abab", "aaaa cccc abab", "bbbb cccc",
  ]
  let trainer = UnigramTrainer::new(vocab_size=16, shrinking_factor=0.75)
  let u = trainer.train(corpus, em_iters=2)
  assert_true(u.length() <= 16)
  let ids = u.encode("abab")
  assert_true(ids.length() > 0)
  assert_eq(u.decode(ids[:]), "abab")
}
