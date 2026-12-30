// Copyright 2026 Leo Cheng
// SPDX-License-Identifier: Apache-2.0

///|
/// The tokens of `cl100k_base`, given the table of ranks that encoding uses.
pub fn Tokenizer::cl100k(
  ranks~ : @vocab.Ranks,
  policy~ : @special.Policy = @special.Allow,
) -> Tokenizer raise Refused {
  Tokenizer::byte_bpe(
    ranks~,
    split=@split.Cl100k,
    specials=@special.cl100k_base(),
    policy~,
  )
}

///|
/// The tokens of `o200k_base`, given the table of ranks that encoding uses.
pub fn Tokenizer::o200k(
  ranks~ : @vocab.Ranks,
  policy~ : @special.Policy = @special.Allow,
) -> Tokenizer raise Refused {
  Tokenizer::byte_bpe(
    ranks~,
    split=@split.O200k,
    specials=@special.o200k_base(),
    policy~,
  )
}

///|
/// The tokens of `r50k_base` (also used by `gpt2` and `p50k_base`).
pub fn Tokenizer::r50k(
  ranks~ : @vocab.Ranks,
  policy~ : @special.Policy = @special.Allow,
) -> Tokenizer raise Refused {
  Tokenizer::byte_bpe(
    ranks~,
    split=@split.Gpt2,
    specials=@special.r50k_base(),
    policy~,
  )
}

///|
/// The tokens of `o200k_harmony` over the `o200k_base` rank table.
pub fn Tokenizer::o200k_harmony(
  ranks~ : @vocab.Ranks,
  policy~ : @special.Policy = @special.Allow,
) -> Tokenizer raise Refused {
  Tokenizer::byte_bpe(
    ranks~,
    split=@split.O200k,
    specials=@special.o200k_harmony(),
    policy~,
  )
}

///|
/// The tokens of `p50k_edit`, given the table of ranks that encoding uses.
pub fn Tokenizer::p50k_edit(
  ranks~ : @vocab.Ranks,
  policy~ : @special.Policy = @special.Allow,
) -> Tokenizer raise Refused {
  Tokenizer::byte_bpe(
    ranks~,
    split=@split.Gpt2,
    specials=@special.p50k_edit(),
    policy~,
  )
}
