///|
priv struct MockSsrEngine {}

///|
impl @ssr.SsrEngine for MockSsrEngine with fn engine_name(_self) -> String {
  "mock-ssr"
}

///|
impl @ssr.SsrEngine for MockSsrEngine with fn render(
  _self,
  req : @http.Request,
  ctx : @ssr.SsrRenderContext,
) -> @http.Response raise @ssr.SsrError {
  let sub_req = @http.Request::Request(
    meth=@http.Method::Get,
    url="http://ciallo.internal/api/v1/health",
  ) catch {
    _ => raise @ssr.SsrError::UpstreamFailure("invalid loopback url")
  }
  let resp = (ctx.loopback_fetch)(sub_req)
  let health_json = resp.body.read_all_text() catch { _ => "{}" }
  let html = "<!doctype html><html><body><main data-path=\"\{req.url.path}\">\{health_json}</main></body></html>"
  let hdrs = @http.Headers::Headers()
  hdrs.set("content-type", "text/html; charset=utf-8")
  @http.Response::Response(
    status=200,
    headers=hdrs,
    body=@http.Body::Text(html),
  )
}

///|
async test "Phase 0 app wiring: health, loopback SSR, openapi sync, and RFC 9457 API 404" {
  let sqlite = @driver_sqlite.SqliteDriver::open_memory()
  defer @async.protect_from_cancel(() => sqlite.close())
  let guard_drv = @repo.D1GuardDriver::new(sqlite as &@driver.SqlDriver)
  let _ = @migrate.apply_migrations(
    guard_drv as &@driver.SqlDriver,
    @repo.flowboard_migrations(),
  )
  let db = @orm_query.Db::Db(guard_drv as &@driver.SqlDriver)
  let app = @app.build_app(
    config=@app.AppConfig::AppConfig(runtime_name="test-d1-guard"),
    db~,
    ssr_engine=MockSsrEngine::{ },
  )
  let client = @ciallo_testing.TestClient::TestClient(app)

  let health_resp = client.get("/api/v1/health")
  assert_eq(health_resp.status, 200)
  let health_body = health_resp.body.read_all_text()
  assert_true(health_body.contains("test-d1-guard"))

  let ssr_resp = client.get("/")
  assert_eq(ssr_resp.status, 200)
  let ssr_body = ssr_resp.body.read_all_text()
  assert_true(ssr_body.contains("flow-board"))

  let not_found_resp = client.get("/api/v1/nonexistent")
  assert_eq(not_found_resp.status, 404)
  let nf_body = not_found_resp.body.read_all_text()
  assert_true(nf_body.contains("NOT_FOUND") || nf_body.contains("404"))

  // Sync OpenAPI snapshot to workspace root openapi.json
  let api_only = @ciallo.App::App().mount(
    "/api/v1",
    @app.build_api_subapp(runtime_name="flow-board"),
  )
  @ciallo_testing.sync_openapi(api_only, @app.api_info(), "openapi.json")
}
