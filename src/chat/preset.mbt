// Copyright 2026 Leo Cheng
// SPDX-License-Identifier: Apache-2.0

///|
/// Built-in chat template presets for major open-weight LLM families.
pub struct ChatTemplate {
  source : String
  filters : Map[String, &TemplateFilter]
}

///|
/// Compile a Jinja2-subset `chat_template` string into a reusable `ChatTemplate`.
pub fn ChatTemplate::compile(source : String) -> ChatTemplate {
  { source, filters: Map([]), }
}

///|
/// Register a custom `TemplateFilter` implementation on this template.
pub fn ChatTemplate::with_filter(
  self : ChatTemplate,
  filter : &TemplateFilter,
) -> ChatTemplate {
  self.filters.set(filter.name(), filter)
  self
}

///|
/// Return the underlying template source string.
pub fn ChatTemplate::source(self : ChatTemplate) -> String {
  self.source
}

///|
/// Render a conversation with this template's Jinja2-subset evaluator.
pub fn ChatTemplate::render(
  self : ChatTemplate,
  messages : Array[ChatMsg],
  options~ : ChatOptions = default_options,
) -> String raise @refused.Refused {
  let nodes = parse_template(self.source)
  let env : Map[String, Value] = Map([])
  env.set("messages", List(messages.map(fn(m) { m.to_value() })))
  env.set("add_generation_prompt", Bool(options.add_generation_prompt))
  env.set("enable_thinking", Bool(options.enable_thinking))
  env.set("tools", List(options.tools.map(fn(t) { Str(t) })))
  env.set("bos_token", Str(options.bos_token))
  env.set("eos_token", Str(options.eos_token))
  let out = StringBuilder()
  eval_nodes(nodes, env, self.filters, out)
  out.to_string()
}

///|
/// ChatML preset (`<|im_start|>role\ncontent<|im_end|>\n`).
pub fn chatml() -> ChatTemplate {
  ChatTemplate::compile(
    "{% for message in messages %}<|im_start|>{{ message.role }}\n{{ message.content }}<|im_end|>\n{% endfor %}{% if add_generation_prompt %}<|im_start|>assistant\n{% endif %}",
  )
}

///|
/// Llama-3.1/3.3 chat template preset with header tags and `<|eot_id|>`.
pub fn llama3() -> ChatTemplate {
  ChatTemplate::compile(
    "{{ bos_token }}{% for message in messages %}<|start_header_id|>{{ message.role }}<|end_header_id|>\n\n{{ message.content }}<|eot_id|>{% endfor %}{% if add_generation_prompt %}<|start_header_id|>assistant<|end_header_id|>\n\n{% endif %}",
  )
}

///|
/// Qwen3 chat template preset supporting `enable_thinking` (`<think>\n...\n</think>`)
/// and multi-turn `tool_calls`.
pub fn qwen3() -> ChatTemplate {
  ChatTemplate::compile(
    "{% if tools %}<|im_start|>system\n# Tools\n{% for tool in tools %}{{ tool }}\n{% endfor %}<|im_end|>\n{% endif %}{% for message in messages %}<|im_start|>{{ message.role }}\n{% if message.role == 'assistant' and message.thinking and enable_thinking %}<think>\n{{ message.thinking }}\n</think>\n{% endif %}{{ message.content }}{% if message.tool_calls %}{% for tc in message.tool_calls %}\n<tool_call>\n{{ tc }}\n</tool_call>{% endfor %}{% endif %}<|im_end|>\n{% endfor %}{% if add_generation_prompt %}<|im_start|>assistant\n{% if not enable_thinking %}<think>\n\n</think>\n\n{% endif %}{% endif %}",
  )
}

///|
/// DeepSeek-R1 chat template preset with `<｜User｜>` / `<｜Assistant｜>` and `<think>` tag.
pub fn deepseek_r1() -> ChatTemplate {
  ChatTemplate::compile(
    "{{ bos_token }}{% for message in messages %}{% if message.role == 'system' %}{{ message.content }}\n{% elif message.role == 'user' %}<｜User｜>{{ message.content }}{% elif message.role == 'assistant' %}<｜Assistant｜>{% if message.thinking %}<think>\n{{ message.thinking }}\n</think>\n{% endif %}{{ message.content }}<｜end▁of▁sentence｜>{% endif %}{% endfor %}{% if add_generation_prompt %}<｜Assistant｜>{% if enable_thinking %}<think>\n{% endif %}{% endif %}",
  )
}

///|
/// Mistral instruct chat template preset (`[INST] ... [/INST]`).
pub fn mistral() -> ChatTemplate {
  ChatTemplate::compile(
    "{{ bos_token }}{% for message in messages %}{% if message.role == 'user' %}[INST] {{ message.content }} [/INST]{% elif message.role == 'assistant' %}{{ message.content }}</s>{% endif %}{% endfor %}",
  )
}

///|
/// Gemma chat template preset (`<start_of_turn>role\ncontent<end_of_turn>\n`).
pub fn gemma() -> ChatTemplate {
  ChatTemplate::compile(
    "{{ bos_token }}{% for message in messages %}<start_of_turn>{{ message.role }}\n{{ message.content }}<end_of_turn>\n{% endfor %}{% if add_generation_prompt %}<start_of_turn>model\n{% endif %}",
  )
}

///|
/// Harmony chat template preset (`<|start|>role<|message|>content<|end|>`).
pub fn harmony() -> ChatTemplate {
  ChatTemplate::compile(
    "{% for message in messages %}<|start|>{{ message.role }}<|message|>{{ message.content }}<|end|>{% endfor %}{% if add_generation_prompt %}<|start|>assistant<|message|>{% endif %}",
  )
}

///|
/// One-shot convenience helper: compile and render `template` on `messages`.
pub fn apply_chat_template(
  template : String,
  messages : Array[ChatMsg],
  options~ : ChatOptions = default_options,
) -> String raise @refused.Refused {
  ChatTemplate::compile(template).render(messages, options~)
}
