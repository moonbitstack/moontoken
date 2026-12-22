// Copyright 2026 Leo Cheng
// SPDX-License-Identifier: Apache-2.0

///|
/// One element in a HuggingFace `TemplateProcessing` post-processing sequence.
#derive(Eq, @debug.Debug)
pub(all) enum TemplateItem {
  /// Insert the encoded token IDs of segment `seg_id` (`0` = primary, `1` = pair).
  Sequence(Int32)
  /// Insert a reserved special token with spelling `token` and ID `id`.
  Special(String, Int32)
}

///|
/// Template-based post-processor that wraps encoded single or paired sequences with BOS/EOS/CLS/SEP tokens.
#derive(Eq, @debug.Debug)
pub struct PostProcessor {
  single : Array[TemplateItem]
  pair : Array[TemplateItem]
}

///|
/// Construct a `PostProcessor` with `single` and optional `pair` templates.
pub fn PostProcessor::template(
  single : Array[TemplateItem],
  pair~ : Array[TemplateItem] = [],
) -> PostProcessor {
  { single, pair, }
}

///|
/// Construct a standard `[BOS] $A [EOS]` single / `[BOS] $A [EOS] $B [EOS]` pair template.
pub fn PostProcessor::bos_eos(
  bos_token~ : String = "<s>",
  bos_id~ : Int32 = 1,
  eos_token~ : String = "</s>",
  eos_id~ : Int32 = 2,
) -> PostProcessor {
  {
    single: [
      Special(bos_token, bos_id),
      Sequence(0),
      Special(eos_token, eos_id),
    ],
    pair: [
      Special(bos_token, bos_id),
      Sequence(0),
      Special(eos_token, eos_id),
      Sequence(1),
      Special(eos_token, eos_id),
    ],
  }
}

///|
/// Apply the `single` template to an encoded sequence `ids`.
pub fn PostProcessor::apply_single(
  self : PostProcessor,
  ids : Array[Int32],
) -> Array[Int32] {
  let out : Array[Int32] = []
  for item in self.single {
    match item {
      Sequence(_) =>
        for id in ids {
          out.push(id)
        }
      Special(_, id) => out.push(id)
    }
  }
  out
}

///|
/// Apply the `pair` template to encoded segments `a` and `b`, returning `(ids, type_ids)`.
pub fn PostProcessor::apply_pair(
  self : PostProcessor,
  a : Array[Int32],
  b : Array[Int32],
) -> (Array[Int32], Array[Int32]) {
  let ids : Array[Int32] = []
  let types : Array[Int32] = []
  let tmpl = if self.pair.is_empty() { self.single } else { self.pair }
  for item in tmpl {
    match item {
      Sequence(seg) => {
        let src = if seg == 0 { a } else { b }
        for id in src {
          ids.push(id)
          types.push(seg)
        }
      }
      Special(_, id) => {
        ids.push(id)
        types.push(0)
      }
    }
  }
  (ids, types)
}

///|
/// Encode `text` (and optional `pair_text`) and apply `post` template processing.
pub fn Tokenizer::encode_with_template(
  self : Tokenizer,
  text : StringView,
  post : PostProcessor,
  pair_text? : StringView,
  special? : @special.Policy,
) -> Array[Int32] raise Refused {
  let a = self.encode(text, special?)
  match pair_text {
    Some(b_txt) => {
      let b = self.encode(b_txt, special?)
      post.apply_pair(a, b).0
    }
    None => post.apply_single(a)
  }
}
