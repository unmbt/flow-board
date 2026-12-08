///|
async fn open_d1_guarded_test_db() -> (
  @driver_sqlite.SqliteDriver,
  @orm_query.Db,
) {
  let sqlite = @driver_sqlite.SqliteDriver::open_memory()
  let guard_drv = @repo.D1GuardDriver::new(sqlite as &@driver.SqlDriver)
  let _ = @migrate.apply_migrations(
    guard_drv as &@driver.SqlDriver,
    @repo.flowboard_migrations(),
  ) catch {
    @migrate.MigrateError::ApplyFailed(version~, message~) =>
      abort("ApplyFailed(\{version}): \{message}")
    err => raise err
  }
  let db = @orm_query.Db::Db(guard_drv as &@driver.SqlDriver)
  (sqlite, db)
}

///|
async test "migrations 0001~0003 apply cleanly under D1GuardDriver and chunking works" {
  let (sqlite, db) = open_d1_guarded_test_db()
  defer @async.protect_from_cancel(() => sqlite.close())

  let rows : Array[@orm_schema.SqlRow] = @orm_query.raw_query(
    db, "SELECT name FROM sqlite_master WHERE type IN ('table', 'view') ORDER BY name ASC",
  )
  let names : Array[String] = []
  for r in rows {
    names.push(r.decode_by_name("name"))
  }
  assert_true(names.contains("users"))
  assert_true(names.contains("projects"))
  assert_true(names.contains("tasks"))
  assert_true(names.contains("task_search_fts"))
  assert_true(names.contains("presence_leases"))
  assert_true(names.contains("edit_locks"))

  let ids : Array[String] = []
  for i in 0..<175 {
    ids.push("id_\{i}")
  }
  let chunks = @repo.chunk_ids(ids)
  assert_eq(chunks.length(), 3)
  assert_eq(chunks[0].length(), 80)
  assert_eq(chunks[1].length(), 80)
  assert_eq(chunks[2].length(), 15)
}

///|
async test "D1GuardDriver rejects interactive read-after-write and >100 bind params" {
  let (sqlite, db) = open_d1_guarded_test_db()
  defer @async.protect_from_cancel(() => sqlite.close())

  let too_many : Array[(String, @orm_schema.SqlValue)] = []
  let ph = StringBuilder()
  for i in 0..<101 {
    let k = "p\{i}"
    if i > 0 {
      ph.write_string(", ")
    }
    ph.write_string(":\{k}")
    too_many.push((k, @orm_schema.SqlValue::Int32(i)))
  }
  let mut failed_params = false
  let _ : Array[@orm_schema.SqlRow] = @orm_query.raw_query(
    db,
    "SELECT \{ph.to_string()}",
    params=too_many,
  ) catch {
    @codec.DataError::BackendError(code="D1_MAX_BIND_PARAMS_EXCEEDED", ..) => {
      failed_params = true
      []
    }
    err => raise err
  }
  assert_true(failed_params)

  let mut failed_interactive = false
  let _ : Result[Unit, Error] = try {
    db.transaction(tx => {
      ignore(
        @orm_query.raw_exec(
          tx,
          "INSERT INTO users (id, email, password_hash, display_name, created_at, updated_at) VALUES (:id, :email, :hash, :name, :ts, :ts)",
          params=[
            ("id", @orm_schema.SqlValue::Text("u1")),
            ("email", @orm_schema.SqlValue::Text("a@b.c")),
            ("hash", @orm_schema.SqlValue::Text("h")),
            ("name", @orm_schema.SqlValue::Text("A")),
            ("ts", @orm_schema.SqlValue::Int64(1L)),
          ],
        ),
      )
      let _ : Array[@orm_schema.SqlRow] = @orm_query.raw_query(
        tx, "SELECT id FROM users",
      )
      ()
    })
    Ok(())
  } catch {
    @codec.DataError::BackendError(code="D1_INTERACTIVE_TX_UNSUPPORTED", ..) => {
      failed_interactive = true
      Ok(())
    }
    err => Err(err)
  }
  assert_true(failed_interactive)
}
