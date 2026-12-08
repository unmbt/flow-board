///|
priv struct Phase2DummySsr {}

///|
impl @ssr.SsrEngine for Phase2DummySsr with fn engine_name(_self) -> String {
  "phase2-dummy-ssr"
}

///|
impl @ssr.SsrEngine for Phase2DummySsr with fn render(
  _self,
  _req : @http.Request,
  _ctx : @ssr.SsrRenderContext,
) -> @http.Response raise @ssr.SsrError {
  @http.Response::text("<html>ok</html>")
}

///|
async test "Phase 2: Templates (4), custom columns, WIP nullable, tags, board filters, preferences under D1GuardDriver" {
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
    config=@app.AppConfig::AppConfig(runtime_name="p2-test", clock~),
    db~,
    ssr_engine=Phase2DummySsr::{ },
  )
  let client = @ciallo_testing.TestClient::TestClient(app)

  let h0 = fetch_csrf_headers(client)
  assert_eq(
    client.post_json(
      "/api/v1/auth/register",
      @json.parse(
        "{\"email\":\"p2@example.com\",\"password\":\"secret123\",\"display_name\":\"P2\"}",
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

  // 1. Templates list
  let tpls : @contract.TemplateListResp = @json.from_json(
    @json.parse(client.get("/api/v1/templates").body.read_all_text()[:]),
  )
  assert_eq(tpls.templates.length(), 4)

  // 2. Create project with each template
  for key in ["agile", "marketing", "content", "blank"] {
    let resp = client.post_json(
      "/api/v1/projects",
      @json.parse(
        "{\"kind\":\"shared\",\"name\":\"Proj-\{key}\",\"template_key\":\"\{key}\"}",
      ),
      headers=hdrs,
    )
    assert_eq(resp.status, 201)
  }

  // Verify agile project has 5 columns with WIP=3 on "开发中" and 2 starter tasks
  let boot2 : @contract.BootstrapResp = @json.from_json(
    @json.parse(client.get("/api/v1/bootstrap").body.read_all_text()[:]),
  )
  let mut agile_id = ""
  for p in boot2.shared_projects {
    if p.name == "Proj-agile" {
      agile_id = p.id
    }
  }
  assert_true(!agile_id.is_empty())

  let board : @contract.ProjectBoardResp = @json.from_json(
    @json.parse(
      client.get("/api/v1/projects/\{agile_id}/board?sort=priority").body.read_all_text()[:],
    ),
  )
  assert_eq(board.columns.length(), 5)
  assert_eq(board.tasks.length(), 2)
  assert_eq(board.columns[2].wip_limit, @schema.Nullable::Value(3))

  // 3. Create custom column, update WIP to null, create/update/delete tag
  let col_resp = client.post_json(
    "/api/v1/projects/\{agile_id}/columns",
    @json.parse("{\"name\":\"设计评审\",\"wip_limit\":2}"),
    headers=hdrs,
  )
  assert_eq(col_resp.status, 201)
  let new_col : @contract.ColumnDto = @json.from_json(
    @json.parse(col_resp.body.read_all_text()[:]),
  )
  let clear_wip = client.patch_json(
    "/api/v1/columns/\{new_col.id}",
    @json.parse("{\"wip_limit\":null,\"name\":\"UX评审\"}"),
    headers=hdrs,
  )
  assert_eq(clear_wip.status, 200)
  let updated_col : @contract.ColumnDto = @json.from_json(
    @json.parse(clear_wip.body.read_all_text()[:]),
  )
  assert_eq(updated_col.name, "UX评审")
  assert_eq(updated_col.wip_limit, @schema.Nullable::Null)

  let tag_resp = client.post_json(
    "/api/v1/projects/\{agile_id}/tags",
    @json.parse("{\"name\":\"客户反馈\",\"color\":\"#EC4899\"}"),
    headers=hdrs,
  )
  assert_eq(tag_resp.status, 201)
  let created_tag : @contract.TagDto = @json.from_json(
    @json.parse(tag_resp.body.read_all_text()[:]),
  )
  assert_eq(
    client.patch_json(
      "/api/v1/tags/\{created_tag.id}",
      @json.parse("{\"name\":\"VIP反馈\"}"),
      headers=hdrs,
    ).status,
    200,
  )
  assert_eq(
    client.delete("/api/v1/tags/\{created_tag.id}", headers=hdrs).status,
    204,
  )

  // 4. Preferences + Inbox deletion guard
  assert_eq(
    client.patch_json(
      "/api/v1/projects/\{agile_id}/preferences",
      @json.parse("{\"is_starred\":true,\"is_pinned\":true}"),
      headers=hdrs,
    ).status,
    204,
  )
  assert_eq(
    client.delete("/api/v1/projects/\{boot2.inbox_project_id}", headers=hdrs).status,
    400,
  )
  assert_eq(
    client.delete("/api/v1/projects/\{agile_id}", headers=hdrs).status,
    200,
  )
}
