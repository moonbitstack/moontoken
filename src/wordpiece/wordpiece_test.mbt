///|
test "WordPiece greedy longest match and unknown fallback" {
  let vocab : Map[String, Int32] = {
    "[UNK]": 0,
    "hello": 1,
    "world": 2,
    "un": 3,
    "##able": 4,
    "!": 5,
  }
  let wp = @wordpiece.WordPiece::new(vocab~)
  let ids = wp.encode("hello unable world!")
  assert_eq(ids, [1, 3, 4, 2, 5])
  assert_eq(wp.decode(ids), "hello unable world !")
  // Unknown character collapses the whole word to [UNK]
  assert_eq(wp.encode("hello xyz"), [1, 0])
  // Exceeding max_input_chars_per_word collapses to [UNK]
  let short_wp = @wordpiece.WordPiece::new(vocab~, max_input_chars_per_word=4)
  assert_eq(short_wp.encode("hello"), [0])
}
