// Copyright 2026 Leo Cheng
// SPDX-License-Identifier: Apache-2.0

///|
fn eval_nodes(
  nodes : Array[Node],
  env : Map[String, Value],
  filters : Map[String, &TemplateFilter],
  out : StringBuilder,
) -> Unit raise @refused.Refused {
  for node in nodes {
    match node {
      Text(s) => out.write_string(s)
      Output(e) => out.write_string(eval_expr(e, env, filters).render())
      Set(name, e) => env.set(name, eval_expr(e, env, filters))
      Raise(e) =>
        raise @refused.Malformed(eval_expr(e, env, filters).render(), 0)
      If(branches, else_body) => {
        let mut ran = false
        for br in branches {
          if eval_expr(br.0, env, filters).truthy() {
            eval_nodes(br.1, env, filters, out)
            ran = true
            break
          }
        }
        if !ran {
          eval_nodes(else_body, env, filters, out)
        }
      }
      For(var_name, iter_expr, body) => {
        let seq = match eval_expr(iter_expr, env, filters) {
          List(xs) => xs
          _ => []
        }
        let saved_var = env.get(var_name)
        let saved_loop = env.get("loop")
        let total = seq.length()
        for i = 0; i < total; i = i + 1 {
          env.set(var_name, seq[i])
          let lp : Map[String, Value] = Map([])
          lp.set("index0", Int(i))
          lp.set("index", Int(i + 1))
          lp.set("length", Int(total))
          lp.set("first", Bool(i == 0))
          lp.set("last", Bool(i == total - 1))
          env.set("loop", Dict(lp))
          eval_nodes(body, env, filters, out)
        }
        match saved_var {
          Some(v) => env.set(var_name, v)
          None => env.remove(var_name)
        }
        match saved_loop {
          Some(v) => env.set("loop", v)
          None => env.remove("loop")
        }
      }
    }
  }
}

///|
fn eval_expr(
  expr : Expr,
  env : Map[String, Value],
  filters : Map[String, &TemplateFilter],
) -> Value raise @refused.Refused {
  match expr {
    Lit(v) => v
    Var(name) => env.get(name).unwrap_or(Null)
    ListLit(items) => {
      let out : Array[Value] = []
      for it in items {
        out.push(eval_expr(it, env, filters))
      }
      List(out)
    }
    Attr(base, name) =>
      match eval_expr(base, env, filters) {
        Dict(m) => m.get(name).unwrap_or(Null)
        _ => Null
      }
    Index(base, key) => {
      let b = eval_expr(base, env, filters)
      let k = eval_expr(key, env, filters)
      match (b, k) {
        (List(xs), Int(i)) => {
          let idx = if i < 0 { xs.length() + i } else { i }
          if idx >= 0 && idx < xs.length() {
            xs[idx]
          } else {
            Null
          }
        }
        (Dict(m), Str(s)) => m.get(s).unwrap_or(Null)
        _ => Null
      }
    }
    Unary("not", e) => Bool(!eval_expr(e, env, filters).truthy())
    Unary(_, e) => eval_expr(e, env, filters)
    IsTest(e, test_name, neg) => {
      let v = eval_expr(e, env, filters)
      let res = match test_name {
        "defined" =>
          match e {
            Var(n) => env.contains(n)
            _ => v != Null
          }
        "none" | "None" => v == Null
        "true" | "True" => v == Bool(true)
        "false" | "False" => v == Bool(false)
        _ => false
      }
      Bool(if neg { !res } else { res })
    }
    Bin(op, l, r) => {
      if op == "and" {
        let lv = eval_expr(l, env, filters)
        return if lv.truthy() { eval_expr(r, env, filters) } else { lv }
      }
      if op == "or" {
        let lv = eval_expr(l, env, filters)
        return if lv.truthy() { lv } else { eval_expr(r, env, filters) }
      }
      let lv = eval_expr(l, env, filters)
      let rv = eval_expr(r, env, filters)
      match op {
        "==" => Bool(lv == rv)
        "!=" => Bool(lv != rv)
        "+" =>
          match (lv, rv) {
            (Int(a), Int(b)) => Int(a + b)
            _ => Str(lv.render() + rv.render())
          }
        "-" =>
          match (lv, rv) {
            (Int(a), Int(b)) => Int(a - b)
            _ => Int(0)
          }
        "in" =>
          match (lv, rv) {
            (Str(sub), Str(hay)) => Bool(hay.contains(sub[:]))
            (v, List(xs)) => Bool(xs.contains(v))
            (Str(k), Dict(m)) => Bool(m.contains(k))
            _ => Bool(false)
          }
        _ => Bool(false)
      }
    }
    Call("raise_exception", args) => {
      let msg = if args.is_empty() {
        "template raised an exception"
      } else {
        eval_expr(args[0], env, filters).render()
      }
      raise @refused.Malformed(msg, 0)
    }
    Call(_, _) => Null
    Filter(target, fname, args) => {
      let val = eval_expr(target, env, filters)
      let evaled : Array[Value] = []
      for a in args {
        evaled.push(eval_expr(a, env, filters))
      }
      match filters.get(fname) {
        Some(custom) => return custom.apply(val, evaled)
        None => ()
      }
      match fname {
        "tojson" => Str(val.to_json_str())
        "trim" | "strip" => Str(val.render()[:].trim().to_owned())
        "lower" => Str(val.render().to_lower())
        "upper" => Str(val.render().to_upper())
        "length" =>
          match val {
            List(xs) => Int(xs.length())
            Str(s) => Int(s.length())
            Dict(m) => Int(m.length())
            _ => Int(0)
          }
        "replace" =>
          if evaled.length() >= 2 {
            Str(
              val
              .render()
              .replace_all(old=evaled[0].render()[:], new=evaled[1].render()[:]),
            )
          } else {
            val
          }
        "join" =>
          match val {
            List(xs) => {
              let sep = if evaled.is_empty() { "" } else { evaled[0].render() }
              let buf = StringBuilder()
              for i = 0; i < xs.length(); i = i + 1 {
                if i > 0 {
                  buf.write_string(sep)
                }
                buf.write_string(xs[i].render())
              }
              Str(buf.to_string())
            }
            _ => val
          }
        "startswith" =>
          if evaled.is_empty() {
            Bool(false)
          } else {
            Bool(val.render().has_prefix(evaled[0].render()[:]))
          }
        "endswith" =>
          if evaled.is_empty() {
            Bool(false)
          } else {
            Bool(val.render().has_suffix(evaled[0].render()[:]))
          }
        _ => val
      }
    }
  }
}
