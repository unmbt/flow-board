///|
priv struct Phase5DummySsr {}

///|
impl @ssr.SsrEngine for Phase5DummySsr with fn engine_name(_self) -> String {
  "phase5-dummy-ssr"
}

///|
impl @ssr.SsrEngine for Phase5DummySsr with fn render(
  _self,
  _req : @http.Request,
  _ctx : @ssr.SsrRenderContext,
) -> @http.Response raise @ssr.SsrError {
  @http.Response::text("<html>ok</html>")
}

///|
fn make_multipart_upload_req(
  url : String,
  csrf_token : String,
  filename : String,
  mime : String,
  content : Bytes,
) -> @http.Request raise {
  let boundary = "----FlowBoardBoundaryP5"
  let header_str = "--\{boundary}\r\nContent-Disposition: form-data; name=\"file\"; filename=\"\{filename}\"\r\nContent-Type: \{mime}\r\n\r\n"
  let trailer_str = "\r\n--\{boundary}--\r\n"
  let buf = @utf8.encode(header_str).to_array()
  for b in content {
    buf.push(b)
  }
  for b in @utf8.encode(trailer_str) {
    buf.push(b)
  }
  let hdrs = @http.Headers::Headers()
  hdrs.set("content-type", "multipart/form-data; boundary=\{boundary}")
  hdrs.set("x-csrf-token", csrf_token)
  hdrs.set("sec-fetch-site", "same-origin")
  @http.Request::Request(
    meth=@http.Method::Post,
    url=url[:],
    headers=hdrs,
    body=@http.Body::Bytes(Bytes::from_array(buf[:])),
  )
}

///|
async test "Phase 5: Presence leases, 423 edit lock contention/expiry, FTS5 search isolation, and attachments under D1GuardDriver" {
  let sqlite = @driver_sqlite.SqliteDriver::open_memory()
  defer @async.protect_from_cancel(() => sqlite.close())
  let guard_drv = @repo.D1GuardDriver::new(sqlite as &@driver.SqlDriver)
  let _ = @migrate.apply_migrations(
    guard_drv as &@driver.SqlDriver,
    @repo.flowboard_migrations(),
  )
  let db = @orm_query.Db::Db(guard_drv as &@driver.SqlDriver)
  let clock = @ciallo.FixedClock::FixedClock(start_micros=1765159200_000_000L)
  let blobs = @ports.MemoryBlobStore::MemoryBlobStore()
  let app = @app.build_app(
    config=@app.AppConfig::AppConfig(
      runtime_name="p5-test",
      clock~,
      blob_store=blobs as &@ports.BlobStore,
    ),
    db~,
    ssr_engine=Phase5DummySsr::{ },
  )

  let user_a = @ciallo_testing.TestClient::TestClient(app)
  let user_b = @ciallo_testing.TestClient::TestClient(app)
  let outsider = @ciallo_testing.TestClient::TestClient(app)

  let h_a = fetch_csrf_headers(user_a)
  assert_eq(
    user_a.post_json(
      "/api/v1/auth/register",
      @json.parse(
        "{\"email\":\"a5@example.com\",\"password\":\"secret123\",\"display_name\":\"Alice\"}",
      ),
      headers=h_a,
    ).status,
    201,
  )
  let boot_a : @contract.BootstrapResp = @json.from_json(
    @json.parse(user_a.get("/api/v1/bootstrap").body.read_all_text()[:]),
  )
  let hdr_a = @http.Headers::Headers()
  hdr_a.set("x-csrf-token", boot_a.csrf_token)
  let shared_id = boot_a.shared_projects[0].id
  let inbox_a = boot_a.inbox_project_id

  let h_b = fetch_csrf_headers(user_b)
  assert_eq(
    user_b.post_json(
      "/api/v1/auth/register",
      @json.parse(
        "{\"email\":\"b5@example.com\",\"password\":\"secret123\",\"display_name\":\"Bob\"}",
      ),
      headers=h_b,
    ).status,
    201,
  )
  let boot_b : @contract.BootstrapResp = @json.from_json(
    @json.parse(user_b.get("/api/v1/bootstrap").body.read_all_text()[:]),
  )
  let hdr_b = @http.Headers::Headers()
  hdr_b.set("x-csrf-token", boot_b.csrf_token)

  let h_c = fetch_csrf_headers(outsider)
  assert_eq(
    outsider.post_json(
      "/api/v1/auth/register",
      @json.parse(
        "{\"email\":\"c5@example.com\",\"password\":\"secret123\",\"display_name\":\"Eve\"}",
      ),
      headers=h_c,
    ).status,
    201,
  )
  let boot_c : @contract.BootstrapResp = @json.from_json(
    @json.parse(outsider.get("/api/v1/bootstrap").body.read_all_text()[:]),
  )
  let hdr_c = @http.Headers::Headers()
  hdr_c.set("x-csrf-token", boot_c.csrf_token)

  // Invite Bob as Member to shared_id
  let inv : @contract.InviteDto = @json.from_json(
    @json.parse(
      user_a.post_json(
        "/api/v1/projects/\{shared_id}/invites",
        @json.parse(
          "{\"kind\":\"link\",\"preset_role\":\"member\",\"requires_approval\":false}",
        ),
        headers=hdr_a,
      ).body.read_all_text()[:],
    ),
  )
  assert_eq(
    user_b.post_json(
      "/api/v1/invites/\{inv.token}/accept",
      Json::null(),
      headers=hdr_b,
    ).status,
    200,
  )

  // Create a shared task + a private Inbox task for Alice
  let t_shared : @contract.TaskCardDto = @json.from_json(
    @json.parse(
      user_a.post_json(
        "/api/v1/projects/\{shared_id}/tasks",
        @json.parse(
          "{\"title\":\"Refactor PaymentWebhook\",\"description_md\":\"检查回调签名验证流程\"}",
        ),
        headers=hdr_a,
      ).body.read_all_text()[:],
    ),
  )
  assert_eq(
    user_a.post_json(
      "/api/v1/projects/\{inbox_a}/tasks",
      @json.parse("{\"title\":\"TopSecretWalletKey Recovery\"}"),
      headers=hdr_a,
    ).status,
    201,
  )

  // 1. Presence sync heartbeat & incremental task change
  let sync_a_0 : @contract.SyncProjectResp = @json.from_json(
    @json.parse(
      user_a.post_json(
        "/api/v1/projects/\{shared_id}/sync",
        @json.parse("{\"active_task_id\":\"\{t_shared.id}\"}"),
        headers=hdr_a,
      ).body.read_all_text()[:],
    ),
  )
  assert_eq(sync_a_0.online_members.length(), 1)
  let t0_ms = sync_a_0.server_time_ms

  clock.advance(5_000_000L) // +5s: Alice still online, Bob joins presence
  let _ = user_b.patch_json(
    "/api/v1/tasks/\{t_shared.id}",
    @json.parse("{\"version\":1,\"title\":\"Refactor PaymentWebhook v2\"}"),
    headers=hdr_b,
  )
  let sync_b_1 : @contract.SyncProjectResp = @json.from_json(
    @json.parse(
      user_b.post_json(
        "/api/v1/projects/\{shared_id}/sync",
        @json.parse("{\"since_updated_at_ms\":\"\{t0_ms}\"}"),
        headers=hdr_b,
      ).body.read_all_text()[:],
    ),
  )
  assert_eq(sync_b_1.online_members.length(), 2)
  assert_eq(sync_b_1.changed_tasks.length(), 1)
  assert_eq(sync_b_1.changed_tasks[0].title, "Refactor PaymentWebhook v2")

  // 2. Edit lock: Alice acquires -> Bob gets 423 -> Bob cannot PATCH description -> Alice renews -> releases -> Bob acquires
  let lock_a_resp = user_a.post_json(
    "/api/v1/tasks/\{t_shared.id}/edit-lock/acquire",
    @json.parse("{\"lease_token\":\"tok-alice-1\"}"),
    headers=hdr_a,
  )
  assert_eq(lock_a_resp.status, 200)
  let lock_b_423 = user_b.post_json(
    "/api/v1/tasks/\{t_shared.id}/edit-lock/acquire",
    @json.parse("{\"lease_token\":\"tok-bob-1\"}"),
    headers=hdr_b,
  )
  assert_eq(lock_b_423.status, 423)

  // While Alice holds lock, Bob updating description_md gets 423
  assert_eq(
    user_b.patch_json(
      "/api/v1/tasks/\{t_shared.id}",
      @json.parse("{\"version\":2,\"description_md\":\"overwrite\"}"),
      headers=hdr_b,
    ).status,
    423,
  )

  let renew_resp : @contract.EditLockRenewResp = @json.from_json(
    @json.parse(
      user_a.post_json(
        "/api/v1/tasks/\{t_shared.id}/edit-lock/renew",
        @json.parse("{\"lease_token\":\"tok-alice-1\"}"),
        headers=hdr_a,
      ).body.read_all_text()[:],
    ),
  )
  assert_true(renew_resp.renewed)

  assert_eq(
    user_a.post_json(
      "/api/v1/tasks/\{t_shared.id}/edit-lock/release",
      @json.parse("{\"lease_token\":\"tok-alice-1\"}"),
      headers=hdr_a,
    ).status,
    204,
  )
  assert_eq(
    user_b.post_json(
      "/api/v1/tasks/\{t_shared.id}/edit-lock/acquire",
      @json.parse("{\"lease_token\":\"tok-bob-1\"}"),
      headers=hdr_b,
    ).status,
    200,
  )
  // After >45s without renew, Alice can take over expired lock
  clock.advance(50_000_000L)
  assert_eq(
    user_a.post_json(
      "/api/v1/tasks/\{t_shared.id}/edit-lock/acquire",
      @json.parse("{\"lease_token\":\"tok-alice-2\"}"),
      headers=hdr_a,
    ).status,
    200,
  )

  // 3. FTS5 search & cross-user privacy isolation
  let s_a_priv : @contract.SearchResp = @json.from_json(
    @json.parse(
      user_a.get("/api/v1/search?q=TopSecretWalletKey").body.read_all_text()[:],
    ),
  )
  assert_eq(s_a_priv.items.length(), 1)

  let s_b_priv : @contract.SearchResp = @json.from_json(
    @json.parse(
      user_b.get("/api/v1/search?q=TopSecretWalletKey").body.read_all_text()[:],
    ),
  )
  assert_eq(s_b_priv.items.length(), 0)

  let s_b_shared : @contract.SearchResp = @json.from_json(
    @json.parse(user_b.get("/api/v1/search?q=Payment").body.read_all_text()[:]),
  )
  assert_eq(s_b_shared.items.length(), 1)
  assert_eq(s_b_shared.items[0].id, t_shared.id)

  let s_b_cjk : @contract.SearchResp = @json.from_json(
    @json.parse(
      user_b.get("/api/v1/search?q=回调签名").body.read_all_text()[:],
    ),
  )
  assert_eq(s_b_cjk.items.length(), 1)

  // 4. Attachments upload/download/MIME guard/RBAC/delete
  let bad_mime_resp = user_a.request(
    make_multipart_upload_req(
      "/api/v1/tasks/\{t_shared.id}/attachments",
      boot_a.csrf_token,
      "evil.exe",
      "application/x-msdownload",
      b"MZ90",
    ),
  )
  if bad_mime_resp.status != 415 {
    fail(
      "bad_mime_resp status=\{bad_mime_resp.status} body=\{bad_mime_resp.body.read_all_text()}",
    )
  }

  let png_bytes = b"\x89PNG\r\n\x1a\nhello-flowboard"
  let up_resp = user_a.request(
    make_multipart_upload_req(
      "/api/v1/tasks/\{t_shared.id}/attachments",
      boot_a.csrf_token,
      "design-spec.png",
      "image/png",
      png_bytes,
    ),
  )
  assert_eq(up_resp.status, 201)
  let att : @contract.AttachmentDto = @json.from_json(
    @json.parse(up_resp.body.read_all_text()[:]),
  )
  assert_eq(att.file_name, "design-spec.png")

  let dl_ok = user_b.get("/api/v1/attachments/\{att.id}/download")
  assert_eq(dl_ok.status, 200)
  assert_eq(dl_ok.headers.get("x-content-type-options"), Some("nosniff"))
  assert_eq(dl_ok.body.read_all_bytes(), png_bytes)

  // Outsider Eve cannot download or delete
  assert_eq(outsider.get("/api/v1/attachments/\{att.id}/download").status, 403)
  assert_eq(
    outsider.delete("/api/v1/attachments/\{att.id}", headers=hdr_c).status,
    403,
  )
  assert_eq(
    user_a.delete("/api/v1/attachments/\{att.id}", headers=hdr_a).status,
    204,
  )
  assert_eq(user_a.get("/api/v1/attachments/\{att.id}/download").status, 404)
}
