///|
priv struct Phase1DummySsr {}

///|
impl @ssr.SsrEngine for Phase1DummySsr with fn engine_name(_self) -> String {
  "phase1-dummy-ssr"
}

///|
impl @ssr.SsrEngine for Phase1DummySsr with fn render(
  _self,
  _req : @http.Request,
  _ctx : @ssr.SsrRenderContext,
) -> @http.Response raise @ssr.SsrError {
  @http.Response::text("<html>ok</html>")
}

///|
async fn fetch_csrf_headers(
  client : @ciallo_testing.TestClient,
) -> @http.Headers {
  let resp = client.get("/api/v1/auth/csrf")
  let body = resp.body.read_all_text()
  let json = @json.parse(body[:]) catch { _ => Json::null() }
  let tok = match json {
    Object(m) =>
      match m.get("csrf_token") {
        Some(String(s)) => s
        _ => ""
      }
    _ => ""
  }
  let hdrs = @http.Headers::Headers()
  hdrs.set("x-csrf-token", tok)
  hdrs
}

///|
async test "Phase 1: Auth, CSRF, Onboarding 4 cards, Focus Center & Private List isolation under D1GuardDriver" {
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
    config=@app.AppConfig::AppConfig(runtime_name="p1-test", clock~),
    db~,
    ssr_engine=Phase1DummySsr::{ },
  )

  let alice = @ciallo_testing.TestClient::TestClient(app)

  // 1. Unauthenticated bootstrap -> 401
  let unauth = alice.get("/api/v1/bootstrap")
  assert_eq(unauth.status, 401)

  // 2. Register without CSRF -> 403
  let no_csrf = alice.post_json(
    "/api/v1/auth/register",
    @json.parse(
      "{\"email\":\"alice@example.com\",\"password\":\"secret123\",\"display_name\":\"Alice\"}",
    ),
  )
  assert_eq(no_csrf.status, 403)

  // 3. Register with CSRF -> 201 + onboarding workspace
  let hdrs = fetch_csrf_headers(alice)
  let reg_resp = alice.post_json(
    "/api/v1/auth/register",
    @json.parse(
      "{\"email\":\"alice@example.com\",\"password\":\"secret123\",\"display_name\":\"Alice\"}",
    ),
    headers=hdrs,
  )
  assert_eq(reg_resp.status, 201)

  // Duplicate email -> 409
  let dup_hdrs = fetch_csrf_headers(alice)
  let dup_resp = alice.post_json(
    "/api/v1/auth/register",
    @json.parse(
      "{\"email\":\"alice@example.com\",\"password\":\"secret123\",\"display_name\":\"Alice2\"}",
    ),
    headers=dup_hdrs,
  )
  assert_eq(dup_resp.status, 409)

  // 4. Bootstrap shows Inbox + 1 shared demo project with 4 onboarding tasks
  let boot_resp = alice.get("/api/v1/bootstrap")
  assert_eq(boot_resp.status, 200)
  let boot : @contract.BootstrapResp = @json.from_json(
    @json.parse(boot_resp.body.read_all_text()[:]),
  )
  assert_eq(boot.user.email, "alice@example.com")
  assert_eq(boot.shared_projects.length(), 1)
  assert_eq(boot.shared_projects[0].open_task_count, 4)
  assert_true(!boot.inbox_project_id.is_empty())

  // Refresh CSRF after session rotation
  let csrf_hdrs = @http.Headers::Headers()
  csrf_hdrs.set("x-csrf-token", boot.csrf_token)

  // Today Focus aggregates the 2 due-today onboarding cards
  let today_resp = alice.get("/api/v1/views/today")
  assert_eq(today_resp.status, 200)
  let today_view : @contract.TodayViewResp = @json.from_json(
    @json.parse(today_resp.body.read_all_text()[:]),
  )
  assert_eq(today_view.today_due_tasks.length(), 2)

  // Inbox view loads
  let inbox_resp = alice.get("/api/v1/views/inbox")
  assert_eq(inbox_resp.status, 200)

  // Upcoming & Created-by-me load
  let up_resp = alice.get("/api/v1/views/upcoming")
  assert_eq(up_resp.status, 200)
  let created_resp = alice.get("/api/v1/views/created-by-me")
  assert_eq(created_resp.status, 200)
  let created_view : @contract.CreatedByMeResp = @json.from_json(
    @json.parse(created_resp.body.read_all_text()[:]),
  )
  assert_eq(created_view.tasks.length(), 4)

  // 5. Create private list & verify Bob cannot access it
  let priv_resp = alice.post_json(
    "/api/v1/projects",
    @json.parse("{\"kind\":\"private\",\"name\":\"私人书单\"}"),
    headers=csrf_hdrs,
  )
  assert_eq(priv_resp.status, 201)
  let priv_board : @contract.ProjectBoardResp = @json.from_json(
    @json.parse(priv_resp.body.read_all_text()[:]),
  )
  assert_eq(priv_board.project.kind, "private")

  // Bob registers and tries to read Alice's private list -> 403
  let bob = @ciallo_testing.TestClient::TestClient(app)
  let bob_hdrs = fetch_csrf_headers(bob)
  let bob_reg = bob.post_json(
    "/api/v1/auth/register",
    @json.parse(
      "{\"email\":\"bob@example.com\",\"password\":\"secret123\",\"display_name\":\"Bob\"}",
    ),
    headers=bob_hdrs,
  )
  assert_eq(bob_reg.status, 201)
  let bob_snoop = bob.get("/api/v1/projects/\{priv_board.project.id}/board")
  assert_eq(bob_snoop.status, 403)

  // 6. Logout and wrong-password login -> 401, then valid login -> 200
  let alice_csrf2 = fetch_csrf_headers(alice)
  let out_resp = alice.post_json(
    "/api/v1/auth/logout",
    Json::null(),
    headers=alice_csrf2,
  )
  assert_eq(out_resp.status, 204)
  let after_out = alice.get("/api/v1/bootstrap")
  assert_eq(after_out.status, 401)

  let bad_hdrs = fetch_csrf_headers(alice)
  let bad_login = alice.post_json(
    "/api/v1/auth/login",
    @json.parse("{\"email\":\"alice@example.com\",\"password\":\"wrong\"}"),
    headers=bad_hdrs,
  )
  assert_eq(bad_login.status, 401)

  let good_login = alice.post_json(
    "/api/v1/auth/login",
    @json.parse("{\"email\":\"alice@example.com\",\"password\":\"secret123\"}"),
    headers=bad_hdrs,
  )
  assert_eq(good_login.status, 200)
}
