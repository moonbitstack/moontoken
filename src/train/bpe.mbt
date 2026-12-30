// Copyright 2026 Leo Cheng
// SPDX-License-Identifier: Apache-2.0

///|
/// Deterministic in-memory trainer for `WordBpe` vocabularies.
pub struct BpeTrainer {
  vocab_size : Int32
  min_frequency : Int32
  special_tokens : Array[String]
  unk_token : String
}

///|
/// Create a `BpeTrainer` targeting `vocab_size` tokens.
pub fn BpeTrainer::new(
  vocab_size~ : Int32 = 1024,
  min_frequency~ : Int32 = 2,
  special_tokens~ : Array[String] = ["<unk>"],
  unk_token~ : String = "<unk>",
) -> BpeTrainer {
  { vocab_size, min_frequency, special_tokens, unk_token, }
}

///|
/// Train a `WordBpe` model on `corpus` using greedy most-frequent pair merging.
pub fn BpeTrainer::train(
  self : BpeTrainer,
  corpus : Array[StringView],
  split~ : @split.Split = @split.Whitespace,
) -> @bpe.WordBpe raise @refused.Refused {
  let vocab : Array[(String, Int32)] = []
  let seen : Map[String, Int32] = Map([])
  let add_tok = fn(tok : String) -> Int32 {
    match seen.get(tok) {
      Some(id) => id
      None => {
        let id = vocab.length()
        seen.set(tok, id)
        vocab.push((tok, id))
        id
      }
    }
  }
  for sp in self.special_tokens {
    ignore(add_tok(sp))
  }
  // Collect word frequencies and seed initial characters.
  let word_counts : Map[String, Int32] = Map([])
  for doc in corpus {
    for w in split.pieces(doc) {
      if w.is_empty() {
        continue
      }
      let key = w.to_owned()
      word_counts.set(key, word_counts.get(key).unwrap_or(0) + 1)
      for c in key {
        ignore(add_tok(c.to_string()))
      }
    }
  }
  let words : Array[(Array[String], Int32)] = []
  for w, cnt in word_counts {
    let syms : Array[String] = []
    for c in w {
      syms.push(c.to_string())
    }
    words.push((syms, cnt))
  }
  let merges : Array[(String, String)] = []
  while vocab.length() < self.vocab_size {
    let pair_counts : Map[String, (String, String, Int32)] = Map([])
    for entry in words {
      let (syms, cnt) = entry
      for i = 0; i + 1 < syms.length(); i = i + 1 {
        let key = syms[i] + "\u{0}" + syms[i + 1]
        match pair_counts.get(key) {
          Some((a, b, prev)) => pair_counts.set(key, (a, b, prev + cnt))
          None => pair_counts.set(key, (syms[i], syms[i + 1], cnt))
        }
      }
    }
    let mut best_a = ""
    let mut best_b = ""
    let mut best_cnt = 0
    for _, triple in pair_counts {
      let (a, b, cnt) = triple
      if cnt > best_cnt ||
        (cnt == best_cnt && (a < best_a || (a == best_a && b < best_b))) {
        best_a = a
        best_b = b
        best_cnt = cnt
      }
    }
    if best_cnt < self.min_frequency || best_a.is_empty() {
      break
    }
    let merged_tok = best_a + best_b
    ignore(add_tok(merged_tok))
    merges.push((best_a, best_b))
    for w_idx = 0; w_idx < words.length(); w_idx = w_idx + 1 {
      let (syms, cnt) = words[w_idx]
      let next : Array[String] = []
      let mut i = 0
      while i < syms.length() {
        if i + 1 < syms.length() && syms[i] == best_a && syms[i + 1] == best_b {
          next.push(merged_tok)
          i += 2
        } else {
          next.push(syms[i])
          i += 1
        }
      }
      words[w_idx] = (next, cnt)
    }
  }
  let unk_id = seen.get(self.unk_token).unwrap_or(-1)
  @bpe.WordBpe::new(
    vocab~,
    merges~,
    options={ unk_id, byte_fallback: false, ignore_merges: false, },
    decoding=@bpe.Plain,
    split~,
  )
}

///|
/// Deterministic in-memory trainer for BERT-style `WordPiece` vocabularies.
pub struct WordPieceTrainer {
  vocab_size : Int32
  min_frequency : Int32
  continuing_subword_prefix : String
  unk_token : String
  special_tokens : Array[String]
}

///|
/// Create a `WordPieceTrainer` targeting `vocab_size` tokens.
pub fn WordPieceTrainer::new(
  vocab_size~ : Int32 = 1024,
  min_frequency~ : Int32 = 2,
  continuing_subword_prefix~ : String = "##",
  unk_token~ : String = "[UNK]",
  special_tokens~ : Array[String] = ["[UNK]"],
) -> WordPieceTrainer {
  {
    vocab_size,
    min_frequency,
    continuing_subword_prefix,
    unk_token,
    special_tokens,
  }
}

///|
/// Train a `WordPiece` model on `corpus`.
pub fn WordPieceTrainer::train(
  self : WordPieceTrainer,
  corpus : Array[StringView],
  split~ : @split.Split = @split.Bert,
) -> @wordpiece.WordPiece raise @refused.Refused {
  let vocab : Map[String, Int32] = Map([])
  let mut next_id = 0
  let add_tok = fn(tok : String) -> Unit {
    if !vocab.contains(tok) {
      vocab.set(tok, next_id)
      next_id += 1
    }
  }
  for sp in self.special_tokens {
    add_tok(sp)
  }
  if !vocab.contains(self.unk_token) {
    add_tok(self.unk_token)
  }
  let word_counts : Map[String, Int32] = Map([])
  for doc in corpus {
    for w in split.pieces(doc) {
      if w.is_empty() {
        continue
      }
      let key = w.to_owned()
      word_counts.set(key, word_counts.get(key).unwrap_or(0) + 1)
      let mut idx = 0
      for c in key {
        if idx == 0 {
          add_tok(c.to_string())
        } else {
          add_tok(self.continuing_subword_prefix + c.to_string())
        }
        idx += 1
      }
    }
  }
  let words : Array[(Array[String], Int32)] = []
  for w, cnt in word_counts {
    let syms : Array[String] = []
    let mut idx = 0
    for c in w {
      if idx == 0 {
        syms.push(c.to_string())
      } else {
        syms.push(self.continuing_subword_prefix + c.to_string())
      }
      idx += 1
    }
    words.push((syms, cnt))
  }
  while vocab.length() < self.vocab_size {
    let sym_counts : Map[String, Int32] = Map([])
    let pair_counts : Map[String, (String, String, Int32)] = Map([])
    for entry in words {
      let (syms, cnt) = entry
      for i = 0; i < syms.length(); i = i + 1 {
        sym_counts.set(syms[i], sym_counts.get(syms[i]).unwrap_or(0) + cnt)
        if i + 1 < syms.length() {
          let key = syms[i] + "\u{0}" + syms[i + 1]
          match pair_counts.get(key) {
            Some((a, b, prev)) => pair_counts.set(key, (a, b, prev + cnt))
            None => pair_counts.set(key, (syms[i], syms[i + 1], cnt))
          }
        }
      }
    }
    let mut best_a = ""
    let mut best_b = ""
    let mut best_score = -1.0
    for _, triple in pair_counts {
      let (a, b, cnt) = triple
      if cnt < self.min_frequency {
        continue
      }
      let ca = sym_counts.get(a).unwrap_or(1).to_double()
      let cb = sym_counts.get(b).unwrap_or(1).to_double()
      let sc = cnt.to_double() / (ca * cb)
      if sc > best_score ||
        (sc == best_score && (a < best_a || (a == best_a && b < best_b))) {
        best_score = sc
        best_a = a
        best_b = b
      }
    }
    if best_a.is_empty() {
      break
    }
    let strip_b = if best_b.has_prefix(self.continuing_subword_prefix[:]) {
      best_b
      .exact_view(
        start=self.continuing_subword_prefix.length(),
        end=best_b.length(),
      )
      .to_owned()
    } else {
      best_b
    }
    let joined = best_a + strip_b
    add_tok(joined)
    for w_idx = 0; w_idx < words.length(); w_idx = w_idx + 1 {
      let (syms, cnt) = words[w_idx]
      let next : Array[String] = []
      let mut i = 0
      while i < syms.length() {
        if i + 1 < syms.length() && syms[i] == best_a && syms[i + 1] == best_b {
          next.push(joined)
          i += 2
        } else {
          next.push(syms[i])
          i += 1
        }
      }
      words[w_idx] = (next, cnt)
    }
  }
  @wordpiece.WordPiece::new(
    vocab~,
    unk_token=self.unk_token,
    continuing_subword_prefix=self.continuing_subword_prefix,
    split~,
  )
}
