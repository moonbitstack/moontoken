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
/// Merge two `EncodeConfig` layers where fields set in `override_cfg` win.
pub fn EncodeConfig::merge(
  base : EncodeConfig,
  override_cfg : EncodeConfig,
) -> EncodeConfig {
  {
    cache: match override_cfg.cache {
      Some(v) => Some(v)
      None => base.cache
    },
    cache_limit: match override_cfg.cache_limit {
      Some(v) => Some(v)
      None => base.cache_limit
    },
    dropout: match override_cfg.dropout {
      Some(v) => Some(v)
      None => base.dropout
    },
    seed: match override_cfg.seed {
      Some(v) => Some(v)
      None => base.seed
    },
    max_len: match override_cfg.max_len {
      Some(v) => Some(v)
      None => base.max_len
    },
    pad_id: match override_cfg.pad_id {
      Some(v) => Some(v)
      None => base.pad_id
    },
  }
}

///|
/// Resolve `EncodeConfig` into `@bpe.Options`.
pub fn EncodeConfig::to_bpe_options(self : EncodeConfig) -> @bpe.Options {
  {
    cache: self.cache.unwrap_or(true),
    cache_limit: self.cache_limit.unwrap_or(1 << 14),
  }
}
