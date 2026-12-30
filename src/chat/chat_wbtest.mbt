// Copyright 2026 Leo Cheng
// SPDX-License-Identifier: Apache-2.0

///|
test "chatml and llama3 presets render exact expected strings" {
  let msgs = [
    ChatMsg::new("system", "You are helpful."),
    ChatMsg::new("user", "Hi"),
  ]
  let cm = chatml().render(msgs)
  assert_eq(
    cm, "<|im_start|>system\nYou are helpful.<|im_end|>\n<|im_start|>user\nHi<|im_end|>\n<|im_start|>assistant\n",
  )
  let l3 = llama3().render(msgs, options={
    ..default_options,
    bos_token: "<|begin_of_text|>",
  })
  assert_true(l3.has_prefix("<|begin_of_text|><|start_header_id|>system"))
  assert_true(
    l3.has_suffix("<|start_header_id|>assistant<|end_header_id|>\n\n"),
  )
}

///|
test "qwen3 preset supports tools, tool_calls, and thinking toggle" {
  let msgs = [
    ChatMsg::new("user", "What is 2+2?"),
    ChatMsg::new("assistant", "4", thinking="add two and two", tool_calls=[
      "{\"name\":\"calc\"}",
    ]),
    ChatMsg::new("user", "Thanks"),
  ]
  let with_think = qwen3().render(msgs, options={
    ..default_options,
    tools: ["calc(expr)"],
    enable_thinking: true,
  })
  assert_true(with_think.contains("# Tools\ncalc(expr)"))
  assert_true(with_think.contains("<think>\nadd two and two\n</think>"))
  assert_true(
    with_think.contains("<tool_call>\n{\"name\":\"calc\"}\n</tool_call>"),
  )
  let no_think = qwen3().render(msgs, options={
    ..default_options,
    enable_thinking: false,
  })
  assert_false(no_think.contains("add two and two"))
  assert_true(
    no_think.has_suffix("<|im_start|>assistant\n<think>\n\n</think>\n\n"),
  )
}

///|
test "deepseek_r1, mistral, gemma, harmony presets" {
  let msgs = [ChatMsg::new("user", "Hello")]
  assert_true(
    deepseek_r1()
    .render(msgs)
    .contains("<｜User｜>Hello<｜Assistant｜><think>\n"),
  )
  assert_eq(mistral().render(msgs), "[INST] Hello [/INST]")
  assert_eq(
    gemma().render(msgs),
    "<start_of_turn>user\nHello<end_of_turn>\n<start_of_turn>model\n",
  )
  assert_eq(
    harmony().render(msgs),
    "<|start|>user<|message|>Hello<|end|><|start|>assistant<|message|>",
  )
}

///|
struct ShoutFilter {}

///|
impl TemplateFilter for ShoutFilter with fn name(_self) {
  "shout"
}

///|
impl TemplateFilter for ShoutFilter with fn apply(_self, v, _args) {
  Str(v.render().to_upper() + "!")
}

///|
test "custom TemplateFilter, loop metadata, and raise_exception" {
  let tmpl = ChatTemplate::compile(
    "{% for m in messages %}{{ loop.index0 }}:{{ m.content | shout }}{% if not loop.last %}|{% endif %}{% endfor %}",
  ).with_filter(ShoutFilter::{ })
  let out = tmpl.render([ChatMsg::new("user", "a"), ChatMsg::new("user", "b")])
  assert_eq(out, "0:A!|1:B!")
  let raised = try {
    ignore(
      apply_chat_template(
        "{% if true %}{{ raise_exception('bad role') }}{% endif %}",
        [],
      ),
    )
    false
  } catch {
    @refused.Malformed(msg, _) => msg == "bad role"
    _ => false
  }
  assert_true(raised)
}
