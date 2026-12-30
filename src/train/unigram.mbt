// Copyright 2026 Leo Cheng
// SPDX-License-Identifier: Apache-2.0

///|
/// Deterministic in-memory SentencePiece-style `Unigram` trainer using
/// Expectation-Maximization (EM) log-probability estimation and iterative
/// likelihood-loss pruning.
pub struct UnigramTrainer {
  vocab_size : Int32
  shrinking_factor : Double
  max_piece_length : Int32
  unk_token : String
  special_tokens : Array[String]
}

///|
/// Create a `UnigramTrainer` targeting `vocab_size` pieces.
pub fn UnigramTrainer::new(
  vocab_size~ : Int32 = 1024,
  shrinking_factor~ : Double = 0.75,
  max_piece_length~ : Int32 = 16,
  unk_token~ : String = "<unk>",
  special_tokens~ : Array[String] = ["<unk>"],
) -> UnigramTrainer {
  { vocab_size, shrinking_factor, max_piece_length, unk_token, special_tokens, }
}

///|
/// Train a `Unigram` model over `corpus` via EM re-estimation and pruning.
pub fn UnigramTrainer::train(
  self : UnigramTrainer,
  corpus : Array[StringView],
  em_iters~ : Int32 = 3,
) -> @piece.Unigram raise @refused.Refused {
  let counts : Map[String, Double] = Map([])
  let single_chars : Map[String, Bool] = Map([])
  let docs : Array[String] = []
  for d in corpus {
    if d.is_empty() {
      continue
    }
    let s = d.to_owned()
    docs.push(s)
    let chars = s[:].to_array()
    for i = 0; i < chars.length(); i = i + 1 {
      let ch_s = chars[i].to_string()
      single_chars.set(ch_s, true)
      let buf = StringBuilder()
      let max_j = if i + self.max_piece_length < chars.length() {
        i + self.max_piece_length
      } else {
        chars.length()
      }
      for j = i; j < max_j; j = j + 1 {
        buf.write_char(chars[j])
        let sub = buf.to_string()
        counts.set(sub, counts.get(sub).unwrap_or(0.0) + 1.0)
      }
    }
  }
  // Initialize candidate pieces with log-relative frequencies.
  let mut total = 0.0
  for _, c in counts {
    total += c
  }
  if total <= 0.0 {
    total = 1.0
  }
  let mut scores : Map[String, Double] = Map([])
  for tok, c in counts {
    scores.set(tok, @math.ln(c / total))
  }
  // Ensure required room for special tokens.
  let target_normal = if self.vocab_size > self.special_tokens.length() {
    self.vocab_size - self.special_tokens.length()
  } else {
    1
  }
  let shrink = if self.shrinking_factor <= 0.1 || self.shrinking_factor >= 0.99 {
    0.75
  } else {
    self.shrinking_factor
  }
  while true {
    // EM update: accumulate expected counts via best Viterbi parse per doc.
    let exp_counts : Map[String, Double] = Map([])
    let mut sum_exp = 0.0
    for _iter = 0; _iter < em_iters; _iter = _iter + 1 {
      exp_counts.clear()
      sum_exp = 0.0
      for doc in docs {
        let chars = doc[:].to_array()
        let n = chars.length()
        let dp : Array[Double] = Array::make(n + 1, -1.0e30)
        let back : Array[Int32] = Array::make(n + 1, 0)
        dp[0] = 0.0
        for i = 0; i < n; i = i + 1 {
          if dp[i] < -1.0e20 {
            continue
          }
          let buf = StringBuilder()
          let max_j = if i + self.max_piece_length < n {
            i + self.max_piece_length
          } else {
            n
          }
          for j = i; j < max_j; j = j + 1 {
            buf.write_char(chars[j])
            let sub = buf.to_string()
            match scores.get(sub) {
              Some(sc) => {
                let cand = dp[i] + sc
                if cand > dp[j + 1] {
                  dp[j + 1] = cand
                  back[j + 1] = i
                }
              }
              None => ()
            }
          }
        }
        let mut cur = n
        while cur > 0 {
          let prev = back[cur]
          let buf = StringBuilder()
          for k = prev; k < cur; k = k + 1 {
            buf.write_char(chars[k])
          }
          let piece = buf.to_string()
          exp_counts.set(piece, exp_counts.get(piece).unwrap_or(0.0) + 1.0)
          sum_exp += 1.0
          cur = prev
        }
      }
      if sum_exp <= 0.0 {
        break
      }
      let next_scores : Map[String, Double] = Map([])
      for tok, sc in scores {
        match exp_counts.get(tok) {
          Some(c) => next_scores.set(tok, @math.ln(c / sum_exp))
          None =>
            if single_chars.contains(tok) {
              next_scores.set(tok, sc - 1.0)
            }
        }
      }
      scores = next_scores
    }
    if scores.length() <= target_normal {
      break
    }
    // Prune multi-char pieces with the lowest estimated probability.
    let multi : Array[(String, Double)] = []
    for tok, sc in scores {
      if !single_chars.contains(tok) {
        multi.push((tok, sc))
      }
    }
    if multi.is_empty() {
      break
    }
    multi.sort_by(fn(a, b) {
      if a.1 < b.1 {
        -1
      } else if a.1 > b.1 {
        1
      } else {
        a.0.compare(b.0)
      }
    })
    let keep = (scores.length().to_double() * shrink).to_int()
    let desired = if keep < target_normal { target_normal } else { keep }
    let drop_n = scores.length() - desired
    let limit = if drop_n < multi.length() { drop_n } else { multi.length() }
    for i = 0; i < limit; i = i + 1 {
      scores.remove(multi[i].0)
    }
  }
  let items : Array[@piece.Piece] = []
  let added : Map[String, Bool] = Map([])
  let mut unk_id = 0
  for sp in self.special_tokens {
    if !added.contains(sp) {
      added.set(sp, true)
      if sp == self.unk_token {
        unk_id = items.length()
      }
      items.push({
        text: @utf8.encode(sp[:]),
        score: 0.0F,
        kind: if sp == self.unk_token {
          @piece.Unknown
        } else {
          @piece.Control
        },
      })
    }
  }
  if !added.contains(self.unk_token) {
    unk_id = items.length()
    added.set(self.unk_token, true)
    items.push({
      text: @utf8.encode(self.unk_token[:]),
      score: 0.0F,
      kind: @piece.Unknown,
    })
  }
  let sorted_toks : Array[(String, Double)] = []
  for tok, sc in scores {
    if !added.contains(tok) {
      sorted_toks.push((tok, sc))
    }
  }
  sorted_toks.sort_by(fn(a, b) {
    if a.1 > b.1 {
      -1
    } else if a.1 < b.1 {
      1
    } else {
      a.0.compare(b.0)
    }
  })
  for pair in sorted_toks {
    items.push({
      text: @utf8.encode(pair.0[:]),
      score: Float::from_double(pair.1),
      kind: @piece.Normal,
    })
  }
  let pieces = @piece.Pieces::new(items~, unk_id~, byte_fallback=false)
  @piece.Unigram::new(pieces~, normalizer=@normalizer.Normalizer::identity())
}
