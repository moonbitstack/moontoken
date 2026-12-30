// Copyright 2026 Leo Cheng
// SPDX-License-Identifier: Apache-2.0

///|
fn field(json : Json, name : String) -> Json? {
  match json {
    Object(object) => object.get(name)
    _ => None
  }
}

///|
fn object_of(json : Json) -> Map[String, Json]? {
  match json {
    Object(object) => Some(object)
    _ => None
  }
}

///|
fn as_text(json : Json) -> String? {
  match json {
    String(text) => Some(text)
    _ => None
  }
}

///|
fn as_number(json : Json) -> Double? {
  match json {
    Number(number, ..) => Some(number)
    _ => None
  }
}

///|
fn as_bool(json : Json) -> Bool? {
  match json {
    True => Some(true)
    False => Some(false)
    _ => None
  }
}

///|
fn as_array(json : Json) -> Array[Json]? {
  match json {
    Array(items) => Some(items)
    _ => None
  }
}

///|
fn is_null(json : Json) -> Bool {
  match json {
    Null => true
    _ => false
  }
}

///|
fn text_of(json : Json, name : String) -> String? {
  match field(json, name) {
    Some(value) => as_text(value)
    None => None
  }
}

///|
fn flag_of(json : Json, name : String, fallback : Bool) -> Bool {
  match field(json, name) {
    Some(value) => as_bool(value).unwrap_or(fallback)
    None => fallback
  }
}

///|
fn count_of(json : Json, name : String, fallback : Int32) -> Int32 {
  match field(json, name) {
    Some(value) =>
      match as_number(value) {
        Some(number) => number.to_int()
        None => fallback
      }
    None => fallback
  }
}

///|
fn array_of(json : Json, name : String) -> Array[Json] {
  match field(json, name) {
    Some(value) => as_array(value).unwrap_or([])
    None => []
  }
}

///|
fn read_pre_tokenizer(
  json : Json?,
  stages : Array[@normalizer.Stage],
) -> @split.Split raise @refused.Refused {
  let spec = match json {
    Some(spec) => spec
    None => return @split.Whole
  }
  if is_null(spec) {
    return @split.Whole
  }
  let kind = match text_of(spec, "type") {
    Some(kind) => kind
    None => raise @refused.Malformed("a pre-tokenizer has no type", 0)
  }
  match kind {
    "ByteLevel" => {
      if flag_of(spec, "add_prefix_space", false) {
        stages.push(@normalizer.Pad(" "))
      }
      if flag_of(spec, "use_regex", true) {
        @split.Gpt2
      } else {
        @split.Whole
      }
    }
    "Metaspace" => {
      let replacement = text_of(spec, "replacement").unwrap_or("\u{2581}")
      if replacement != "\u{2581}" {
        raise @refused.Unsupported("a word-break marker other than U+2581")
      }
      let prepend = match text_of(spec, "prepend_scheme") {
        Some(scheme) => scheme != "never"
        None => flag_of(spec, "add_prefix_space", true)
      }
      stages.push(@normalizer.Replace(" ", replacement))
      if prepend {
        stages.push(@normalizer.Pad(replacement))
      }
      @split.Metaspace
    }
    "Whitespace" | "WhitespaceSplit" => @split.Whitespace
    "BertPreTokenizer" => @split.Bert
    "Punctuation" => @split.Punctuation
    "Digits" =>
      @split.Digits({ individual: flag_of(spec, "individual_digits", false), })
    "Sequence" => {
      let parts : Array[@split.Split] = []
      for item in array_of(spec, "pretokenizers") {
        parts.push(read_pre_tokenizer(Some(item), stages))
      }
      @split.Sequence(parts)
    }
    other => raise @refused.Unsupported("the pre-tokenizer \{other}")
  }
}

///|
fn read_normalizer(
  json : Json,
  stages : Array[@normalizer.Stage],
) -> Unit raise @refused.Refused {
  if is_null(json) {
    return
  }
  let kind = match text_of(json, "type") {
    Some(kind) => kind
    None => raise @refused.Malformed("a normaliser has no type", 0)
  }
  match kind {
    "NFC" => stages.push(@normalizer.Nfc)
    "NFD" => stages.push(@normalizer.Nfd)
    "NFKC" => stages.push(@normalizer.Nfkc)
    "NFKD" => stages.push(@normalizer.Nfkd)
    "Lowercase" => stages.push(@normalizer.Lowercase)
    "StripAccents" => stages.push(@normalizer.StripAccents)
    "Strip" => stages.push(@normalizer.Trim)
    "Prepend" =>
      stages.push(
        @normalizer.Prepend(
          match text_of(json, "prepend") {
            Some(text) => text
            None => raise @refused.Absent("a prepend step with no text")
          },
        ),
      )
    "Replace" => {
      let pattern = match field(json, "pattern") {
        Some(pattern) => pattern
        None => raise @refused.Absent("a replace step with no pattern")
      }
      let from = match text_of(pattern, "String") {
        Some(text) => text
        None =>
          raise @refused.Unsupported("a replace step that matches a pattern")
      }
      stages.push(
        @normalizer.Replace(from, text_of(json, "content").unwrap_or("")),
      )
    }
    "Sequence" =>
      for item in array_of(json, "normalizers") {
        read_normalizer(item, stages)
      }
    other => raise @refused.Unsupported("the normaliser \{other}")
  }
}

///|
fn read_merges(model : Json) -> Array[(String, String)] raise @refused.Refused {
  let merges : Array[(String, String)] = []
  for item in array_of(model, "merges") {
    match as_text(item) {
      Some(text) => {
        let parts = text.split(" ")
        match (parts.next(), parts.next()) {
          (Some(left), Some(right)) =>
            merges.push((left.to_owned(), right.to_owned()))
          _ => raise @refused.Malformed("a merge that is not two tokens", 0)
        }
      }
      None =>
        match as_array(item) {
          Some(parts) =>
            if parts.length() == 2 {
              match (as_text(parts[0]), as_text(parts[1])) {
                (Some(left), Some(right)) => merges.push((left, right))
                _ =>
                  raise @refused.Malformed("a merge that is not two tokens", 0)
              }
            } else {
              raise @refused.Malformed("a merge that is not two tokens", 0)
            }
          None => raise @refused.Malformed("a merge that is not two tokens", 0)
        }
    }
  }
  merges
}

///|
fn stages_has_marker(stages : Array[@normalizer.Stage]) -> Bool {
  for stage in stages {
    match stage {
      @normalizer.Replace(from, to) =>
        if from == " " && to == "\u{2581}" {
          return true
        }
      _ => ()
    }
  }
  false
}
