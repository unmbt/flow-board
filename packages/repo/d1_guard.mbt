///|
fn is_d1_guard_read_only_sql(sql : String) -> Bool {
  let upper = sql.to_upper()
  if upper.contains("RETURNING") {
    return false
  }
  let trimmed = upper.trim()
  trimmed.has_prefix("SELECT") ||
  trimmed.has_prefix("WITH") ||
  trimmed.has_prefix("EXPLAIN")
}

///|
/// Simulates Cloudflare D1's buffered batch constraints over any `SqlDriver`
/// (typically `SqliteDriver::open_memory()`) so `moon test` catches D1-incompatible SQL:
/// - >100 bound parameters per statement
/// - write/RETURNING queries via `query_rows` inside a transaction
/// - interactive read-after-write inside a transaction
/// - buffered `execute` returning `rows_affected = 0L` before `commit()`
pub struct D1GuardDriver {
  inner : &@driver.SqlDriver
}

///|
pub fn D1GuardDriver::new(inner : &@driver.SqlDriver) -> D1GuardDriver {
  { inner, }
}

///|
priv struct D1GuardTx {
  inner : &@driver.SqlDriver
  mut closed : Bool
  staged : Array[(String, Array[@orm_schema.SqlValue])]
  savepoints : Array[(String, Int32)]
}

///|
fn check_bind_limit(
  params : Array[@orm_schema.SqlValue],
) -> Unit raise @codec.DataError {
  if params.length() > 100 {
    raise @codec.DataError::BackendError(
      code="D1_MAX_BIND_PARAMS_EXCEEDED",
      message="D1 allows at most 100 bound parameters per statement, got \{params.length()}",
    )
  }
}

///|
impl @driver.SqlTx for D1GuardTx with fn dialect(_self) -> @dialect.DialectKind {
  @dialect.DialectKind::Sqlite
}

///|
impl @driver.SqlTx for D1GuardTx with fn is_buffered_batch(_self) -> Bool {
  true
}

///|
impl @driver.SqlTx for D1GuardTx with fn max_bind_params(_self) -> Int32 {
  100
}

///|
impl @driver.SqlTx for D1GuardTx with fn query_rows(self, sql, params) -> Array[
  @orm_schema.SqlRow,
] raise @codec.DataError {
  if self.closed {
    raise @codec.DataError::TxAlreadyClosed
  }
  check_bind_limit(params)
  if !is_d1_guard_read_only_sql(sql) {
    raise @codec.DataError::BackendError(
      code="D1_WRITE_QUERY_IN_TX_UNSUPPORTED",
      message="D1Guard: write/RETURNING query_rows inside tx is forbidden: \{sql}",
    )
  }
  if !self.staged.is_empty() {
    raise @codec.DataError::BackendError(
      code="D1_INTERACTIVE_TX_UNSUPPORTED",
      message="D1Guard: interactive read after uncommitted write inside tx is forbidden: \{sql}",
    )
  }
  self.inner.query_rows(sql, params)
}

///|
impl @driver.SqlTx for D1GuardTx with fn execute(self, sql, params) -> @driver.ExecResult raise @codec.DataError {
  if self.closed {
    raise @codec.DataError::TxAlreadyClosed
  }
  check_bind_limit(params)
  self.staged.push((sql, params.copy()))
  @driver.ExecResult::ExecResult(rows_affected=0L)
}

///|
impl @driver.SqlTx for D1GuardTx with fn savepoint(self, name) -> Unit raise @codec.DataError {
  if self.closed {
    raise @codec.DataError::TxAlreadyClosed
  }
  self.savepoints.push((name, self.staged.length()))
}

///|
impl @driver.SqlTx for D1GuardTx with fn release_savepoint(self, name) -> Unit raise @codec.DataError {
  if self.closed {
    raise @codec.DataError::TxAlreadyClosed
  }
  let mut idx = self.savepoints.length() - 1
  while idx >= 0 {
    if self.savepoints[idx].0 == name {
      while self.savepoints.length() > idx {
        ignore(self.savepoints.pop())
      }
      return
    }
    idx -= 1
  }
  raise @codec.DataError::BackendError(
    code="D1_NO_SUCH_SAVEPOINT",
    message="no such savepoint: \{name}",
  )
}

///|
impl @driver.SqlTx for D1GuardTx with fn rollback_to_savepoint(self, name) -> Unit raise @codec.DataError {
  if self.closed {
    raise @codec.DataError::TxAlreadyClosed
  }
  let mut idx = self.savepoints.length() - 1
  while idx >= 0 {
    if self.savepoints[idx].0 == name {
      let wm = self.savepoints[idx].1
      while self.staged.length() > wm {
        ignore(self.staged.pop())
      }
      while self.savepoints.length() > idx + 1 {
        ignore(self.savepoints.pop())
      }
      return
    }
    idx -= 1
  }
  raise @codec.DataError::BackendError(
    code="D1_NO_SUCH_SAVEPOINT",
    message="no such savepoint: \{name}",
  )
}

///|
impl @driver.SqlTx for D1GuardTx with fn commit(self) -> Unit raise @codec.DataError {
  if self.closed {
    raise @codec.DataError::TxAlreadyClosed
  }
  self.closed = true
  let batch = self.staged.copy()
  self.staged.clear()
  self.savepoints.clear()
  if batch.is_empty() {
    return
  }
  let real_tx = self.inner.begin_tx()
  let mut committed = false
  defer (if !committed {
    @async.protect_from_cancel(() => real_tx.rollback()) catch {
      _ => ()
    }
  })
  for item in batch {
    let _ = real_tx.execute(item.0, item.1)
  }
  real_tx.commit()
  committed = true
}

///|
impl @driver.SqlTx for D1GuardTx with fn rollback(self) -> Unit raise @codec.DataError {
  if self.closed {
    return
  }
  self.closed = true
  self.staged.clear()
  self.savepoints.clear()
}

///|
pub impl @driver.SqlDriver for D1GuardDriver with fn dialect(_self) -> @dialect.DialectKind {
  @dialect.DialectKind::Sqlite
}

///|
pub impl @driver.SqlDriver for D1GuardDriver with fn max_bind_params(_self) -> Int32 {
  100
}

///|
pub impl @driver.SqlDriver for D1GuardDriver with fn query_rows(
  self,
  sql,
  params,
) -> Array[@orm_schema.SqlRow] raise @codec.DataError {
  check_bind_limit(params)
  self.inner.query_rows(sql, params)
}

///|
pub impl @driver.SqlDriver for D1GuardDriver with fn execute(self, sql, params) -> @driver.ExecResult raise @codec.DataError {
  check_bind_limit(params)
  self.inner.execute(sql, params)
}

///|
pub impl @driver.SqlDriver for D1GuardDriver with fn begin_tx(self) -> &@driver.SqlTx raise @codec.DataError {
  let tx : D1GuardTx = {
    inner: self.inner,
    closed: false,
    staged: [],
    savepoints: [],
  }
  tx as &@driver.SqlTx
}
