// Copyright 2026 Leo Cheng
// SPDX-License-Identifier: Apache-2.0

///|
pub using @refused {type Refused}

///|
/// What a tokenizer needs from a segmentation algorithm.
pub(open) trait Model {
  /// The tokens of text that holds no reserved token.
  fn encode(Self, StringView) -> Array[Int32] raise Refused
  /// The bytes a list of tokens stands for.
  fn decode_bytes(Self, Array[Int32]) -> Bytes raise Refused
  /// The text a list of tokens stands for.
  fn decode(Self, Array[Int32]) -> String raise Refused
  /// The bytes one token stands for, when the vocabulary has it.
  fn token_bytes(Self, Int32) -> Bytes?
  /// How many tokens the vocabulary has.
  fn length(Self) -> Int32
  /// Whether this model owns spacing/cleanup for special tokens in its vocab.
  fn owns_special_decode(Self) -> Bool = _
  /// Optional seeded subword-regularized encoding (BPE-Dropout or Unigram FFBS).
  fn encode_sample(Self, StringView, UInt64, Double) -> Array[Int32] raise Refused = _
}

///|
impl Model with fn owns_special_decode(_self) {
  false
}

///|
impl Model with fn encode_sample(self, text, _seed, _dropout) {
  self.encode(text)
}

///|

///|
/// A tokenizer: a model, the tokens it reserves, and what may happen to them.
pub struct Tokenizer {
  model : &Model
  specials : @special.Table
  policy : @special.Policy
}

///|
/// A tokenizer over any model.
pub fn Tokenizer::new(
  model~ : &Model,
  specials~ : @special.Table = @special.Table::empty(),
  policy~ : @special.Policy = Refuse,
) -> Tokenizer {
  { model, specials, policy, }
}

///|
/// A tokenizer over a byte-level byte-pair table.
pub fn Tokenizer::byte_bpe(
  ranks~ : @vocab.Ranks,
  split~ : @split.Split,
  specials~ : @special.Table = @special.Table::empty(),
  policy~ : @special.Policy = Refuse,
  options~ : @bpe.Options = @bpe.options,
) -> Tokenizer raise Refused {
  let model = @bpe.ByteBpe::new(ranks~, split~, options~)
  Tokenizer::new(model~, specials~, policy~)
}

///|
/// A tokenizer over a SentencePiece Unigram vocabulary.
pub fn Tokenizer::unigram(
  pieces~ : @piece.Pieces,
  normalizer~ : @normalizer.Normalizer = @normalizer.Normalizer::identity(),
  specials~ : @special.Table = @special.Table::empty(),
  policy~ : @special.Policy = Refuse,
) -> Tokenizer {
  let model = @piece.Unigram::new(pieces~, normalizer~)
  Tokenizer::new(model~, specials~, policy~)
}

///|
/// A tokenizer over a SentencePiece BPE vocabulary.
pub fn Tokenizer::piece_bpe(
  pieces~ : @piece.Pieces,
  normalizer~ : @normalizer.Normalizer = @normalizer.Normalizer::identity(),
  user_defined~ : Array[Bytes] = [],
  specials~ : @special.Table = @special.Table::empty(),
  policy~ : @special.Policy = Refuse,
) -> Tokenizer {
  let model = @piece.PieceBpe::new(pieces~, normalizer~, user_defined~)
  Tokenizer::new(model~, specials~, policy~)
}

///|
/// A tokenizer over a WordPiece vocabulary (BERT-style greedy longest match).
pub fn Tokenizer::wordpiece(
  vocab~ : Map[String, Int32],
  unk_token~ : String = "[UNK]",
  continuing_subword_prefix~ : String = "##",
  max_input_chars_per_word~ : Int32 = 100,
  split~ : @split.Split = @split.Bert,
  normalizer~ : @normalizer.Normalizer = @normalizer.Normalizer::identity(),
  cleanup~ : Bool = true,
  specials~ : @special.Table = @special.Table::empty(),
  policy~ : @special.Policy = Refuse,
) -> Tokenizer raise Refused {
  let model = @wordpiece.WordPiece::new(
    vocab~,
    unk_token~,
    continuing_subword_prefix~,
    max_input_chars_per_word~,
    split~,
    normalizer~,
    cleanup~,
  )
  Tokenizer::new(model~, specials~, policy~)
}

///|
/// A tokenizer from a SentencePiece `.model` protobuf binary.
pub fn Tokenizer::of_proto(bytes : Bytes) -> Tokenizer raise Refused {
  let proto = @piece.Proto::of(bytes)
  let trainer = proto.trainer()
  let pieces = proto.pieces()
  let normalizer = proto.normalizer()
  match trainer.kind {
    @piece.Unigram =>
      Tokenizer::new(
        model=@piece.Unigram::new(pieces~, normalizer~),
        policy=Refuse,
      )
    @piece.Bpe =>
      Tokenizer::new(
        model=@piece.PieceBpe::new(
          pieces~,
          normalizer~,
          user_defined=proto.user_defined(),
        ),
        policy=Refuse,
      )
    @piece.Word => raise @refused.Unsupported("a word model")
    @piece.Char => raise @refused.Unsupported("a character model")
  }
}

///|
/// Return a tokenizer with an updated special-token policy.
pub fn Tokenizer::with_policy(
  self : Tokenizer,
  special : @special.Policy,
) -> Tokenizer {
  { ..self, policy: special, }
}

///|
/// Return the active special-token policy.
pub fn Tokenizer::policy(self : Tokenizer) -> @special.Policy {
  self.policy
}

///|
/// Encode `text` into token IDs respecting `special` policy.
pub fn Tokenizer::encode(
  self : Tokenizer,
  text : StringView,
  special? : @special.Policy,
) -> Array[Int32] raise Refused {
  let policy = match special {
    Some(policy) => policy
    None => self.policy
  }
  if !policy.recognizes() || self.specials.length() == 0 {
    return self.model.encode(text)
  }
  let out : Array[Int32] = []
  let mut at = 0
  while at < text.length() {
    let hit = match self.specials.find(text, at) {
      Some(hit) => hit
      None => break
    }
    if hit.start > at {
      let head = text.exact_view(start=at, end=hit.start)
      for id in self.model.encode(head) {
        out.push(id)
      }
    }
    if !policy.allows(hit.text[:]) {
      raise @refused.Disallowed(hit.text, hit.start)
    }
    out.push(hit.id)
    at = hit.start + hit.text.length()
  }
  if at < text.length() {
    let tail = text.exact_view(start=at, end=text.length())
    for id in self.model.encode(tail) {
      out.push(id)
    }
  }
  out
}

///|
/// Encode `text` ignoring all reserved special tokens.
pub fn Tokenizer::encode_ordinary(
  self : Tokenizer,
  text : StringView,
) -> Array[Int32] raise Refused {
  self.model.encode(text)
}

///|
/// Count tokens in `text` (defaults to recognizing all reserved special tokens).
pub fn Tokenizer::count(
  self : Tokenizer,
  text : StringView,
  special? : @special.Policy,
) -> Int32 raise Refused {
  let policy = match special {
    Some(policy) => policy
    None => Allow
  }
  self.encode(text, special=policy).length()
}

///|
/// Decode `ids` back to raw bytes.
pub fn Tokenizer::decode_bytes(
  self : Tokenizer,
  ids : Array[Int32],
  reserved~ : Bool = true,
) -> Bytes raise Refused {
  let out : Array[Byte] = []
  let run : Array[Int32] = []
  for id in ids {
    match self.specials.text(id) {
      Some(text) => {
        if !reserved {
          continue
        }
        if self.model.owns_special_decode() &&
          self.model.token_bytes(id) is Some(_) {
          run.push(id)
          continue
        }
        if !run.is_empty() {
          for byte in self.model.decode_bytes(run)[:] {
            out.push(byte)
          }
          run.clear()
        }
        for byte in @utf8.encode(text)[:] {
          out.push(byte)
        }
      }
      None => run.push(id)
    }
  }
  if !run.is_empty() {
    for byte in self.model.decode_bytes(run)[:] {
      out.push(byte)
    }
  }
  Bytes::from_array(out)
}

///|
/// Decode `ids` to UTF-8 text (lossy replacement for incomplete byte sequences).
pub fn Tokenizer::decode(
  self : Tokenizer,
  ids : Array[Int32],
  reserved~ : Bool = true,
) -> String raise Refused {
  @utf8.decode_lossy(self.decode_bytes(ids, reserved~)[:])
}

///|
/// Return the byte spelling of token `id`, checking specials first.
#alias("_[_]")
pub fn Tokenizer::token_bytes(self : Tokenizer, id : Int32) -> Bytes? {
  match self.specials.text(id) {
    Some(text) => Some(@utf8.encode(text))
    None => self.model.token_bytes(id)
  }
}

///|
/// How many tokens the vocabulary has, reserved ones not counted.
pub fn Tokenizer::length(self : Tokenizer) -> Int32 {
  self.model.length()
}
