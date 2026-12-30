// Copyright 2026 Leo Cheng
// SPDX-License-Identifier: Apache-2.0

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
