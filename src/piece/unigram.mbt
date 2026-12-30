// Copyright 2026 Leo Cheng
// SPDX-License-Identifier: Apache-2.0

///|
/// A model that segments text by the most likely sequence of pieces.
pub struct Unigram {
  pieces : Pieces
  normalizer : @normalizer.Normalizer
  min_score : Float
}

///|
/// Builds the model over a vocabulary.
pub fn Unigram::new(
  pieces~ : Pieces,
  normalizer~ : @normalizer.Normalizer = @normalizer.Normalizer::identity(),
) -> Unigram {
  let mut min_score = 0.0F
  let mut seen = false
  for id = 0; id < pieces.length(); id = id + 1 {
    let piece = pieces.items[id]
    if piece.kind == Normal {
      if !seen || piece.score < min_score {
        min_score = piece.score
        seen = true
      }
    }
  }
  if !seen {
    min_score = 0.0F
  }
  { pieces, normalizer, min_score, }
}

///|
/// How many pieces the vocabulary has.
pub fn Unigram::length(self : Unigram) -> Int32 {
  self.pieces.length()
}

///|
/// The vocabulary.
pub fn Unigram::pieces(self : Unigram) -> Pieces {
  self.pieces
}

///|
/// The token a piece id stands for.
pub fn Unigram::token_bytes(self : Unigram, id : Int32) -> Bytes? {
  if id < 0 || id >= self.pieces.length() {
    return None
  }
  Some(self.pieces.items[id].text)
}

///|
fn log_add_exp(a : Double, b : Double) -> Double {
  if a < -1.0e20 {
    return b
  }
  if b < -1.0e20 {
    return a
  }
  let hi = if a > b { a } else { b }
  let lo = if a > b { b } else { a }
  let diff = lo - hi
  if diff < -50.0 {
    hi
  } else {
    hi + @math.ln(1.0 + @math.exp(diff))
  }
}

///|
fn ffbs_u01(state : Ref[UInt64]) -> Double {
  state.val = state.val + 0x9E3779B97F4A7C15UL
  let mut z = state.val
  z = (z ^ (z >> 30)) * 0xBF58476D1CE4E5B9UL
  z = (z ^ (z >> 27)) * 0x94D049BB133111EBUL
  ((z ^ (z >> 31)) >> 11).to_double() / 9007199254740992.0
}

///|
/// The pieces of the most likely segmentation, as spans of the normalised bytes.
fn Unigram::segment(self : Unigram, bytes : Bytes) -> Array[Span] {
  let size = bytes.length()
  let unk_score = self.min_score - 10.0F
  let starts : Array[Int32] = Array::make(size + 1, -1)
  let scores : Array[Float] = Array::make(size + 1, 0.0F)
  let ids : Array[Int32] = Array::make(size + 1, -1)
  let mut frontier = 0
  let mut at = 0
  while at < size {
    let mut running = scores[at]
    if running < -100000.0F || running > 100000.0F {
      let shift = running
      for i = at; i <= frontier; i = i + 1 {
        if i == at || starts[i] != -1 {
          scores[i] = scores[i] - shift
        }
      }
      running = 0.0F
    }
    let width = @split.utf8_width_at(bytes, at)
    let step = if width == 0 { 1 } else { width }
    let mut has_one = false
    let mut length = 1
    let limit = size - at
    while length <= limit && length <= self.pieces.longest() {
      match self.pieces.lattice_id(bytes[at:at + length]) {
        Some(id) => {
          if at + length > frontier {
            frontier = at + length
          }
          let piece = self.pieces.items[id]
          let score = if piece.kind == UserDefined {
            0.1F * Float::from_int(length - 1)
          } else {
            piece.score
          }
          let candidate = score + running
          if starts[at + length] == -1 || candidate > scores[at + length] {
            scores[at + length] = candidate
            starts[at + length] = at
            ids[at + length] = id
          }
          if length == step {
            has_one = true
          }
        }
        None => ()
      }
      length = length + 1
    }
    if !has_one {
      let target = at + step
      if target > frontier {
        frontier = target
      }
      let candidate = unk_score + running
      if starts[target] == -1 || candidate > scores[target] {
        scores[target] = candidate
        starts[target] = at
        ids[target] = self.pieces.unk_id()
      }
    }
    at = at + step
  }
  let reversed : Array[Span] = []
  let mut end = size
  while end > 0 {
    let start = starts[end]
    if start < 0 {
      reversed.push({ start: 0, stop: size, id: self.pieces.unk_id(), })
      break
    }
    reversed.push({ start, stop: end, id: ids[end], })
    end = start
  }
  let path : Array[Span] = []
  for i = reversed.length() - 1; i >= 0; i = i - 1 {
    path.push(reversed[i])
  }
  path
}

///|
/// Score a specific token sequence over normalized `bytes` using lattice log-probabilities.
pub fn Unigram::score_path(self : Unigram, spans : Array[Span]) -> Double {
  let unk_score = (self.min_score - 10.0F).to_double()
  let mut total = 0.0
  for sp in spans {
    if sp.id >= 0 && sp.id < self.pieces.length() {
      let piece = self.pieces.items[sp.id]
      total += if piece.kind == UserDefined {
        0.1 * (sp.stop - sp.start - 1).to_double()
      } else {
        piece.score.to_double()
      }
    } else {
      total += unk_score
    }
  }
  total
}

///|
/// Forward-filtering backward-sampling (FFBS, Kudo 2018) over the Unigram lattice.
///
/// Higher inverse temperature `alpha` sharpens the distribution toward the
/// optimal Viterbi segmentation.
pub fn Unigram::sample_encode(
  self : Unigram,
  text : StringView,
  seed~ : UInt64 = 42UL,
  alpha~ : Double = 1.0,
) -> Array[Int32] raise @refused.Refused {
  let bytes = @utf8.encode(self.normalizer.apply(text))
  let size = bytes.length()
  if size == 0 {
    return []
  }
  let inv_t = if alpha <= 0.0 { 1.0 } else { alpha }
  let unk_score = (self.min_score - 10.0F).to_double()
  let alpha_dp : Array[Double] = Array::make(size + 1, -1.0e30)
  let incoming : Array[Array[(Int32, Int32, Double)]] = Array::makei(size + 1, fn(
    _,
  ) {
    []
  })
  alpha_dp[0] = 0.0
  let mut at = 0
  while at < size {
    let base = alpha_dp[at]
    let width = @split.utf8_width_at(bytes, at)
    let step = if width == 0 { 1 } else { width }
    let mut has_one = false
    let mut length = 1
    let limit = size - at
    while length <= limit && length <= self.pieces.longest() {
      match self.pieces.lattice_id(bytes[at:at + length]) {
        Some(id) => {
          let piece = self.pieces.items[id]
          let sc = (if piece.kind == UserDefined {
              0.1 * (length - 1).to_double()
            } else {
              piece.score.to_double()
            }) *
            inv_t
          let dst = at + length
          let cand = base + sc
          alpha_dp[dst] = log_add_exp(alpha_dp[dst], cand)
          incoming[dst].push((at, id, cand))
          if length == step {
            has_one = true
          }
        }
        None => ()
      }
      length += 1
    }
    if !has_one {
      let dst = at + step
      let cand = base + unk_score * inv_t
      alpha_dp[dst] = log_add_exp(alpha_dp[dst], cand)
      incoming[dst].push((at, self.pieces.unk_id(), cand))
    }
    at += step
  }
  // Backward sampling pass from `size` back to `0`.
  let rng = Ref(seed + 0x9E3779B97F4A7C15UL)
  let reversed : Array[Span] = []
  let mut cur = size
  while cur > 0 {
    let edges = incoming[cur]
    if edges.is_empty() {
      reversed.push({ start: 0, stop: size, id: self.pieces.unk_id(), })
      break
    }
    let z = alpha_dp[cur]
    let u = ffbs_u01(rng)
    let mut acc = 0.0
    let mut picked = edges[edges.length() - 1]
    for edge in edges {
      acc += @math.exp(edge.2 - z)
      if u <= acc {
        picked = edge
        break
      }
    }
    reversed.push({ start: picked.0, stop: cur, id: picked.1, })
    cur = picked.0
  }
  let path : Array[Span] = []
  for i = reversed.length() - 1; i >= 0; i = i - 1 {
    path.push(reversed[i])
  }
  finish(self.pieces, bytes, path)
}

///|
/// The tokens of `text`.
pub fn Unigram::encode(
  self : Unigram,
  text : StringView,
) -> Array[Int32] raise @refused.Refused {
  let bytes = @utf8.encode(self.normalizer.apply(text))
  if bytes.length() == 0 {
    return []
  }
  finish(self.pieces, bytes, self.segment(bytes))
}

///|
/// The text a list of tokens stands for.
pub fn Unigram::decode(
  self : Unigram,
  ids : ArrayView[Int32],
) -> String raise @refused.Refused {
  decode_pieces(self.pieces, self.normalizer, ids)
}
