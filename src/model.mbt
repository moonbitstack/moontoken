// Copyright 2026 Leo Cheng
// SPDX-License-Identifier: Apache-2.0

///|
impl Model for @bpe.ByteBpe with fn encode(self, text) {
  @bpe.ByteBpe::encode(self, text)
}

///|
impl Model for @bpe.ByteBpe with fn encode_sample(self, text, seed, dropout) {
  @bpe.ByteBpe::encode_dropout(self, text, seed~, dropout~)
}

///|
impl Model for @bpe.ByteBpe with fn decode_bytes(self, ids) {
  @bpe.ByteBpe::decode_bytes(self, ids)
}

///|
impl Model for @bpe.ByteBpe with fn decode(self, ids) {
  @bpe.ByteBpe::decode(self, ids)
}

///|
impl Model for @bpe.ByteBpe with fn token_bytes(self, id) {
  @bpe.ByteBpe::token_bytes(self, id)
}

///|
impl Model for @bpe.ByteBpe with fn length(self) {
  @bpe.ByteBpe::length(self)
}

///|
impl Model for @bpe.WordBpe with fn encode(self, text) {
  @bpe.WordBpe::encode(self, text)
}

///|
impl Model for @bpe.WordBpe with fn encode_sample(self, text, seed, dropout) {
  @bpe.WordBpe::encode_dropout(self, text, seed~, dropout~)
}

///|
impl Model for @bpe.WordBpe with fn decode_bytes(self, ids) {
  @bpe.WordBpe::decode_bytes(self, ids)
}

///|
impl Model for @bpe.WordBpe with fn decode(self, ids) {
  @bpe.WordBpe::decode(self, ids)
}

///|
impl Model for @bpe.WordBpe with fn token_bytes(self, id) {
  @bpe.WordBpe::token_bytes(self, id)
}

///|
impl Model for @bpe.WordBpe with fn length(self) {
  @bpe.WordBpe::length(self)
}

///|
impl Model for @piece.Unigram with fn encode(self, text) {
  @piece.Unigram::encode(self, text)
}

///|
impl Model for @piece.Unigram with fn encode_sample(self, text, seed, dropout) {
  if dropout <= 0.0 {
    @piece.Unigram::encode(self, text)
  } else {
    let alpha = 1.0 / (1.0 + dropout * 4.0)
    @piece.Unigram::sample_encode(self, text, seed~, alpha~)
  }
}

///|
impl Model for @piece.Unigram with fn decode_bytes(self, ids) {
  @utf8.encode(@piece.Unigram::decode(self, ids))
}

///|
impl Model for @piece.Unigram with fn decode(self, ids) {
  @piece.Unigram::decode(self, ids)
}

///|
impl Model for @piece.Unigram with fn token_bytes(self, id) {
  @piece.Unigram::token_bytes(self, id)
}

///|
impl Model for @piece.Unigram with fn length(self) {
  @piece.Unigram::length(self)
}

///|
impl Model for @piece.PieceBpe with fn encode(self, text) {
  @piece.PieceBpe::encode(self, text)
}

///|
impl Model for @piece.PieceBpe with fn decode_bytes(self, ids) {
  @utf8.encode(@piece.PieceBpe::decode(self, ids))
}

///|
impl Model for @piece.PieceBpe with fn decode(self, ids) {
  @piece.PieceBpe::decode(self, ids)
}

///|
impl Model for @piece.PieceBpe with fn token_bytes(self, id) {
  @piece.PieceBpe::token_bytes(self, id)
}

///|
impl Model for @piece.PieceBpe with fn length(self) {
  @piece.PieceBpe::length(self)
}

///|
impl Model for @wordpiece.WordPiece with fn encode(self, text) {
  @wordpiece.WordPiece::encode(self, text)
}

///|
impl Model for @wordpiece.WordPiece with fn decode_bytes(self, ids) {
  @wordpiece.WordPiece::decode_bytes(self, ids)
}

///|
impl Model for @wordpiece.WordPiece with fn decode(self, ids) {
  @wordpiece.WordPiece::decode(self, ids)
}

///|
impl Model for @wordpiece.WordPiece with fn token_bytes(self, id) {
  @wordpiece.WordPiece::token_bytes(self, id)
}

///|
impl Model for @wordpiece.WordPiece with fn length(self) {
  @wordpiece.WordPiece::length(self)
}

///|
impl Model for @wordpiece.WordPiece with fn owns_special_decode(_self) {
  true
}
