///|
let shared_ulid_gen : Ref[@ciallo_id.UlidGenerator?] = { val: None, }

///|
pub fn now_ms(clock : &@runtime.Clock) -> Int64 {
  clock.now_ms()
}

///|
pub fn next_ulid(clock : &@runtime.Clock) -> String {
  let gen = match shared_ulid_gen.val {
    Some(g) => g
    None => {
      let g = @ciallo_id.UlidGenerator::UlidGenerator(now_ms=() => {
        clock.now_ms()
      })
      shared_ulid_gen.val = Some(g)
      g
    }
  }
  gen.next().to_string()
}

///|
pub fn bool_to_i32(v : Bool) -> Int32 {
  if v {
    1
  } else {
    0
  }
}

///|
#callsite(autofill(loc))
pub async fn exec_query(
  db : @orm_query.Db,
  sql : String,
  params : Array[@orm_schema.SqlValue],
  loc~ : SourceLoc,
) -> Array[@orm_schema.SqlRow] raise @codec.DataError {
  db.exec_query_rows(sql, params, loc)
}

///|
#callsite(autofill(loc))
pub async fn exec_mutate(
  db : @orm_query.Db,
  sql : String,
  params : Array[@orm_schema.SqlValue],
  loc~ : SourceLoc,
) -> @driver.ExecResult raise @codec.DataError {
  db.exec_mutate(sql, params, loc)
}
