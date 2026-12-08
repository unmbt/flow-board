///|
pub fn timezone_offset_minutes(tz : String) -> Int64 {
  match tz {
    "Asia/Shanghai" | "Asia/Taipei" | "Asia/Singapore" | "Asia/Hong_Kong" =>
      480L
    "Asia/Tokyo" | "Asia/Seoul" => 540L
    "UTC" | "Etc/UTC" | "Europe/London" => 0L
    "America/New_York" => -300L
    "America/Los_Angeles" => -480L
    _ => 480L
  }
}

///|
fn pad2(n : Int64) -> String {
  if n < 10L {
    "0\{n}"
  } else {
    "\{n}"
  }
}

///|
fn pad4(n : Int64) -> String {
  if n < 10L {
    "000\{n}"
  } else if n < 100L {
    "00\{n}"
  } else if n < 1000L {
    "0\{n}"
  } else {
    "\{n}"
  }
}

///|
fn floor_div(a : Int64, b : Int64) -> Int64 {
  if a >= 0L {
    a / b
  } else {
    (a - b + 1L) / b
  }
}

///|
/// Howard Hinnant's civil_from_days algorithm: converts epoch days to (year, month 1..12, day 1..31).
fn civil_from_days(z_in : Int64) -> (Int64, Int64, Int64) {
  let z = z_in + 719468L
  let era = floor_div(z, 146097L)
  let doe = z - era * 146097L
  let yoe = (doe - doe / 1460L + doe / 36524L - doe / 146096L) / 365L
  let y = yoe + era * 400L
  let doy = doe - (365L * yoe + yoe / 4L - yoe / 100L)
  let mp = (5L * doy + 2L) / 153L
  let d = doy - (153L * mp + 2L) / 5L + 1L
  let m = mp + (if mp < 10L { 3L } else { -9L })
  let final_y = y + (if m <= 2L { 1L } else { 0L })
  (final_y, m, d)
}

///|
fn days_from_civil(y_in : Int64, m : Int64, d : Int64) -> Int64 {
  let y = y_in - (if m <= 2L { 1L } else { 0L })
  let era = floor_div(y, 400L)
  let yoe = y - era * 400L
  let doy = (153L * (m + (if m > 2L { -3L } else { 9L })) + 2L) / 5L + d - 1L
  let doe = yoe * 365L + yoe / 4L - yoe / 100L + doy
  era * 146097L + doe - 719468L
}

///|
pub fn ms_to_ymd(ms : Int64, tz_offset_mins~ : Int64 = 480L) -> String {
  let local_ms = ms + tz_offset_mins * 60000L
  let days = floor_div(local_ms, 86400000L)
  let (y, m, d) = civil_from_days(days)
  "\{pad4(y)}-\{pad2(m)}-\{pad2(d)}"
}

///|
pub fn parse_ymd(ymd : String) -> (Int64, Int64, Int64)? {
  if ymd.length() != 10 {
    return None
  }
  if ymd.code_unit_at(4) != '-' || ymd.code_unit_at(7) != '-' {
    return None
  }
  let y = @string.parse_int64(ymd[0:4]) catch { _ => return None }
  let m = @string.parse_int64(ymd[5:7]) catch { _ => return None }
  let d = @string.parse_int64(ymd[8:10]) catch { _ => return None }
  if m < 1L || m > 12L || d < 1L || d > 31L {
    return None
  }
  Some((y, m, d))
}

///|
/// Returns `[day_start_utc_ms, day_end_utc_ms)` for a given `YYYY-MM-DD` in the user's timezone.
pub fn ymd_to_day_bounds_ms(
  ymd : String,
  tz_offset_mins~ : Int64 = 480L,
) -> (Int64, Int64)? {
  match parse_ymd(ymd) {
    None => None
    Some((y, m, d)) => {
      let days = days_from_civil(y, m, d)
      let start_utc = days * 86400000L - tz_offset_mins * 60000L
      Some((start_utc, start_utc + 86400000L))
    }
  }
}

///|
pub fn add_days_ymd(ymd : String, delta : Int32) -> String? {
  match parse_ymd(ymd) {
    None => None
    Some((y, m, d)) => {
      let days = days_from_civil(y, m, d) + delta.to_int64()
      let (ny, nm, nd) = civil_from_days(days)
      Some("\{pad4(ny)}-\{pad2(nm)}-\{pad2(nd)}")
    }
  }
}
