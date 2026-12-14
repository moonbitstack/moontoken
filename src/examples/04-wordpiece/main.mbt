///|
fn main {
  let vocab : Map[String, Int32] = {
    "[UNK]": 0,
    "hello": 1,
    "moon": 2,
    "##bit": 3,
    "!": 4,
  }
  let tok = @moontoken.Tokenizer::wordpiece(vocab~, split=@split.Bert) catch {
    _ => abort("wordpiece failed")
  }
  let ids = tok.encode("hello moonbit!") catch { _ => abort("encode failed") }
  let text = tok.decode(ids) catch { _ => abort("decode failed") }
  println("moontoken 04-wordpiece: count=\{ids.length()} text=\{text}")
}
