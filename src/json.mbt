// Copyright 2026 Leo Cheng
// SPDX-License-Identifier: Apache-2.0

///|
/// A tokenizer from the `tokenizer.json` a model distribution ships.
pub fn Tokenizer::of(json : Json) -> Tokenizer raise @refused.Refused {
  let model = match field(json, "model") {
    Some(model) => model
    None => raise @refused.Absent("a tokenizer file with no model")
  }
  let stages : Array[@normalizer.Stage] = []
  match field(json, "normalizer") {
    Some(spec) => read_normalizer(spec, stages)
    None => ()
  }
  let cut = read_pre_tokenizer(field(json, "pre_tokenizer"), stages)
  let specials = @special.Table::empty()
  for entry in array_of(json, "added_tokens") {
    match text_of(entry, "content") {
      Some(content) => specials.add(content, count_of(entry, "id", -1))
      None => ()
    }
  }
  let kind = match text_of(model, "type") {
    Some(kind) => kind
    None => raise @refused.Absent("a model with no type")
  }
  let normalizer = if stages.is_empty() {
    @normalizer.Normalizer::identity()
  } else {
    @normalizer.Normalizer::chain(stages)
  }
  match kind {
    "BPE" => {
      let vocab : Array[(String, Int32)] = []
      match field(model, "vocab") {
        Some(table) =>
          match object_of(table) {
            Some(entries) =>
              for entry in entries {
                match as_number(entry.1) {
                  Some(number) => vocab.push((entry.0, number.to_int()))
                  None =>
                    raise @refused.Malformed("a token id is not a number", 0)
                }
              }
            None =>
              raise @refused.Malformed("a vocabulary that is not an object", 0)
          }
        None => raise @refused.Absent("a model with no vocabulary")
      }
      let merges = read_merges(model)
      let unk_id = match text_of(model, "unk_token") {
        Some(unk) => {
          let mut found = -1
          for entry in vocab {
            if entry.0 == unk {
              found = entry.1
            }
          }
          found
        }
        None => -1
      }
      let decoding = if stages_has_marker(stages) {
        @bpe.Marker
      } else {
        @bpe.Alphabet
      }
      let decoder = match field(json, "decoder") {
        Some(spec) =>
          match text_of(spec, "type") {
            Some("ByteLevel") => @bpe.Alphabet
            Some("Metaspace") => @bpe.Marker
            Some("Sequence")
            | Some("Fuse")
            | Some("ByteFallback")
            | Some("Strip") => decoding
            Some(other) => raise @refused.Unsupported("the decoder \{other}")
            None => decoding
          }
        None => decoding
      }
      let encoder = @bpe.WordBpe::new(
        vocab~,
        merges~,
        options={
          unk_id,
          byte_fallback: flag_of(model, "byte_fallback", false),
          ignore_merges: flag_of(model, "ignore_merges", false),
        },
        decoding=decoder,
        normalizer~,
        split=cut,
      )
      Tokenizer::new(model=encoder, specials~, policy=Allow)
    }
    "Unigram" => {
      let byte_fallback = flag_of(model, "byte_fallback", false)
      let items : Array[@piece.Piece] = []
      let raw = array_of(model, "vocab")
      for i = 0; i < raw.length(); i = i + 1 {
        match as_array(raw[i]) {
          Some(pair) if pair.length() == 2 => {
            let text = match as_text(pair[0]) {
              Some(text) => text
              None => raise @refused.Malformed("a piece is not text", i)
            }
            let score = as_number(pair[1]).unwrap_or(0.0)
            let bytes = @utf8.encode(text)
            let pkind = if byte_fallback &&
              @piece.byte_of_piece(bytes) is Some(_) {
              @piece.RawByte
            } else {
              @piece.Normal
            }
            items.push({
              text: bytes,
              score: Float::from_double(score),
              kind: pkind,
            })
          }
          Some(_) =>
            raise @refused.Malformed("a piece is not text and a score", i)
          None => raise @refused.Malformed("a piece is not an array", i)
        }
      }
      let unk_id = count_of(model, "unk_id", -1)
      if unk_id >= 0 && unk_id < items.length() {
        items[unk_id] = { ..items[unk_id], kind: @piece.Unknown, }
      }
      let pieces = @piece.Pieces::new(items~, unk_id~, byte_fallback~)
      Tokenizer::new(
        model=@piece.Unigram::new(pieces~, normalizer~),
        specials~,
        policy=Allow,
      )
    }
    "WordPiece" => {
      let vocab : Map[String, Int32] = Map([])
      match field(model, "vocab") {
        Some(table) =>
          match object_of(table) {
            Some(entries) =>
              for token, value in entries {
                match as_number(value) {
                  Some(id) => vocab[token] = id.to_int()
                  None =>
                    raise @refused.Malformed("a token id is not a number", 0)
                }
              }
            None => raise @refused.Malformed("the vocab is not an object", 0)
          }
        None => raise @refused.Malformed("a WordPiece model has no vocab", 0)
      }
      let cleanup = match field(json, "decoder") {
        Some(decoder) => flag_of(decoder, "cleanup", true)
        None => true
      }
      Tokenizer::wordpiece(
        vocab~,
        unk_token=text_of(model, "unk_token").unwrap_or("[UNK]"),
        continuing_subword_prefix=text_of(model, "continuing_subword_prefix").unwrap_or(
          "##",
        ),
        max_input_chars_per_word=count_of(
          model, "max_input_chars_per_word", 100,
        ),
        split=cut,
        normalizer~,
        cleanup~,
        specials~,
        policy=Allow,
      )
    }
    other => raise @refused.Unsupported("the model \{other}")
  }
}

///|
/// A tokenizer from the text of a `tokenizer.json` file (strict RFC 8259).
pub fn Tokenizer::parse(text : StringView) -> Tokenizer raise @refused.Refused {
  let json = @moonjson.loads(text) catch {
    _ => raise @refused.Malformed("the file is not JSON", 0)
  }
  Tokenizer::of(json)
}
