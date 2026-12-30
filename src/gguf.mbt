// Copyright 2026 Leo Cheng
// SPDX-License-Identifier: Apache-2.0

///|
fn gguf_split_for_pre(pre : String) -> @split.Split {
  match pre {
    "llama-bpe" | "llama3" | "llama-v3" => @split.Llama3
    "qwen2" | "qwen2.5" | "qwen3" => @split.Qwen2
    "deepseek-llm" | "deepseek-coder" | "deepseek-v3" => @split.DeepSeek
    "gemma" | "gemma2" | "gemma3" => @split.Gemma
    "gpt2" | "r50k" | "p50k" => @split.Gpt2
    "o200k" | "o200k_base" => @split.O200k
    "cl100k" | "cl100k_base" => @split.Cl100k
    "bert" => @split.Bert
    _ => @split.Cl100k
  }
}

///|
/// Build a tokenizer directly from GGUF embedded vocabulary metadata arrays
/// with true dispatch on `model_kind` (`"llama"` / `"unigram"`, `"gpt2"` / `"bpe"`,
/// `"bert"` / `"wordpiece"`), registering `bos` and `eos` as reserved specials.
pub fn Tokenizer::of_gguf_meta(
  tokens~ : Array[String],
  scores~ : Array[Float] = [],
  unk_id~ : Int32 = 0,
  byte_fallback~ : Bool = true,
  model_kind~ : String = "llama",
  bos~ : Int32? = None,
  eos~ : Int32? = None,
  merges~ : Array[String] = [],
  pre~ : String = "",
) -> Tokenizer raise Refused {
  let specials = @special.Table::empty()
  match bos {
    Some(id) =>
      if id >= 0 && id < tokens.length() {
        specials.add(tokens[id], id)
      }
    None => ()
  }
  match eos {
    Some(id) =>
      if id >= 0 && id < tokens.length() {
        specials.add(tokens[id], id)
      }
    None => ()
  }
  match model_kind {
    "gpt2" | "bpe" => {
      let vocab : Array[(String, Int32)] = []
      for i = 0; i < tokens.length(); i = i + 1 {
        vocab.push((tokens[i], i))
      }
      let pairs : Array[(String, String)] = []
      for m in merges {
        let parts = m.split(" ")
        match (parts.next(), parts.next()) {
          (Some(a), Some(b)) => pairs.push((a.to_owned(), b.to_owned()))
          _ => raise @refused.Malformed("a GGUF merge is not two tokens", 0)
        }
      }
      let split = if pre.is_empty() {
        @split.Gpt2
      } else {
        gguf_split_for_pre(pre)
      }
      let model = @bpe.WordBpe::new(
        vocab~,
        merges=pairs,
        options={ unk_id, byte_fallback, ignore_merges: false, },
        decoding=@bpe.Alphabet,
        split~,
      )
      Tokenizer::new(model~, specials~, policy=Allow)
    }
    "bert" | "wordpiece" => {
      let vocab : Map[String, Int32] = Map([])
      for i = 0; i < tokens.length(); i = i + 1 {
        vocab.set(tokens[i], i)
      }
      let unk_tok = if unk_id >= 0 && unk_id < tokens.length() {
        tokens[unk_id]
      } else {
        "[UNK]"
      }
      Tokenizer::wordpiece(
        vocab~,
        unk_token=unk_tok,
        split=@split.Bert,
        specials~,
        policy=Allow,
      )
    }
    "llama" | "unigram" => {
      let entries : Array[@piece.Piece] = []
      for i = 0; i < tokens.length(); i = i + 1 {
        let sc = if i < scores.length() {
          scores[i]
        } else {
          Float::from_int(-i)
        }
        let bs = @utf8.encode(tokens[i])
        let kind = if byte_fallback && @piece.byte_of_piece(bs) is Some(_) {
          @piece.RawByte
        } else if i == unk_id {
          @piece.Unknown
        } else {
          @piece.Normal
        }
        entries.push({ text: bs, score: sc, kind, })
      }
      let pieces = @piece.Pieces::new(items=entries, unk_id~, byte_fallback~)
      if model_kind == "unigram" {
        Tokenizer::unigram(pieces~, specials~, policy=Allow)
      } else {
        Tokenizer::piece_bpe(pieces~, specials~, policy=Allow)
      }
    }
    other => raise @refused.Unsupported("the GGUF model kind \{other}")
  }
}
