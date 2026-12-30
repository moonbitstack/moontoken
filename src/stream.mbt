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
/// Return the number of currently buffered incomplete UTF-8 bytes (always `<= 3`).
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
