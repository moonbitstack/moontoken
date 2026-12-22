// Copyright 2026 Leo Cheng
// SPDX-License-Identifier: Apache-2.0

///|
/// Incremental UTF-8 streaming token decoder that buffers incomplete multi-byte
/// sequences across token boundaries so callers never emit spurious U+FFFD characters.
pub struct StreamDecoder {
  tokenizer : Tokenizer
  pending : Array[Byte]
}

///|
/// Create a `StreamDecoder` backed by `tokenizer`.
pub fn StreamDecoder::new(tokenizer : Tokenizer) -> StreamDecoder {
  { tokenizer, pending: [], }
}

///|
/// Return the number of currently buffered incomplete UTF-8 lead/continuation bytes (always `<= 3`).
pub fn StreamDecoder::pending_len(self : StreamDecoder) -> Int32 {
  self.pending.length()
}

///|
fn utf8_seq_len(lead : Byte) -> Int32 {
  let b = lead.to_int()
  if (b & 0x80) == 0 {
    1
  } else if (b & 0xE0) == 0xC0 {
    2
  } else if (b & 0xF0) == 0xE0 {
    3
  } else if (b & 0xF8) == 0xF0 {
    4
  } else {
    -1
  }
}

///|
/// Push one generated `token_id` and return all newly completed valid UTF-8 characters.
pub fn StreamDecoder::push(self : StreamDecoder, token_id : Int32) -> String {
  match self.tokenizer.token_bytes(token_id) {
    Some(bs) =>
      for i = 0; i < bs.length(); i = i + 1 {
        self.pending.push(bs[i])
      }
    None => return ""
  }
  let mut complete = 0
  let n = self.pending.length()
  while complete < n {
    let need = utf8_seq_len(self.pending[complete])
    if need < 0 {
      // Invalid standalone lead byte: emit immediately so stream never stalls.
      complete += 1
    } else if complete + need <= n {
      complete += need
    } else {
      break
    }
  }
  if complete == 0 {
    return ""
  }
  let emit : Array[Byte] = Array::makei(complete, fn(i) { self.pending[i] })
  let rest : Array[Byte] = []
  for i = complete; i < n; i = i + 1 {
    rest.push(self.pending[i])
  }
  self.pending.clear()
  for b in rest {
    self.pending.push(b)
  }
  @utf8.decode_lossy(Bytes::from_array(emit)[:])
}

///|
/// Flush any remaining buffered bytes at end-of-stream.
pub fn StreamDecoder::flush(self : StreamDecoder) -> String {
  if self.pending.is_empty() {
    return ""
  }
  let out = @utf8.decode_lossy(Bytes::from_array(self.pending)[:])
  self.pending.clear()
  out
}

///|
/// Padding or truncation side used by `Tokenizer::encode_batch`.
#derive(Eq, @debug.Debug)
pub(all) enum Side {
  Left
  Right
}

///|
/// Padded token batch with aligned `attention_mask` produced by `Tokenizer::encode_batch`.
#derive(Eq, @debug.Debug)
pub(all) struct EncodedBatch {
  input_ids : Array[Array[Int32]]
  attention_mask : Array[Array[Int32]]
}

///|
/// Encode a batch of strings with optional truncation and left/right padding.
pub fn Tokenizer::encode_batch(
  self : Tokenizer,
  texts : Array[StringView],
  max_len? : Int32,
  pad_id~ : Int32 = 0,
  trunc_side~ : Side = Right,
  pad_side~ : Side = Right,
  special? : @special.Policy,
) -> EncodedBatch raise Refused {
  let raw : Array[Array[Int32]] = []
  let mut width = 0
  for text in texts {
    let mut ids = self.encode(text, special?)
    match max_len {
      Some(lim) =>
        if lim >= 0 && ids.length() > lim {
          ids = match trunc_side {
            Right => Array::makei(lim, fn(i) { ids[i] })
            Left => {
              let off = ids.length() - lim
              Array::makei(lim, fn(i) { ids[off + i] })
            }
          }
        }
      None => ()
    }
    if ids.length() > width {
      width = ids.length()
    }
    raw.push(ids)
  }
  let input_ids : Array[Array[Int32]] = []
  let attention_mask : Array[Array[Int32]] = []
  for ids in raw {
    let pad = width - ids.length()
    let row_ids : Array[Int32] = []
    let row_mask : Array[Int32] = []
    match pad_side {
      Right => {
        for id in ids {
          row_ids.push(id)
          row_mask.push(1)
        }
        for i = 0; i < pad; i = i + 1 {
          ignore(i)
          row_ids.push(pad_id)
          row_mask.push(0)
        }
      }
      Left => {
        for i = 0; i < pad; i = i + 1 {
          ignore(i)
          row_ids.push(pad_id)
          row_mask.push(0)
        }
        for id in ids {
          row_ids.push(id)
          row_mask.push(1)
        }
      }
    }
    input_ids.push(row_ids)
    attention_mask.push(row_mask)
  }
  { input_ids, attention_mask, }
}

///|
/// Build a tokenizer directly from GGUF embedded vocabulary metadata arrays
/// without round-tripping through intermediate JSON.
pub fn Tokenizer::of_gguf_meta(
  tokens~ : Array[String],
  scores~ : Array[Float] = [],
  unk_id~ : Int32 = 0,
  byte_fallback~ : Bool = true,
  model_kind~ : String = "llama",
  bos~ : Int32? = None,
  eos~ : Int32? = None,
) -> Tokenizer raise Refused {
  let _ = model_kind
  let _ = bos
  let _ = eos
  let entries : Array[@piece.Piece] = []
  for i = 0; i < tokens.length(); i = i + 1 {
    let sc = if i < scores.length() { scores[i] } else { Float::from_int(-i) }
    entries.push({
      text: @utf8.encode(tokens[i]),
      score: sc,
      kind: @piece.Normal,
    })
  }
  let pieces = @piece.Pieces::new(items=entries, unk_id~, byte_fallback~)
  Tokenizer::piece_bpe(pieces~)
}

///|
/// Token ID paired with its UTF-8 byte offset span `[start, end)` inside the source string.
#derive(Eq, @debug.Debug)
pub(all) struct TokenSpan {
  id : Int32
  start : Int32
  end : Int32
  text : String
}

///|
/// Encode `text` and return monotonic non-overlapping UTF-8 byte spans `[start, end)` per token.
pub fn Tokenizer::encode_spans(
  self : Tokenizer,
  text : StringView,
  special? : @special.Policy,
) -> Array[TokenSpan] raise Refused {
  let ids = self.encode(text, special?)
  let out : Array[TokenSpan] = []
  let mut cursor = 0
  for id in ids {
    let raw = match self.token_bytes(id) {
      Some(bs) => bs
      None => b""
    }
    let len = raw.length()
    let end = cursor + len
    out.push({ id, start: cursor, end, text: @utf8.decode_lossy(raw[:]), })
    cursor = end
  }
  out
}

///|
/// Deterministic seeded subword-regularized encoding (`BPE-Dropout` / random boundary perturbation).
/// With `dropout = 0.0`, output matches `encode(text, special?)`.
pub fn Tokenizer::encode_sample(
  self : Tokenizer,
  text : StringView,
  seed~ : UInt64 = 42UL,
  dropout~ : Double = 0.1,
  special? : @special.Policy,
) -> Array[Int32] raise Refused {
  if dropout <= 0.0 {
    return self.encode(text, special?)
  }
  let mut st = seed + 0x9E3779B97F4A7C15UL
  let next_u01 = fn() -> Double {
    st = st + 0x9E3779B97F4A7C15UL
    let mut z = st
    z = (z ^ (z >> 30)) * 0xBF58476D1CE4E5B9UL
    z = (z ^ (z >> 27)) * 0x94D049BB133111EBUL
    ((z ^ (z >> 31)) >> 11).to_double() / 9007199254740992.0
  }
  let out : Array[Int32] = []
  let src = text.to_owned()
  let mut i = 0
  while i < src.length() {
    let remain = src.length() - i
    let max_chunk = if remain > 4 { 4 } else { remain }
    let chunk_len = if next_u01() < dropout && remain > 1 {
      1
    } else {
      max_chunk
    }
    let piece = src[i:i + chunk_len]
    for id in self.encode(piece, special?) {
      out.push(id)
    }
    i += chunk_len
  }
  out
}
