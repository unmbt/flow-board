///|
priv struct Phase6DummySsr {}

///|
impl @ssr.SsrEngine for Phase6DummySsr with fn engine_name(_self) -> String {
  "phase6-dummy-ssr"
}

///|
impl @ssr.SsrEngine for Phase6DummySsr with fn render(
  _self,
  _req : @http.Request,
  _ctx : @ssr.SsrRenderContext,
) -> @http.Response raise @ssr.SsrError {
  @http.Response::text("<html>ok</html>")
}

///|
async test "Phase 6A: Batch update across >80 tasks under D1GuardDriver + RBAC isolation" {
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
    config=@app.AppConfig::AppConfig(runtime_name="p6-test", clock~),
    db~,
    ssr_engine=Phase6DummySsr::{ },
  )

  let owner = @ciallo_testing.TestClient::TestClient(app)
  let viewer = @ciallo_testing.TestClient::TestClient(app)

  let h_o = fetch_csrf_headers(owner)
  assert_eq(
    owner.post_json(
      "/api/v1/auth/register",
      @json.parse(
        "{\"email\":\"p6o@example.com\",\"password\":\"secret123\",\"display_name\":\"P6O\"}",
      ),
      headers=h_o,
    ).status,
    201,
  )
  let boot_o : @contract.BootstrapResp = @json.from_json(
    @json.parse(owner.get("/api/v1/bootstrap").body.read_all_text()[:]),
  )
  let hdr_o = @http.Headers::Headers()
  hdr_o.set("x-csrf-token", boot_o.csrf_token)
  let proj_id = boot_o.shared_projects[0].id
  let inbox_id = boot_o.inbox_project_id

  let h_v = fetch_csrf_headers(viewer)
  assert_eq(
    viewer.post_json(
      "/api/v1/auth/register",
      @json.parse(
        "{\"email\":\"p6v@example.com\",\"password\":\"secret123\",\"display_name\":\"P6V\"}",
      ),
      headers=h_v,
    ).status,
    201,
  )
  let boot_v : @contract.BootstrapResp = @json.from_json(
    @json.parse(viewer.get("/api/v1/bootstrap").body.read_all_text()[:]),
  )
  let hdr_v = @http.Headers::Headers()
  hdr_v.set("x-csrf-token", boot_v.csrf_token)

  // Invite viewer
  let inv : @contract.InviteDto = @json.from_json(
    @json.parse(
      owner.post_json(
        "/api/v1/projects/\{proj_id}/invites",
        @json.parse(
          "{\"kind\":\"link\",\"preset_role\":\"viewer\",\"requires_approval\":false}",
        ),
        headers=hdr_o,
      ).body.read_all_text()[:],
    ),
  )
  assert_eq(
    viewer.post_json(
      "/api/v1/invites/\{inv.token}/accept",
      Json::null(),
      headers=hdr_v,
    ).status,
    200,
  )

  let board : @contract.ProjectBoardResp = @json.from_json(
    @json.parse(
      owner.get("/api/v1/projects/\{proj_id}/board").body.read_all_text()[:],
    ),
  )
  let col_todo = board.columns[0].id
  let col_doing = board.columns[1].id

  let tag : @contract.TagDto = @json.from_json(
    @json.parse(
      owner.post_json(
        "/api/v1/projects/\{proj_id}/tags",
        @json.parse("{\"name\":\"BatchTag\",\"color\":\"#EF4444\"}"),
        headers=hdr_o,
      ).body.read_all_text()[:],
    ),
  )

  // Seed 95 tasks directly (>80 D1 cap)
  let ids : Array[String] = []
  let due_0 = @repo.now_ms(clock) + 86400_000L
  for i in 0..<95 {
    let tid = @repo.next_ulid(clock)
    ids.push(tid)
    @repo.create_task_tx(
      db,
      task_id=tid,
      project_id=proj_id,
      column_id=col_todo,
      title="Batch-\{i}",
      description_md="",
      priority=3,
      due_at=Some(due_0),
      remind_at=None,
      planned_today_date=None,
      completed_at=None,
      position="m\{i}",
      creator_id=boot_o.user.id,
      assignee_ids=[],
      tag_ids=[],
      activity_id=@repo.next_ulid(clock),
      notif_ids=[],
      now_ms=@repo.now_ms(clock),
    )
  }
  let ids_json = ToJson::to_json(ids).stringify()

  // Viewer cannot batch edit
  assert_eq(
    viewer.post_json(
      "/api/v1/tasks/batch",
      @json.parse(
        "{\"task_ids\":\{ids_json},\"op\":\"shift_due_days\",\"shift_days\":2}",
      ),
      headers=hdr_v,
    ).status,
    403,
  )

  // Owner batch shift_due_days, assign, add_tags, move_column, archive
  let r1 = owner.post_json(
    "/api/v1/tasks/batch",
    @json.parse(
      "{\"task_ids\":\{ids_json},\"op\":\"shift_due_days\",\"shift_days\":2}",
    ),
    headers=hdr_o,
  )
  assert_eq(r1.status, 200)
  let b1 : @contract.BatchTasksResp = @json.from_json(
    @json.parse(r1.body.read_all_text()[:]),
  )
  assert_eq(b1.updated_count, 95)

  assert_eq(
    owner.post_json(
      "/api/v1/tasks/batch",
      @json.parse(
        "{\"task_ids\":\{ids_json},\"op\":\"assign\",\"assignee_id\":\"\{boot_o.user.id}\"}",
      ),
      headers=hdr_o,
    ).status,
    200,
  )
  assert_eq(
    owner.post_json(
      "/api/v1/tasks/batch",
      @json.parse(
        "{\"task_ids\":\{ids_json},\"op\":\"add_tags\",\"tag_ids\":[\"\{tag.id}\"]}",
      ),
      headers=hdr_o,
    ).status,
    200,
  )
  assert_eq(
    owner.post_json(
      "/api/v1/tasks/batch",
      @json.parse(
        "{\"task_ids\":\{ids_json},\"op\":\"move_column\",\"target_column_id\":\"\{col_doing}\"}",
      ),
      headers=hdr_o,
    ).status,
    200,
  )

  let board_after : @contract.ProjectBoardResp = @json.from_json(
    @json.parse(
      owner.get("/api/v1/projects/\{proj_id}/board").body.read_all_text()[:],
    ),
  )
  let mut moved_cnt = 0
  for t in board_after.tasks {
    if t.title.has_prefix("Batch-") &&
      t.column_id == col_doing &&
      t.tags.length() == 1 {
      moved_cnt = moved_cnt + 1
    }
  }
  assert_eq(moved_cnt, 95)

  // Cross-project move_column must be rejected (Inbox + Shared mixed)
  let inbox_t : @contract.TaskCardDto = @json.from_json(
    @json.parse(
      owner.post_json(
        "/api/v1/projects/\{inbox_id}/tasks",
        @json.parse("{\"title\":\"Private\"}"),
        headers=hdr_o,
      ).body.read_all_text()[:],
    ),
  )
  assert_eq(
    owner.post_json(
      "/api/v1/tasks/batch",
      @json.parse(
        "{\"task_ids\":[\"\{ids[0]}\",\"\{inbox_t.id}\"],\"op\":\"move_column\",\"target_column_id\":\"\{col_doing}\"}",
      ),
      headers=hdr_o,
    ).status,
    400,
  )

  assert_eq(
    owner.post_json(
      "/api/v1/tasks/batch",
      @json.parse(
        "{\"task_ids\":\{ids_json},\"op\":\"archive\",\"archived\":true}",
      ),
      headers=hdr_o,
    ).status,
    200,
  )
}
