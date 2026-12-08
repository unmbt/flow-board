///|
priv struct Phase3DummySsr {}

///|
impl @ssr.SsrEngine for Phase3DummySsr with fn engine_name(_self) -> String {
  "phase3-dummy-ssr"
}

///|
impl @ssr.SsrEngine for Phase3DummySsr with fn render(
  _self,
  _req : @http.Request,
  _ctx : @ssr.SsrRenderContext,
) -> @http.Response raise @ssr.SsrError {
  @http.Response::text("<html>ok</html>")
}

///|
async test "Phase 3: Task lifecycle, toggle-complete roundtrip, optimistic lock 409, cross-space move, 7d collapse, restore" {
  let sqlite = @driver_sqlite.SqliteDriver::open_memory()
  defer @async.protect_from_cancel(() => sqlite.close())
  let guard_drv = @repo.D1GuardDriver::new(sqlite as &@driver.SqlDriver)
  let _ = @migrate.apply_migrations(
    guard_drv as &@driver.SqlDriver,
    @repo.flowboard_migrations(),
  )
  let db = @orm_query.Db::Db(guard_drv as &@driver.SqlDriver)
  let clock = @ciallo.FixedClock::FixedClock(start_micros=1765159200_000_000L)
  let app = @app.build_app(
    config=@app.AppConfig::AppConfig(runtime_name="p3-test", clock~),
    db~,
    ssr_engine=Phase3DummySsr::{ },
  )
  let client = @ciallo_testing.TestClient::TestClient(app)

  let h0 = fetch_csrf_headers(client)
  assert_eq(
    client.post_json(
      "/api/v1/auth/register",
      @json.parse(
        "{\"email\":\"p3@example.com\",\"password\":\"secret123\",\"display_name\":\"P3\"}",
      ),
      headers=h0,
    ).status,
    201,
  )
  let boot : @contract.BootstrapResp = @json.from_json(
    @json.parse(client.get("/api/v1/bootstrap").body.read_all_text()[:]),
  )
  let hdrs = @http.Headers::Headers()
  hdrs.set("x-csrf-token", boot.csrf_token)
  let shared_id = boot.shared_projects[0].id
  let inbox_id = boot.inbox_project_id

  let board_http = client.get("/api/v1/projects/\{shared_id}/board")
  if board_http.status != 200 {
    fail(
      "board_http failed status=\{board_http.status} body=\{board_http.body.read_all_text()}",
    )
  }
  let board : @contract.ProjectBoardResp = @json.from_json(
    @json.parse(board_http.body.read_all_text()[:]),
  )
  let col_todo = board.columns[0].id
  let col_doing = board.columns[1].id
  let col_done = board.columns[3].id

  // 1. Create task in Inbox, then move cross-space to shared project's "进行中"
  let inbox_create = client.post_json(
    "/api/v1/projects/\{inbox_id}/tasks",
    @json.parse("{\"title\":\"买牛奶\"}"),
    headers=hdrs,
  )
  assert_eq(inbox_create.status, 201)
  let milk : @contract.TaskCardDto = @json.from_json(
    @json.parse(inbox_create.body.read_all_text()[:]),
  )
  assert_eq(milk.project_id, inbox_id)

  let moved_resp = client.post_json(
    "/api/v1/tasks/\{milk.id}/move",
    @json.parse(
      "{\"target_project_id\":\"\{shared_id}\",\"target_column_id\":\"\{col_doing}\",\"version\":1}",
    ),
    headers=hdrs,
  )
  assert_eq(moved_resp.status, 200)
  let moved : @contract.TaskCardDto = @json.from_json(
    @json.parse(moved_resp.body.read_all_text()[:]),
  )
  assert_eq(moved.project_id, shared_id)
  assert_eq(moved.column_id, col_doing)
  assert_eq(moved.version, 2)

  // 2. Toggle complete -> moves to Done column; toggle uncomplete -> returns to col_doing
  let done_resp = client.post_json(
    "/api/v1/tasks/\{milk.id}/toggle-complete",
    @json.parse("{\"completed\":true,\"version\":2}"),
    headers=hdrs,
  )
  assert_eq(done_resp.status, 200)
  let done_card : @contract.TaskCardDto = @json.from_json(
    @json.parse(done_resp.body.read_all_text()[:]),
  )
  assert_eq(done_card.column_id, col_done)
  assert_true(done_card.completed_at_ms is @schema.Nullable::Value(_))

  let reopened_resp = client.post_json(
    "/api/v1/tasks/\{milk.id}/toggle-complete",
    @json.parse("{\"completed\":false,\"version\":3}"),
    headers=hdrs,
  )
  assert_eq(reopened_resp.status, 200)
  let reopened : @contract.TaskCardDto = @json.from_json(
    @json.parse(reopened_resp.body.read_all_text()[:]),
  )
  assert_eq(reopened.column_id, col_doing)
  assert_eq(reopened.completed_at_ms, @schema.Nullable::Null)

  // 3. Optimistic lock 409 on stale version
  let stale_patch = client.patch_json(
    "/api/v1/tasks/\{milk.id}",
    @json.parse("{\"version\":1,\"title\":\"stale\"}"),
    headers=hdrs,
  )
  assert_eq(stale_patch.status, 409)

  // Valid patch + planned_today_date preserves due_at_ms
  let good_patch = client.patch_json(
    "/api/v1/tasks/\{milk.id}",
    @json.parse(
      "{\"version\":4,\"title\":\"买燕麦奶\",\"due_at_ms\":\"1765500000000\",\"planned_today_date\":\"2025-12-08\"}",
    ),
    headers=hdrs,
  )
  assert_eq(good_patch.status, 200)

  // 4. Subtask + Comment + Detail
  let sub_resp = client.post_json(
    "/api/v1/tasks/\{milk.id}/subtasks",
    @json.parse("{\"title\":\"去超市\"}"),
    headers=hdrs,
  )
  assert_eq(sub_resp.status, 201)
  let sub : @contract.SubtaskDto = @json.from_json(
    @json.parse(sub_resp.body.read_all_text()[:]),
  )
  assert_eq(
    client.patch_json(
      "/api/v1/subtasks/\{sub.id}",
      @json.parse("{\"is_done\":true}"),
      headers=hdrs,
    ).status,
    200,
  )
  assert_eq(
    client.post_json(
      "/api/v1/tasks/\{milk.id}/comments",
      @json.parse("{\"body_md\":\"顺便买点水果\"}"),
      headers=hdrs,
    ).status,
    201,
  )
  let detail : @contract.TaskDetailResp = @json.from_json(
    @json.parse(client.get("/api/v1/tasks/\{milk.id}").body.read_all_text()[:]),
  )
  assert_eq(detail.task.subtask_done, 1)
  assert_eq(detail.task.subtask_total, 1)
  assert_eq(detail.comments.length(), 1)
  assert_true(detail.activities.length() >= 4)

  // 5. Soft delete + Restore (5s undo)
  assert_eq(client.delete("/api/v1/tasks/\{milk.id}", headers=hdrs).status, 200)
  assert_eq(client.get("/api/v1/tasks/\{milk.id}").status, 404)
  let restored = client.post_json(
    "/api/v1/tasks/\{milk.id}/restore",
    Json::null(),
    headers=hdrs,
  )
  assert_eq(restored.status, 200)

  // 6. 7-day auto-collapse check: create & complete a task, advance clock 8 days -> moves to archived-done
  let old_create = client.post_json(
    "/api/v1/projects/\{shared_id}/tasks",
    @json.parse("{\"title\":\"历史已完成\",\"column_id\":\"\{col_todo}\"}"),
    headers=hdrs,
  )
  let old_card : @contract.TaskCardDto = @json.from_json(
    @json.parse(old_create.body.read_all_text()[:]),
  )
  assert_eq(
    client.post_json(
      "/api/v1/tasks/\{old_card.id}/toggle-complete",
      @json.parse("{\"completed\":true,\"version\":1}"),
      headers=hdrs,
    ).status,
    200,
  )
  clock.advance(8L * 86400_000_000L)
  // Session expires after 7 days; re-authenticate after the 8-day clock jump
  let h_relogin = fetch_csrf_headers(client)
  assert_eq(
    client.post_json(
      "/api/v1/auth/login",
      @json.parse("{\"email\":\"p3@example.com\",\"password\":\"secret123\"}"),
      headers=h_relogin,
    ).status,
    200,
  )
  let board_later_http = client.get("/api/v1/projects/\{shared_id}/board")
  if board_later_http.status != 200 {
    fail(
      "board_later_http failed status=\{board_later_http.status} body=\{board_later_http.body.read_all_text()}",
    )
  }
  let board_later : @contract.ProjectBoardResp = @json.from_json(
    @json.parse(board_later_http.body.read_all_text()[:]),
  )
  assert_eq(board_later.older_done_count, 1)
  let archived_page : @schema.CursorPage[@contract.TaskCardDto] = @json.from_json(
    @json.parse(
      client.get("/api/v1/projects/\{shared_id}/archived-done").body.read_all_text()[:],
    ),
  )
  assert_eq(archived_page.items.length(), 1)
  assert_eq(archived_page.items[0].id, old_card.id)
}
