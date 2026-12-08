///|
let rank_alphabet : String = "0123456789ABCDEFGHIJKLMNOPQRSTUVWXYZabcdefghijklmnopqrstuvwxyz"

///|
fn char_to_rank_digit(ch : UInt16) -> Int32 {
  if ch >= '0' && ch <= '9' {
    ch.to_int() - '0'.to_int()
  } else if ch >= 'A' && ch <= 'Z' {
    10 + (ch.to_int() - 'A'.to_int())
  } else if ch >= 'a' && ch <= 'z' {
    36 + (ch.to_int() - 'a'.to_int())
  } else {
    30
  }
}

///|
fn rank_digit_to_char(d : Int32) -> Char {
  let clamped = if d < 0 { 0 } else if d > 61 { 61 } else { d }
  Int32::unsafe_to_char(rank_alphabet.code_unit_at(clamped).to_int())
}

///|
/// Pure lexicographical string comparison matching SQLite `ORDER BY col ASC` (unlike MoonBit's shortlex `String::compare`).
pub fn lex_compare(a : String, b : String) -> Int32 {
  let min_len = if a.length() < b.length() { a.length() } else { b.length() }
  for i in 0..<min_len {
    let ca = a.code_unit_at(i).to_int()
    let cb = b.code_unit_at(i).to_int()
    if ca < cb {
      return -1
    }
    if ca > cb {
      return 1
    }
  }
  if a.length() < b.length() {
    -1
  } else if a.length() > b.length() {
    1
  } else {
    0
  }
}

///|
pub fn rank_initial() -> String {
  "U"
}

///|
/// Computes a lexicographically ordered base-62 fractional-index string strictly between
/// `prev` and `next` (`prev < out < next`).
pub fn rank_between(prev : String?, next : String?) -> String {
  match (prev, next) {
    (None, None) => rank_initial()
    (Some(p), None) => {
      if p.is_empty() {
        return rank_initial()
      }
      let last = char_to_rank_digit(p.code_unit_at(p.length() - 1))
      if last < 56 {
        let head = p[:p.length() - 1].to_owned()
        let next_d = last + (62 - last) / 2
        let ch = rank_digit_to_char(
          if next_d <= last {
            last + 1
          } else {
            next_d
          },
        )
        "\{head}\{ch}"
      } else {
        "\{p}U"
      }
    }
    (None, Some(n)) => {
      if n.is_empty() {
        return "0U"
      }
      let mut i = 0
      while i < n.length() {
        let d = char_to_rank_digit(n.code_unit_at(i))
        if d > 1 {
          let prefix = n[:i].to_owned()
          let mid = d / 2
          return "\{prefix}\{rank_digit_to_char(mid)}"
        } else if d == 1 {
          let prefix = n[:i].to_owned()
          return "\{prefix}0U"
        }
        i = i + 1
      }
      "00U"
    }
    (Some(p), Some(n)) => {
      if lex_compare(p, n) >= 0 {
        return rank_between(Some(p), None)
      }
      let max_len = if p.length() > n.length() {
        p.length()
      } else {
        n.length()
      }
      let sb = StringBuilder(capacity=max_len + 2)
      let mut i = 0
      while i <= max_len {
        let pd = if i < p.length() {
          char_to_rank_digit(p.code_unit_at(i))
        } else {
          0
        }
        let nd = if i < n.length() {
          char_to_rank_digit(n.code_unit_at(i))
        } else {
          61
        }
        if pd == nd {
          sb.write_char(rank_digit_to_char(pd))
          i = i + 1
        } else if nd - pd > 1 {
          let mid = pd + (nd - pd) / 2
          sb.write_char(rank_digit_to_char(mid))
          return sb.to_string()
        } else {
          // Adjacent digits (nd == pd + 1): keep pd and find something > p's suffix
          sb.write_char(rank_digit_to_char(pd))
          let mut j = i + 1
          while true {
            let p_next = if j < p.length() {
              char_to_rank_digit(p.code_unit_at(j))
            } else {
              0
            }
            if p_next < 60 {
              let mid = p_next + (62 - p_next) / 2
              sb.write_char(
                rank_digit_to_char(if mid <= p_next { p_next + 1 } else { mid }),
              )
              return sb.to_string()
            }
            sb.write_char(rank_digit_to_char(p_next))
            j = j + 1
          }
          return sb.to_string()
        }
      }
      "\{p}U"
    }
  }
}

///|
/// Generates `count` evenly spaced 4-char base-62 ranks for column/task initialization or rebalancing.
pub fn rebalance_ranks(count : Int32) -> Array[String] {
  if count <= 0 {
    return []
  }
  // Base 62^4 = 14,776,336 total slots
  let total : Int64 = 14776336L
  let step = total / (count.to_int64() + 1L)
  let eff_step = if step < 1L { 1L } else { step }
  let out : Array[String] = Array(capacity=count)
  for idx in 1..<=count {
    let mut v = eff_step * idx.to_int64()
    if v >= total {
      v = total - 1L
    }
    let d3 = (v % 62L).to_int()
    v = v / 62L
    let d2 = (v % 62L).to_int()
    v = v / 62L
    let d1 = (v % 62L).to_int()
    v = v / 62L
    let d0 = (v % 62L).to_int()
    let s = "\{rank_digit_to_char(d0)}\{rank_digit_to_char(d1)}\{rank_digit_to_char(d2)}\{rank_digit_to_char(d3)}"
    out.push(s)
  }
  out
}
