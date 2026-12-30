// Copyright 2026 Leo Cheng
// SPDX-License-Identifier: Apache-2.0

///|
/// One conversation message passed to `ChatTemplate::render`.
#derive(Eq, @debug.Debug)
pub(all) struct ChatMsg {
  role : String
  content : String
  tool_calls : Array[String]
  tool_call_id : String
  name : String
  thinking : String
}

///|
/// Construct a standard chat message with role and content.
pub fn ChatMsg::new(
  role : String,
  content : String,
  tool_calls~ : Array[String] = [],
  tool_call_id~ : String = "",
  name~ : String = "",
  thinking~ : String = "",
) -> ChatMsg {
  { role, content, tool_calls, tool_call_id, name, thinking, }
}

///|
/// Options controlling `ChatTemplate::render`.
#derive(Eq, @debug.Debug)
pub(all) struct ChatOptions {
  add_generation_prompt : Bool
  enable_thinking : Bool
  tools : Array[String]
  bos_token : String
  eos_token : String
}

///|
/// Default chat rendering options.
pub let default_options : ChatOptions = {
  add_generation_prompt: true,
  enable_thinking: true,
  tools: [],
  bos_token: "",
  eos_token: "",
}

///|
/// Open extension point for custom Jinja-style template filters.
pub(open) trait TemplateFilter {
  /// Filter name as referenced after `|`.
  fn name(Self) -> String
  /// Transform the input value with optional string arguments.
  fn apply(Self, Value, Array[Value]) -> Value raise @refused.Refused
}

///|
/// Runtime value inside the chat template evaluator.
#derive(Eq, @debug.Debug)
pub(all) enum Value {
  Null
  Bool(Bool)
  Int(Int32)
  Str(String)
  List(Array[Value])
  Dict(Map[String, Value])
}

///|
/// Convert a `Value` to its truthiness in template `if` conditions.
pub fn Value::truthy(self : Value) -> Bool {
  match self {
    Null => false
    Bool(b) => b
    Int(n) => n != 0
    Str(s) => !s.is_empty()
    List(xs) => !xs.is_empty()
    Dict(m) => !m.is_empty()
  }
}

///|
/// Render a `Value` to output template text.
pub fn Value::render(self : Value) -> String {
  match self {
    Null => ""
    Bool(b) => if b { "true" } else { "false" }
    Int(n) => n.to_string()
    Str(s) => s
    List(xs) => {
      let buf = StringBuilder()
      buf.write_char('[')
      for i = 0; i < xs.length(); i = i + 1 {
        if i > 0 {
          buf.write_string(", ")
        }
        buf.write_string(xs[i].to_json_str())
      }
      buf.write_char(']')
      buf.to_string()
    }
    Dict(m) => {
      let buf = StringBuilder()
      buf.write_char('{')
      let mut first = true
      for k, v in m {
        if !first {
          buf.write_string(", ")
        }
        first = false
        buf.write_string(@moonjson.dumps(Json::string(k)))
        buf.write_string(": ")
        buf.write_string(v.to_json_str())
      }
      buf.write_char('}')
      buf.to_string()
    }
  }
}

///|
/// Serialize a `Value` as JSON text (used by the `tojson` filter).
pub fn Value::to_json_str(self : Value) -> String {
  match self {
    Null => "null"
    Bool(b) => if b { "true" } else { "false" }
    Int(n) => n.to_string()
    Str(s) => @moonjson.dumps(Json::string(s))
    List(_) | Dict(_) => self.render()
  }
}

///|
/// Convert a `ChatMsg` into a template `Dict` value.
pub fn ChatMsg::to_value(self : ChatMsg) -> Value {
  let m : Map[String, Value] = Map([])
  m.set("role", Str(self.role))
  m.set("content", Str(self.content))
  m.set("tool_calls", List(self.tool_calls.map(fn(s) { Str(s) })))
  m.set("tool_call_id", Str(self.tool_call_id))
  m.set("name", Str(self.name))
  m.set("thinking", Str(self.thinking))
  Dict(m)
}

///|
/// Template expression AST.
pub(all) enum Expr {
  Lit(Value)
  Var(String)
  Attr(Expr, String)
  Index(Expr, Expr)
  Unary(String, Expr)
  Bin(String, Expr, Expr)
  IsTest(Expr, String, Bool)
  Filter(Expr, String, Array[Expr])
  Call(String, Array[Expr])
  ListLit(Array[Expr])
}

///|
/// Template statement AST.
pub(all) enum Node {
  Text(String)
  Output(Expr)
  If(Array[(Expr, Array[Node])], Array[Node])
  For(String, Expr, Array[Node])
  Set(String, Expr)
  Raise(Expr)
}
