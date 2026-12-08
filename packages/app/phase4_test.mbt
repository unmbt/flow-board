///|
priv struct Phase4DummySsr {}

///|
impl @ssr.SsrEngine for Phase4DummySsr with fn engine_name(_self) -> String {
  "phase4-dummy-ssr"
}

///|
impl @ssr.SsrEngine for Phase4DummySsr with fn render(
  _self,
  _req : @http.Request,
  _ctx : @ssr.SsrRenderContext,
) -> @http.Response raise @ssr.SsrError {
  @http.Response::text("<html>ok</html>")
}

///|
async test "Phase 4: RBAC edges, Invites & Approvals, 409 column migrate, 409 >100-task handover, 30d trash & notifications under D1GuardDriver" {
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
    config=@app.AppConfig::AppConfig(runtime_name="p4-test", clock~),
    db~,
    ssr_engine=Phase4DummySsr::{ },
  )

  let owner = @ciallo_testing.TestClient::TestClient(app)
  let member_c = @ciallo_testing.TestClient::TestClient(app)
  let viewer_c = @ciallo_testing.TestClient::TestClient(app)

  // Register Owner, Member, Viewer in isolated cookie jars
  let h_o = fetch_csrf_headers(owner)
  assert_eq(
    owner.post_json(
      "/api/v1/auth/register",
      @json.parse(
        "{\"email\":\"owner@example.com\",\"password\":\"secret123\",\"display_name\":\"Owner\"}",
      ),
      headers=h_o,
    ).status,
    201,
  )
  let owner_boot : @contract.BootstrapResp = @json.from_json(
    @json.parse(owner.get("/api/v1/bootstrap").body.read_all_text()[:]),
  )
  let hdr_o = @http.Headers::Headers()
  hdr_o.set("x-csrf-token", owner_boot.csrf_token)
  let proj_id = owner_boot.shared_projects[0].id
  let owner_uid = owner_boot.user.id

  let h_m = fetch_csrf_headers(member_c)
  assert_eq(
    member_c.post_json(
      "/api/v1/auth/register",
      @json.parse(
        "{\"email\":\"member@example.com\",\"password\":\"secret123\",\"display_name\":\"Member\"}",
      ),
      headers=h_m,
    ).status,
    201,
  )
  let m_boot : @contract.BootstrapResp = @json.from_json(
    @json.parse(member_c.get("/api/v1/bootstrap").body.read_all_text()[:]),
  )
  let hdr_m = @http.Headers::Headers()
  hdr_m.set("x-csrf-token", m_boot.csrf_token)
  let member_uid = m_boot.user.id

  let h_v = fetch_csrf_headers(viewer_c)
  assert_eq(
    viewer_c.post_json(
      "/api/v1/auth/register",
      @json.parse(
        "{\"email\":\"viewer@example.com\",\"password\":\"secret123\",\"display_name\":\"Viewer\"}",
      ),
      headers=h_v,
    ).status,
    201,
  )
  let v_boot : @contract.BootstrapResp = @json.from_json(
    @json.parse(viewer_c.get("/api/v1/bootstrap").body.read_all_text()[:]),
  )
  let hdr_v = @http.Headers::Headers()
  hdr_v.set("x-csrf-token", v_boot.csrf_token)
  let viewer_uid = v_boot.user.id

  // 1. Invite flows: link invite requiring approval for Member + direct email invite for Viewer
  let inv_link_resp = owner.post_json(
    "/api/v1/projects/\{proj_id}/invites",
    @json.parse(
      "{\"kind\":\"link\",\"preset_role\":\"member\",\"requires_approval\":true}",
    ),
    headers=hdr_o,
  )
  assert_eq(inv_link_resp.status, 201)
  let inv_link : @contract.InviteDto = @json.from_json(
    @json.parse(inv_link_resp.body.read_all_text()[:]),
  )

  let preview_pub = @ciallo_testing.TestClient::TestClient(app).get(
    "/api/v1/invites/\{inv_link.token}/preview",
  )
  assert_eq(preview_pub.status, 200)
  let preview_dto : @contract.InvitePreviewResp = @json.from_json(
    @json.parse(preview_pub.body.read_all_text()[:]),
  )
  assert_true(preview_dto.requires_approval)
  assert_true(!preview_dto.expired)

  let acc_m = member_c.post_json(
    "/api/v1/invites/\{inv_link.token}/accept",
    Json::null(),
    headers=hdr_m,
  )
  assert_eq(acc_m.status, 200)
  let acc_m_dto : @contract.AcceptInviteResp = @json.from_json(
    @json.parse(acc_m.body.read_all_text()[:]),
  )
  assert_eq(acc_m_dto.status, "pending_approval")

  let mem_list_resp : @contract.ProjectMembersResp = @json.from_json(
    @json.parse(
      owner.get("/api/v1/projects/\{proj_id}/members").body.read_all_text()[:],
    ),
  )
  assert_eq(mem_list_resp.join_requests.length(), 1)
  let req_id = mem_list_resp.join_requests[0].id
  assert_eq(
    owner.post_json(
      "/api/v1/projects/\{proj_id}/join-requests/\{req_id}/review",
      @json.parse("{\"approve\":true}"),
      headers=hdr_o,
    ).status,
    204,
  )

  // Email invite bound to viewer@example.com; wrong email gets 403
  let inv_v_resp = owner.post_json(
    "/api/v1/projects/\{proj_id}/invites",
    @json.parse(
      "{\"kind\":\"email\",\"target_email\":\"viewer@example.com\",\"preset_role\":\"viewer\",\"requires_approval\":false}",
    ),
    headers=hdr_o,
  )
  assert_eq(inv_v_resp.status, 201)
  let inv_v : @contract.InviteDto = @json.from_json(
    @json.parse(inv_v_resp.body.read_all_text()[:]),
  )
  assert_eq(
    member_c.post_json(
      "/api/v1/invites/\{inv_v.token}/accept",
      Json::null(),
      headers=hdr_m,
    ).status,
    403,
  )
  let acc_v : @contract.AcceptInviteResp = @json.from_json(
    @json.parse(
      viewer_c.post_json(
        "/api/v1/invites/\{inv_v.token}/accept",
        Json::null(),
        headers=hdr_v,
      ).body.read_all_text()[:],
    ),
  )
  assert_eq(acc_v.status, "joined")

  // 2. RBAC edges:
  // Create one task by Owner (due soon in 12h + assigned to Member), one by Member
  let board0 : @contract.ProjectBoardResp = @json.from_json(
    @json.parse(
      owner.get("/api/v1/projects/\{proj_id}/board").body.read_all_text()[:],
    ),
  )
  let col_todo = board0.columns[0].id
  let col_doing = board0.columns[1].id
  let due_soon_ms = @repo.now_ms(clock) + 12L * 3600_000L
  let t_owner : @contract.TaskCardDto = @json.from_json(
    @json.parse(
      owner.post_json(
        "/api/v1/projects/\{proj_id}/tasks",
        @json.parse(
          "{\"title\":\"Owner Task\",\"column_id\":\"\{col_todo}\",\"due_at_ms\":\"\{due_soon_ms}\",\"assignee_ids\":[\"\{member_uid}\"]}",
        ),
        headers=hdr_o,
      ).body.read_all_text()[:],
    ),
  )
  let t_member : @contract.TaskCardDto = @json.from_json(
    @json.parse(
      member_c.post_json(
        "/api/v1/projects/\{proj_id}/tasks",
        @json.parse(
          "{\"title\":\"Member Self Task\",\"column_id\":\"\{col_todo}\"}",
        ),
        headers=hdr_m,
      ).body.read_all_text()[:],
    ),
  )

  // Member cannot delete Owner's task (403), CAN delete Member's own task (200)
  assert_eq(
    member_c.delete("/api/v1/tasks/\{t_owner.id}", headers=hdr_m).status,
    403,
  )
  assert_eq(
    member_c.delete("/api/v1/tasks/\{t_member.id}", headers=hdr_m).status,
    200,
  )
  // Trash & restore task
  let trash0 : @contract.TrashListResp = @json.from_json(
    @json.parse(
      owner.get("/api/v1/projects/\{proj_id}/trash").body.read_all_text()[:],
    ),
  )
  assert_eq(trash0.tasks.length(), 1)
  assert_eq(trash0.tasks[0].id, t_member.id)

  // Viewer cannot edit tasks (403), CAN comment when viewer_can_comment=true (201), cannot when false (403)
  assert_eq(
    viewer_c.post_json(
      "/api/v1/projects/\{proj_id}/tasks",
      @json.parse("{\"title\":\"Nope\"}"),
      headers=hdr_v,
    ).status,
    403,
  )
  assert_eq(
    viewer_c.post_json(
      "/api/v1/tasks/\{t_owner.id}/comments",
      @json.parse("{\"body_md\":\"Viewer comment allowed\"}"),
      headers=hdr_v,
    ).status,
    201,
  )
  assert_eq(
    owner.patch_json(
      "/api/v1/projects/\{proj_id}",
      @json.parse("{\"viewer_can_comment\":false}"),
      headers=hdr_o,
    ).status,
    200,
  )
  assert_eq(
    viewer_c.post_json(
      "/api/v1/tasks/\{t_owner.id}/comments",
      @json.parse("{\"body_md\":\"Blocked now\"}"),
      headers=hdr_v,
    ).status,
    403,
  )

  // Promote Viewer -> Admin, verify Admin CANNOT mutate Owner role (403)
  assert_eq(
    owner.patch_json(
      "/api/v1/projects/\{proj_id}/members/\{viewer_uid}",
      @json.parse("{\"role\":\"admin\"}"),
      headers=hdr_o,
    ).status,
    204,
  )
  assert_eq(
    viewer_c.patch_json(
      "/api/v1/projects/\{proj_id}/members/\{owner_uid}",
      @json.parse("{\"role\":\"member\"}"),
      headers=hdr_v,
    ).status,
    403,
  )

  // 3. Foolproof guard 1: Delete non-empty column -> 409 COLUMN_NOT_EMPTY, then migrate & conserve tasks
  let del_col_409 = owner.delete(
    "/api/v1/projects/\{proj_id}/columns/\{col_todo}",
    headers=hdr_o,
  )
  assert_eq(del_col_409.status, 409)
  assert_eq(
    owner.delete(
      "/api/v1/projects/\{proj_id}/columns/\{col_todo}?migrate_to_column_id=\{col_doing}",
      headers=hdr_o,
    ).status,
    204,
  )
  let board_after_col : @contract.ProjectBoardResp = @json.from_json(
    @json.parse(
      owner.get("/api/v1/projects/\{proj_id}/board").body.read_all_text()[:],
    ),
  )
  assert_eq(board_after_col.columns.length(), 3)
  let mut found_owner_in_doing = false
  for t in board_after_col.tasks {
    if t.id == t_owner.id {
      assert_eq(t.column_id, col_doing)
      found_owner_in_doing = true
    }
  }
  assert_true(found_owner_in_doing)

  // 4. Maintenance scan triggers due_soon notification for assigned member; member reads & marks read
  let (_pt, _pp, due_notifs) = @app.run_maintenance_tick(db, clock~)
  assert_true(due_notifs >= 1)
  let m_notifs : @contract.NotificationsResp = @json.from_json(
    @json.parse(member_c.get("/api/v1/notifications").body.read_all_text()[:]),
  )
  // Assigned + due_soon notifications for t_owner (plus any onboarding due_soon tasks)
  assert_true(m_notifs.unread_count >= 2)
  let mut has_assigned = false
  let mut has_due_soon = false
  for item in m_notifs.items {
    if item.task_id == @schema.Nullable::Value(t_owner.id) {
      if item.kind == "assigned" {
        has_assigned = true
      } else if item.kind == "due_soon" {
        has_due_soon = true
      }
    }
  }
  assert_true(has_assigned)
  assert_true(has_due_soon)
  assert_eq(
    member_c.post_json(
      "/api/v1/notifications/read",
      @json.parse("{\"mark_all\":true}"),
      headers=hdr_m,
    ).status,
    204,
  )
  let m_notifs2 : @contract.NotificationsResp = @json.from_json(
    @json.parse(member_c.get("/api/v1/notifications").body.read_all_text()[:]),
  )
  assert_eq(m_notifs2.unread_count, 0)

  // 5. Foolproof guard 2: >100 tasks assigned to Member under D1GuardDriver -> 409 MEMBER_HAS_ACTIVE_TASKS -> reassign handover
  for i in 0..<105 {
    let tid = @repo.next_ulid(clock)
    @repo.create_task_tx(
      db,
      task_id=tid,
      project_id=proj_id,
      column_id=col_doing,
      title="Bulk-\{i}",
      description_md="",
      priority=3,
      due_at=None,
      remind_at=None,
      planned_today_date=None,
      completed_at=None,
      position="n\{i}",
      creator_id=owner_uid,
      assignee_ids=[member_uid],
      tag_ids=[],
      activity_id=@repo.next_ulid(clock),
      notif_ids=[],
      now_ms=@repo.now_ms(clock),
    )
  }
  let rem_409 = owner.delete(
    "/api/v1/projects/\{proj_id}/members/\{member_uid}",
    headers=hdr_o,
  )
  assert_eq(rem_409.status, 409)
  assert_eq(
    owner.delete(
      "/api/v1/projects/\{proj_id}/members/\{member_uid}?handover_mode=reassign&reassign_to_user_id=\{owner_uid}",
      headers=hdr_o,
    ).status,
    204,
  )

  // 6. Soft-delete project, restore project, then test 30-day permanent purge on expired task
  assert_eq(
    owner.delete("/api/v1/projects/\{proj_id}", headers=hdr_o).status,
    200,
  )
  assert_eq(owner.get("/api/v1/projects/\{proj_id}/board").status, 403)
  assert_eq(
    owner.post_json(
      "/api/v1/projects/\{proj_id}/restore",
      Json::null(),
      headers=hdr_o,
    ).status,
    200,
  )
  assert_eq(owner.get("/api/v1/projects/\{proj_id}/board").status, 200)

  // Advance clock by 31 days and verify the previously deleted t_member is permanently purged
  clock.advance(31L * 86400_000_000L)
  let (purged_t, _purged_p, _) = @app.run_maintenance_tick(db, clock~)
  assert_eq(purged_t, 1)
}
