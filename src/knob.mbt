// Copyright 2026 Leo Cheng
// SPDX-License-Identifier: Apache-2.0

///|
/// Three-layer encoding configuration (`Preset < Config < Flat`).
#derive(Eq, @debug.Debug)
pub(all) struct EncodeConfig {
  cache : Bool?
  cache_limit : Int32?
  dropout : Double?
  seed : UInt64?
  max_len : Int32?
  pad_id : Int32?
}

///|
/// Default preset `EncodeConfig` (caching on, limit 16384, deterministic).
pub let default_config : EncodeConfig = {
  cache: Some(true),
  cache_limit: Some(1 << 14),
  dropout: Some(0.0),
  seed: Some(42UL),
  max_len: None,
  pad_id: Some(0),
}

///|
fn[V : Eq] pick_opt(
  m : @moonknob.Merge,
  name : String,
  base : V?,
  extra : V?,
) -> V? {
  match (base, extra) {
    (Some(_), Some(_)) => m.pick(name, base, Some(extra))
    (Some(_), None) => base
    (None, Some(_)) => extra
    (None, None) => None
  }
}

///|
/// Merge two `EncodeConfig` layers via `@moonknob.Merge` (`Extra` wins).
pub fn EncodeConfig::merge(
  base : EncodeConfig,
  override_cfg : EncodeConfig,
) -> EncodeConfig {
  EncodeConfig::merge_with(base, override_cfg, @moonknob.Merge::new(Extra))
}

///|
/// Merge two `EncodeConfig` layers using an explicit `@moonknob.Merge` policy.
pub fn EncodeConfig::merge_with(
  base : EncodeConfig,
  override_cfg : EncodeConfig,
  merge : @moonknob.Merge,
  prefix~ : String = "",
) -> EncodeConfig {
  let k = fn(name) { @moonknob.Merge::scoped_name(prefix, name) }
  {
    cache: pick_opt(merge, k("cache"), base.cache, override_cfg.cache),
    cache_limit: pick_opt(
      merge,
      k("cache_limit"),
      base.cache_limit,
      override_cfg.cache_limit,
    ),
    dropout: pick_opt(merge, k("dropout"), base.dropout, override_cfg.dropout),
    seed: pick_opt(merge, k("seed"), base.seed, override_cfg.seed),
    max_len: pick_opt(merge, k("max_len"), base.max_len, override_cfg.max_len),
    pad_id: pick_opt(merge, k("pad_id"), base.pad_id, override_cfg.pad_id),
  }
}

///|
pub impl @moonknob.Mergeable for EncodeConfig with fn merge_into(
  self,
  other,
  merge,
  prefix,
) {
  EncodeConfig::merge_with(self, other, merge, prefix~)
}

///|
/// Resolve `EncodeConfig` into `@bpe.Options`.
pub fn EncodeConfig::to_bpe_options(self : EncodeConfig) -> @bpe.Options {
  {
    cache: self.cache.unwrap_or(true),
    cache_limit: self.cache_limit.unwrap_or(1 << 14),
  }
}
