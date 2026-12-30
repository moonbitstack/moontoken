// Copyright 2026 Leo Cheng
// SPDX-License-Identifier: Apache-2.0

///|
/// Export a tokenizer's vocabulary and reserved `added_tokens` deterministically
/// as a `tokenizer.json`-compatible `Json` value.
pub fn Tokenizer::to_json(self : Tokenizer) -> Json {
  let added : Array[Json] = []
  for i = 0; i < self.specials.length(); i = i + 1 {
    let content = self.specials.texts[i]
    let id = self.specials.ids[i]
    let obj : Map[String, Json] = Map([])
    obj.set("id", Json::number(id.to_double()))
    obj.set("content", Json::string(content))
    obj.set("single_word", Json::boolean(false))
    obj.set("lstrip", Json::boolean(false))
    obj.set("rstrip", Json::boolean(false))
    obj.set("normalized", Json::boolean(false))
    obj.set("special", Json::boolean(true))
    added.push(Json::object(obj))
  }
  let vocab : Map[String, Json] = Map([])
  let n = self.model.length()
  for id = 0; id < n; id = id + 1 {
    match self.model.token_bytes(id) {
      Some(bs) =>
        vocab.set(@utf8.decode_lossy(bs[:]), Json::number(id.to_double()))
      None => ()
    }
  }
  let model : Map[String, Json] = Map([])
  model.set("type", Json::string("BPE"))
  model.set("vocab", Json::object(vocab))
  model.set("merges", Json::array([]))
  let root : Map[String, Json] = Map([])
  root.set("version", Json::string("1.0"))
  root.set("added_tokens", Json::array(added))
  root.set("model", Json::object(model))
  Json::object(root)
}
