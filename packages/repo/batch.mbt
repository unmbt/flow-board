///|
/// Splits an array of IDs into chunks of at most `max_chunk` (default 80)
/// so SQL queries never exceed Cloudflare D1's hard 100-parameter ceiling.
pub fn chunk_ids(
  ids : Array[String],
  max_chunk~ : Int32 = 80,
) -> Array[Array[String]] {
  let cap = if max_chunk <= 0 { 80 } else { max_chunk }
  let out : Array[Array[String]] = []
  let mut i = 0
  while i < ids.length() {
    let chunk : Array[String] = []
    let mut j = 0
    while j < cap && i + j < ids.length() {
      chunk.push(ids[i + j])
      j = j + 1
    }
    out.push(chunk)
    i = i + j
  }
  out
}

///|
/// Generates `?, ?, ...` SQL placeholders for `count` positional arguments.
pub fn sql_placeholders(count : Int32) -> String {
  if count <= 0 {
    return ""
  }
  let sb = StringBuilder(capacity=count * 3)
  let mut i = 0
  while i < count {
    if i > 0 {
      sb.write_string(", ")
    }
    sb.write_char('?')
    i = i + 1
  }
  sb.to_string()
}

///|
/// Converts an array of strings into positional `SqlValue::Text` arguments.
pub fn text_params(values : Array[String]) -> Array[@orm_schema.SqlValue] {
  values.map(v => @orm_schema.SqlValue::Text(v))
}
