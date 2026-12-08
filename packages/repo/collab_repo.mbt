///|
pub(all) struct InviteRecord {
  dto : @contract.InviteDto
  inviter_id : String
  revoked_at_ms : Int64?
}

///|
pub(all) struct JoinRequestRecord {
  id : String
  project_id : String
  invite_id : String
  user_id : String
  email : String
  display_name : String
  status : String
  preset_role : String
  created_at_ms : Int64
}

///|
pub async fn list_project_invites(
  db : @orm_query.Db,
  project_id : String,
  now_ms : Int64,
) -> Array[@contract.InviteDto] raise @codec.DataError {
  let rows : Array[@orm_schema.SqlRow] = @orm_query.raw_query(
    db,
    "SELECT id, project_id, kind, target_email, token, preset_role, requires_approval, expires_at, created_at FROM project_invites WHERE project_id = :pid AND revoked_at IS NULL AND expires_at >= :now ORDER BY created_at DESC",
    params=[
      ("pid", @orm_schema.SqlValue::Text(project_id)),
      ("now", @orm_schema.SqlValue::Int64(now_ms)),
    ],
  )
  let out : Array[@contract.InviteDto] = []
  for r in rows {
    let te : String? = r.decode_by_name("target_email")
    let ra : Int32 = r.decode_by_name("requires_approval")
    out.push({
      id: r.decode_by_name("id"),
      project_id: r.decode_by_name("project_id"),
      kind: r.decode_by_name("kind"),
      target_email: to_nullable_str(te),
      token: r.decode_by_name("token"),
      preset_role: r.decode_by_name("preset_role"),
      requires_approval: ra != 0,
      expires_at_ms: r.decode_by_name("expires_at"),
      created_at_ms: r.decode_by_name("created_at"),
    })
  }
  out
}

///|
pub async fn insert_invite(
  db : @orm_query.Db,
  id~ : String,
  project_id~ : String,
  inviter_id~ : String,
  kind~ : String,
  target_email~ : String?,
  token~ : String,
  preset_role~ : String,
  requires_approval~ : Bool,
  expires_at_ms~ : Int64,
  now_ms~ : Int64,
) -> Unit raise @codec.DataError {
  let te_sql = match target_email {
    Some(e) => @orm_schema.SqlValue::Text(e)
    None => @orm_schema.SqlValue::Null
  }
  ignore(
    @orm_query.raw_exec(
      db,
      "INSERT INTO project_invites (id, project_id, inviter_id, kind, target_email, token, preset_role, requires_approval, expires_at, created_at) VALUES (:id, :pid, :inv, :kind, :te, :tok, :role, :req, :exp, :now)",
      params=[
        ("id", @orm_schema.SqlValue::Text(id)),
        ("pid", @orm_schema.SqlValue::Text(project_id)),
        ("inv", @orm_schema.SqlValue::Text(inviter_id)),
        ("kind", @orm_schema.SqlValue::Text(kind)),
        ("te", te_sql),
        ("tok", @orm_schema.SqlValue::Text(token)),
        ("role", @orm_schema.SqlValue::Text(preset_role)),
        ("req", @orm_schema.SqlValue::Int32(bool_to_i32(requires_approval))),
        ("exp", @orm_schema.SqlValue::Int64(expires_at_ms)),
        ("now", @orm_schema.SqlValue::Int64(now_ms)),
      ],
    ),
  )
}

///|
pub async fn find_invite_by_token(
  db : @orm_query.Db,
  token : String,
) -> InviteRecord? raise @codec.DataError {
  let rows : Array[@orm_schema.SqlRow] = @orm_query.raw_query(
    db,
    "SELECT id, project_id, inviter_id, kind, target_email, token, preset_role, requires_approval, expires_at, revoked_at, created_at FROM project_invites WHERE token = :tok LIMIT 1",
    params=[("tok", @orm_schema.SqlValue::Text(token))],
  )
  if rows.is_empty() {
    None
  } else {
    let r = rows[0]
    let te : String? = r.decode_by_name("target_email")
    let ra : Int32 = r.decode_by_name("requires_approval")
    let rev : Int64? = r.decode_by_name("revoked_at")
    Some({
      dto: {
        id: r.decode_by_name("id"),
        project_id: r.decode_by_name("project_id"),
        kind: r.decode_by_name("kind"),
        target_email: to_nullable_str(te),
        token: r.decode_by_name("token"),
        preset_role: r.decode_by_name("preset_role"),
        requires_approval: ra != 0,
        expires_at_ms: r.decode_by_name("expires_at"),
        created_at_ms: r.decode_by_name("created_at"),
      },
      inviter_id: r.decode_by_name("inviter_id"),
      revoked_at_ms: rev,
    })
  }
}

///|
pub async fn find_invite_by_id(
  db : @orm_query.Db,
  invite_id : String,
) -> InviteRecord? raise @codec.DataError {
  let rows : Array[@orm_schema.SqlRow] = @orm_query.raw_query(
    db,
    "SELECT id, project_id, inviter_id, kind, target_email, token, preset_role, requires_approval, expires_at, revoked_at, created_at FROM project_invites WHERE id = :id LIMIT 1",
    params=[("id", @orm_schema.SqlValue::Text(invite_id))],
  )
  if rows.is_empty() {
    None
  } else {
    let r = rows[0]
    let te : String? = r.decode_by_name("target_email")
    let ra : Int32 = r.decode_by_name("requires_approval")
    let rev : Int64? = r.decode_by_name("revoked_at")
    Some({
      dto: {
        id: r.decode_by_name("id"),
        project_id: r.decode_by_name("project_id"),
        kind: r.decode_by_name("kind"),
        target_email: to_nullable_str(te),
        token: r.decode_by_name("token"),
        preset_role: r.decode_by_name("preset_role"),
        requires_approval: ra != 0,
        expires_at_ms: r.decode_by_name("expires_at"),
        created_at_ms: r.decode_by_name("created_at"),
      },
      inviter_id: r.decode_by_name("inviter_id"),
      revoked_at_ms: rev,
    })
  }
}

///|
pub async fn revoke_invite(
  db : @orm_query.Db,
  invite_id : String,
  now_ms : Int64,
) -> Unit raise @codec.DataError {
  ignore(
    @orm_query.raw_exec(
      db,
      "UPDATE project_invites SET revoked_at = :now WHERE id = :id AND revoked_at IS NULL",
      params=[
        ("now", @orm_schema.SqlValue::Int64(now_ms)),
        ("id", @orm_schema.SqlValue::Text(invite_id)),
      ],
    ),
  )
}

///|
pub async fn find_project_summary_by_id(
  db : @orm_query.Db,
  project_id : String,
) -> @contract.ProjectSummaryDto? raise @codec.DataError {
  let rows : Array[@orm_schema.SqlRow] = @orm_query.raw_query(
    db,
    "SELECT id, kind, name, color, announcement, default_view, viewer_can_comment, owner_id FROM projects WHERE id = :pid AND deleted_at IS NULL LIMIT 1",
    params=[("pid", @orm_schema.SqlValue::Text(project_id))],
  )
  if rows.is_empty() {
    None
  } else {
    let r = rows[0]
    let vcc : Int32 = r.decode_by_name("viewer_can_comment")
    Some({
      id: r.decode_by_name("id"),
      kind: r.decode_by_name("kind"),
      name: r.decode_by_name("name"),
      color: r.decode_by_name("color"),
      announcement: r.decode_by_name("announcement"),
      default_view: r.decode_by_name("default_view"),
      viewer_can_comment: vcc != 0,
      owner_id: r.decode_by_name("owner_id"),
      role: "viewer",
    })
  }
}

///|
pub async fn find_member_role(
  db : @orm_query.Db,
  project_id : String,
  user_id : String,
) -> @domain.MemberRole? raise @codec.DataError {
  let rows : Array[@orm_schema.SqlRow] = @orm_query.raw_query(
    db,
    "SELECT role FROM project_members WHERE project_id = :pid AND user_id = :uid LIMIT 1",
    params=[
      ("pid", @orm_schema.SqlValue::Text(project_id)),
      ("uid", @orm_schema.SqlValue::Text(user_id)),
    ],
  )
  if rows.is_empty() {
    None
  } else {
    let role_s : String = rows[0].decode_by_name("role")
    @domain.MemberRole::parse(role_s)
  }
}

///|
pub async fn list_project_join_requests(
  db : @orm_query.Db,
  project_id : String,
) -> Array[@contract.JoinRequestDto] raise @codec.DataError {
  let rows : Array[@orm_schema.SqlRow] = @orm_query.raw_query(
    db,
    "SELECT jr.id, jr.project_id, jr.user_id, u.email, u.display_name, jr.status, jr.created_at FROM project_join_requests jr JOIN users u ON u.id = jr.user_id WHERE jr.project_id = :pid AND jr.status = 'pending' ORDER BY jr.created_at ASC",
    params=[("pid", @orm_schema.SqlValue::Text(project_id))],
  )
  let out : Array[@contract.JoinRequestDto] = []
  for r in rows {
    out.push({
      id: r.decode_by_name("id"),
      project_id: r.decode_by_name("project_id"),
      user_id: r.decode_by_name("user_id"),
      email: r.decode_by_name("email"),
      display_name: r.decode_by_name("display_name"),
      status: r.decode_by_name("status"),
      created_at_ms: r.decode_by_name("created_at"),
    })
  }
  out
}

///|
pub async fn find_join_request_by_id(
  db : @orm_query.Db,
  request_id : String,
) -> JoinRequestRecord? raise @codec.DataError {
  let rows : Array[@orm_schema.SqlRow] = @orm_query.raw_query(
    db,
    "SELECT jr.id, jr.project_id, jr.invite_id, jr.user_id, u.email, u.display_name, jr.status, inv.preset_role, jr.created_at FROM project_join_requests jr JOIN users u ON u.id = jr.user_id JOIN project_invites inv ON inv.id = jr.invite_id WHERE jr.id = :id LIMIT 1",
    params=[("id", @orm_schema.SqlValue::Text(request_id))],
  )
  if rows.is_empty() {
    None
  } else {
    let r = rows[0]
    Some({
      id: r.decode_by_name("id"),
      project_id: r.decode_by_name("project_id"),
      invite_id: r.decode_by_name("invite_id"),
      user_id: r.decode_by_name("user_id"),
      email: r.decode_by_name("email"),
      display_name: r.decode_by_name("display_name"),
      status: r.decode_by_name("status"),
      preset_role: r.decode_by_name("preset_role"),
      created_at_ms: r.decode_by_name("created_at"),
    })
  }
}

///|
pub async fn insert_pending_join_request(
  db : @orm_query.Db,
  id~ : String,
  project_id~ : String,
  invite_id~ : String,
  user_id~ : String,
  now_ms~ : Int64,
) -> Unit raise @codec.DataError {
  ignore(
    @orm_query.raw_exec(
      db,
      "INSERT INTO project_join_requests (id, project_id, invite_id, user_id, status, created_at) VALUES (:id, :pid, :iid, :uid, 'pending', :now) ON CONFLICT(project_id, user_id, status) DO NOTHING",
      params=[
        ("id", @orm_schema.SqlValue::Text(id)),
        ("pid", @orm_schema.SqlValue::Text(project_id)),
        ("iid", @orm_schema.SqlValue::Text(invite_id)),
        ("uid", @orm_schema.SqlValue::Text(user_id)),
        ("now", @orm_schema.SqlValue::Int64(now_ms)),
      ],
    ),
  )
}

///|
pub async fn join_project_via_invite_tx(
  db : @orm_query.Db,
  project_id~ : String,
  user_id~ : String,
  role~ : String,
  activity_id~ : String,
  now_ms~ : Int64,
) -> Unit {
  db.transaction(tx => {
    ignore(
      @orm_query.raw_exec(
        tx,
        "INSERT OR IGNORE INTO project_members (project_id, user_id, role, is_starred, is_pinned, sidebar_position, joined_at) VALUES (:pid, :uid, :role, 0, 0, 'n', :now)",
        params=[
          ("pid", @orm_schema.SqlValue::Text(project_id)),
          ("uid", @orm_schema.SqlValue::Text(user_id)),
          ("role", @orm_schema.SqlValue::Text(role)),
          ("now", @orm_schema.SqlValue::Int64(now_ms)),
        ],
      ),
    )
    insert_activity_log_stmt(
      tx,
      id=activity_id,
      project_id~,
      task_id=None,
      actor_id=user_id,
      action="member.joined",
      payload_json="{\"role\":\{Json::string(role).stringify()}}",
      created_at=now_ms,
    )
  })
}

///|
pub async fn review_join_request_tx(
  db : @orm_query.Db,
  request_id~ : String,
  project_id~ : String,
  target_user_id~ : String,
  preset_role~ : String,
  reviewer_id~ : String,
  approve~ : Bool,
  activity_id~ : String,
  now_ms~ : Int64,
) -> Unit {
  let next_status = if approve { "approved" } else { "rejected" }
  db.transaction(tx => {
    // Delete any historical row with the target status so UNIQUE(project_id, user_id, status) never collides
    ignore(
      @orm_query.raw_exec(
        tx,
        "DELETE FROM project_join_requests WHERE project_id = :pid AND user_id = :uid AND status = :st AND id <> :id",
        params=[
          ("pid", @orm_schema.SqlValue::Text(project_id)),
          ("uid", @orm_schema.SqlValue::Text(target_user_id)),
          ("st", @orm_schema.SqlValue::Text(next_status)),
          ("id", @orm_schema.SqlValue::Text(request_id)),
        ],
      ),
    )
    ignore(
      @orm_query.raw_exec(
        tx,
        "UPDATE project_join_requests SET status = :st, reviewed_by = :rev, reviewed_at = :now WHERE id = :id",
        params=[
          ("st", @orm_schema.SqlValue::Text(next_status)),
          ("rev", @orm_schema.SqlValue::Text(reviewer_id)),
          ("now", @orm_schema.SqlValue::Int64(now_ms)),
          ("id", @orm_schema.SqlValue::Text(request_id)),
        ],
      ),
    )
    if approve {
      ignore(
        @orm_query.raw_exec(
          tx,
          "INSERT OR IGNORE INTO project_members (project_id, user_id, role, is_starred, is_pinned, sidebar_position, joined_at) VALUES (:pid, :uid, :role, 0, 0, 'n', :now)",
          params=[
            ("pid", @orm_schema.SqlValue::Text(project_id)),
            ("uid", @orm_schema.SqlValue::Text(target_user_id)),
            ("role", @orm_schema.SqlValue::Text(preset_role)),
            ("now", @orm_schema.SqlValue::Int64(now_ms)),
          ],
        ),
      )
      insert_activity_log_stmt(
        tx,
        id=activity_id,
        project_id~,
        task_id=None,
        actor_id=reviewer_id,
        action="member.approved",
        payload_json="{\"user_id\":\{Json::string(target_user_id).stringify()},\"role\":\{Json::string(preset_role).stringify()}}",
        created_at=now_ms,
      )
    } else {
      insert_activity_log_stmt(
        tx,
        id=activity_id,
        project_id~,
        task_id=None,
        actor_id=reviewer_id,
        action="member.rejected",
        payload_json="{\"user_id\":\{Json::string(target_user_id).stringify()}}",
        created_at=now_ms,
      )
    }
  })
}

///|
pub async fn update_member_role(
  db : @orm_query.Db,
  project_id~ : String,
  target_user_id~ : String,
  role~ : String,
  actor_id~ : String,
  activity_id~ : String,
  now_ms~ : Int64,
) -> Unit {
  db.transaction(tx => {
    ignore(
      @orm_query.raw_exec(
        tx,
        "UPDATE project_members SET role = :role WHERE project_id = :pid AND user_id = :uid",
        params=[
          ("role", @orm_schema.SqlValue::Text(role)),
          ("pid", @orm_schema.SqlValue::Text(project_id)),
          ("uid", @orm_schema.SqlValue::Text(target_user_id)),
        ],
      ),
    )
    insert_activity_log_stmt(
      tx,
      id=activity_id,
      project_id~,
      task_id=None,
      actor_id~,
      action="member.role_updated",
      payload_json="{\"user_id\":\{Json::string(target_user_id).stringify()},\"role\":\{Json::string(role).stringify()}}",
      created_at=now_ms,
    )
  })
}

///|
pub async fn count_active_tasks_in_column(
  db : @orm_query.Db,
  column_id : String,
) -> Int32 raise @codec.DataError {
  let rows : Array[@orm_schema.SqlRow] = @orm_query.raw_query(
    db,
    "SELECT COUNT(*) AS cnt FROM tasks WHERE column_id = :cid AND deleted_at IS NULL",
    params=[("cid", @orm_schema.SqlValue::Text(column_id))],
  )
  if rows.is_empty() {
    0
  } else {
    let c : Int64 = rows[0].decode_by_name("cnt")
    c.to_int()
  }
}

///|
pub async fn list_column_task_ids_all(
  db : @orm_query.Db,
  column_id : String,
) -> Array[String] raise @codec.DataError {
  let rows : Array[@orm_schema.SqlRow] = @orm_query.raw_query(
    db,
    "SELECT id FROM tasks WHERE column_id = :cid ORDER BY position ASC",
    params=[("cid", @orm_schema.SqlValue::Text(column_id))],
  )
  let out : Array[String] = []
  for r in rows {
    out.push(r.decode_by_name("id"))
  }
  out
}

///|
fn named_placeholders(count : Int32, start~ : Int32 = 1) -> String {
  if count <= 0 {
    return ""
  }
  let sb = StringBuilder(capacity=count * 6)
  let mut i = 0
  while i < count {
    if i > 0 {
      sb.write_string(", ")
    }
    sb.write_string(":p\{start + i}")
    i = i + 1
  }
  sb.to_string()
}

///|
pub async fn delete_column_with_migration_tx(
  db : @orm_query.Db,
  project_id~ : String,
  column_id~ : String,
  target_column_id~ : String,
  target_is_done~ : Bool,
  actor_id~ : String,
  activity_id~ : String,
  now_ms~ : Int64,
) -> Unit {
  let task_ids = list_column_task_ids_all(db, column_id)
  let chunks = chunk_ids(task_ids, max_chunk=75)
  db.transaction(tx => {
    for chunk in chunks {
      let ph = named_placeholders(chunk.length(), start=3)
      let params : Array[(String, @orm_schema.SqlValue)] = [
        ("p1", @orm_schema.SqlValue::Text(target_column_id)),
        ("p2", @orm_schema.SqlValue::Int64(now_ms)),
      ]
      for id in chunk {
        params.push(("p\{params.length() + 1}", @orm_schema.SqlValue::Text(id)))
      }
      ignore(
        @orm_query.raw_exec(
          tx,
          "UPDATE tasks SET column_id = :p1, prev_column_id = CASE WHEN prev_column_id = :p1 THEN NULL ELSE prev_column_id END, completed_at = CASE WHEN \{if target_is_done { "1" } else { "0" }} = 1 AND completed_at IS NULL AND deleted_at IS NULL THEN :p2 WHEN \{if target_is_done { "1" } else { "0" }} = 0 THEN NULL ELSE completed_at END, version = version + 1, updated_at = :p2 WHERE id IN (\{ph})",
          params~,
        ),
      )
    }
    ignore(
      @orm_query.raw_exec(
        tx,
        "UPDATE tasks SET prev_column_id = NULL WHERE project_id = :pid AND prev_column_id = :cid",
        params=[
          ("pid", @orm_schema.SqlValue::Text(project_id)),
          ("cid", @orm_schema.SqlValue::Text(column_id)),
        ],
      ),
    )
    ignore(
      @orm_query.raw_exec(tx, "DELETE FROM columns WHERE id = :cid", params=[
        ("cid", @orm_schema.SqlValue::Text(column_id)),
      ]),
    )
    insert_activity_log_stmt(
      tx,
      id=activity_id,
      project_id~,
      task_id=None,
      actor_id~,
      action="column.deleted",
      payload_json="{\"column_id\":\{Json::string(column_id).stringify()},\"migrated_to\":\{Json::string(target_column_id).stringify()},\"migrated_count\":\{task_ids.length()}}",
      created_at=now_ms,
    )
  })
}

///|
pub async fn list_member_active_task_ids(
  db : @orm_query.Db,
  project_id : String,
  user_id : String,
) -> Array[String] raise @codec.DataError {
  let rows : Array[@orm_schema.SqlRow] = @orm_query.raw_query(
    db,
    "SELECT t.id FROM tasks t JOIN task_assignees ta ON ta.task_id = t.id WHERE t.project_id = :pid AND ta.user_id = :uid AND t.deleted_at IS NULL AND t.completed_at IS NULL AND t.archived_at IS NULL",
    params=[
      ("pid", @orm_schema.SqlValue::Text(project_id)),
      ("uid", @orm_schema.SqlValue::Text(user_id)),
    ],
  )
  let out : Array[String] = []
  for r in rows {
    out.push(r.decode_by_name("id"))
  }
  out
}

///|
pub async fn list_member_all_project_task_ids(
  db : @orm_query.Db,
  project_id : String,
  user_id : String,
) -> Array[String] raise @codec.DataError {
  let rows : Array[@orm_schema.SqlRow] = @orm_query.raw_query(
    db,
    "SELECT t.id FROM tasks t JOIN task_assignees ta ON ta.task_id = t.id WHERE t.project_id = :pid AND ta.user_id = :uid",
    params=[
      ("pid", @orm_schema.SqlValue::Text(project_id)),
      ("uid", @orm_schema.SqlValue::Text(user_id)),
    ],
  )
  let out : Array[String] = []
  for r in rows {
    out.push(r.decode_by_name("id"))
  }
  out
}

///|
pub async fn remove_member_with_handover_tx(
  db : @orm_query.Db,
  project_id~ : String,
  target_user_id~ : String,
  reassign_to_user_id~ : String?,
  actor_id~ : String,
  activity_id~ : String,
  now_ms~ : Int64,
) -> Unit {
  let assigned_tids = list_member_all_project_task_ids(
    db, project_id, target_user_id,
  )
  let chunks = chunk_ids(assigned_tids, max_chunk=75)
  db.transaction(tx => {
    match reassign_to_user_id {
      Some(new_uid) =>
        for chunk in chunks {
          let ph_ins = named_placeholders(chunk.length(), start=3)
          let ins_params : Array[(String, @orm_schema.SqlValue)] = [
            ("p1", @orm_schema.SqlValue::Text(new_uid)),
            ("p2", @orm_schema.SqlValue::Int64(now_ms)),
          ]
          for tid in chunk {
            ins_params.push(
              ("p\{ins_params.length() + 1}", @orm_schema.SqlValue::Text(tid)),
            )
          }
          ignore(
            @orm_query.raw_exec(
              tx,
              "INSERT OR IGNORE INTO task_assignees (task_id, user_id, is_primary, assigned_at) SELECT id, :p1, 0, :p2 FROM tasks WHERE id IN (\{ph_ins})",
              params=ins_params,
            ),
          )
          let ph_del = named_placeholders(chunk.length(), start=2)
          let del_params : Array[(String, @orm_schema.SqlValue)] = [
            ("p1", @orm_schema.SqlValue::Text(target_user_id)),
          ]
          for tid in chunk {
            del_params.push(
              ("p\{del_params.length() + 1}", @orm_schema.SqlValue::Text(tid)),
            )
          }
          ignore(
            @orm_query.raw_exec(
              tx,
              "DELETE FROM task_assignees WHERE user_id = :p1 AND task_id IN (\{ph_del})",
              params=del_params,
            ),
          )
        }
      None =>
        for chunk in chunks {
          let ph_del = named_placeholders(chunk.length(), start=2)
          let del_params : Array[(String, @orm_schema.SqlValue)] = [
            ("p1", @orm_schema.SqlValue::Text(target_user_id)),
          ]
          for tid in chunk {
            del_params.push(
              ("p\{del_params.length() + 1}", @orm_schema.SqlValue::Text(tid)),
            )
          }
          ignore(
            @orm_query.raw_exec(
              tx,
              "DELETE FROM task_assignees WHERE user_id = :p1 AND task_id IN (\{ph_del})",
              params=del_params,
            ),
          )
        }
    }
    ignore(
      @orm_query.raw_exec(
        tx,
        "DELETE FROM presence_leases WHERE project_id = :pid AND user_id = :uid",
        params=[
          ("pid", @orm_schema.SqlValue::Text(project_id)),
          ("uid", @orm_schema.SqlValue::Text(target_user_id)),
        ],
      ),
    )
    ignore(
      @orm_query.raw_exec(
        tx,
        "DELETE FROM project_members WHERE project_id = :pid AND user_id = :uid",
        params=[
          ("pid", @orm_schema.SqlValue::Text(project_id)),
          ("uid", @orm_schema.SqlValue::Text(target_user_id)),
        ],
      ),
    )
    insert_activity_log_stmt(
      tx,
      id=activity_id,
      project_id~,
      task_id=None,
      actor_id~,
      action="member.removed",
      payload_json="{\"user_id\":\{Json::string(target_user_id).stringify()},\"reassigned_count\":\{assigned_tids.length()}}",
      created_at=now_ms,
    )
  })
}

///|
pub async fn list_project_trash_tasks(
  db : @orm_query.Db,
  project_id : String,
  deleted_by : String?,
) -> Array[@contract.TrashTaskItemDto] raise @codec.DataError {
  let rows : Array[@orm_schema.SqlRow] = match deleted_by {
    Some(uid) if !uid.is_empty() =>
      @orm_query.raw_query(
        db,
        "SELECT t.id, t.title, t.deleted_at, t.deleted_by, u.display_name AS deleted_by_name FROM tasks t LEFT JOIN users u ON u.id = t.deleted_by WHERE t.project_id = :pid AND t.deleted_at IS NOT NULL AND t.deleted_by = :uid ORDER BY t.deleted_at DESC",
        params=[
          ("pid", @orm_schema.SqlValue::Text(project_id)),
          ("uid", @orm_schema.SqlValue::Text(uid)),
        ],
      )
    _ =>
      @orm_query.raw_query(
        db,
        "SELECT t.id, t.title, t.deleted_at, t.deleted_by, u.display_name AS deleted_by_name FROM tasks t LEFT JOIN users u ON u.id = t.deleted_by WHERE t.project_id = :pid AND t.deleted_at IS NOT NULL ORDER BY t.deleted_at DESC",
        params=[("pid", @orm_schema.SqlValue::Text(project_id))],
      )
  }
  let out : Array[@contract.TrashTaskItemDto] = []
  for r in rows {
    let dby : String? = r.decode_by_name("deleted_by")
    let dname : String? = r.decode_by_name("deleted_by_name")
    out.push({
      id: r.decode_by_name("id"),
      title: r.decode_by_name("title"),
      deleted_at_ms: r.decode_by_name("deleted_at"),
      deleted_by_id: to_nullable_str(dby),
      deleted_by_name: to_nullable_str(dname),
    })
  }
  out
}

///|
pub async fn list_deleted_projects_owned(
  db : @orm_query.Db,
  owner_id : String,
) -> Array[@contract.TrashProjectItemDto] raise @codec.DataError {
  let rows : Array[@orm_schema.SqlRow] = @orm_query.raw_query(
    db,
    "SELECT id, name, color, deleted_at FROM projects WHERE owner_id = :uid AND deleted_at IS NOT NULL ORDER BY deleted_at DESC",
    params=[("uid", @orm_schema.SqlValue::Text(owner_id))],
  )
  let out : Array[@contract.TrashProjectItemDto] = []
  for r in rows {
    out.push({
      id: r.decode_by_name("id"),
      name: r.decode_by_name("name"),
      color: r.decode_by_name("color"),
      deleted_at_ms: r.decode_by_name("deleted_at"),
    })
  }
  out
}

///|
pub async fn find_deleted_project_owner(
  db : @orm_query.Db,
  project_id : String,
) -> String? raise @codec.DataError {
  let rows : Array[@orm_schema.SqlRow] = @orm_query.raw_query(
    db,
    "SELECT owner_id FROM projects WHERE id = :pid AND deleted_at IS NOT NULL LIMIT 1",
    params=[("pid", @orm_schema.SqlValue::Text(project_id))],
  )
  if rows.is_empty() {
    None
  } else {
    Some(rows[0].decode_by_name("owner_id"))
  }
}

///|
pub async fn restore_project_tx(
  db : @orm_query.Db,
  project_id~ : String,
  actor_id~ : String,
  activity_id~ : String,
  now_ms~ : Int64,
) -> Unit {
  db.transaction(tx => {
    ignore(
      @orm_query.raw_exec(
        tx,
        "UPDATE projects SET deleted_at = NULL, deleted_by = NULL, updated_at = :now WHERE id = :pid",
        params=[
          ("now", @orm_schema.SqlValue::Int64(now_ms)),
          ("pid", @orm_schema.SqlValue::Text(project_id)),
        ],
      ),
    )
    insert_activity_log_stmt(
      tx,
      id=activity_id,
      project_id~,
      task_id=None,
      actor_id~,
      action="project.restored",
      payload_json="{}",
      created_at=now_ms,
    )
  })
}

///|
pub async fn list_user_notifications(
  db : @orm_query.Db,
  user_id : String,
  limit~ : Int32 = 50,
) -> (Array[@contract.NotificationDto], Int32) raise @codec.DataError {
  let rows : Array[@orm_schema.SqlRow] = @orm_query.raw_query(
    db,
    "SELECT n.id, n.project_id, n.task_id, u.display_name AS actor_name, n.kind, n.title, n.body, n.read_at, n.created_at FROM notifications n LEFT JOIN users u ON u.id = n.actor_id WHERE n.user_id = :uid ORDER BY n.created_at DESC LIMIT :lim",
    params=[
      ("uid", @orm_schema.SqlValue::Text(user_id)),
      ("lim", @orm_schema.SqlValue::Int32(limit)),
    ],
  )
  let items : Array[@contract.NotificationDto] = []
  for r in rows {
    let pid : String? = r.decode_by_name("project_id")
    let tid : String? = r.decode_by_name("task_id")
    let aname : String? = r.decode_by_name("actor_name")
    let read_at : Int64? = r.decode_by_name("read_at")
    items.push({
      id: r.decode_by_name("id"),
      project_id: to_nullable_str(pid),
      task_id: to_nullable_str(tid),
      actor_name: to_nullable_str(aname),
      kind: r.decode_by_name("kind"),
      title: r.decode_by_name("title"),
      body: r.decode_by_name("body"),
      read_at_ms: to_nullable_i64(read_at),
      created_at_ms: r.decode_by_name("created_at"),
    })
  }
  let cnt_rows : Array[@orm_schema.SqlRow] = @orm_query.raw_query(
    db,
    "SELECT COUNT(*) AS cnt FROM notifications WHERE user_id = :uid AND read_at IS NULL",
    params=[("uid", @orm_schema.SqlValue::Text(user_id))],
  )
  let unread : Int32 = if cnt_rows.is_empty() {
    0
  } else {
    let c : Int64 = cnt_rows[0].decode_by_name("cnt")
    c.to_int()
  }
  (items, unread)
}

///|
pub async fn mark_notifications_read(
  db : @orm_query.Db,
  user_id~ : String,
  notification_ids~ : Array[String]?,
  mark_all~ : Bool,
  now_ms~ : Int64,
) -> Unit {
  if mark_all {
    ignore(
      @orm_query.raw_exec(
        db,
        "UPDATE notifications SET read_at = :now WHERE user_id = :uid AND read_at IS NULL",
        params=[
          ("now", @orm_schema.SqlValue::Int64(now_ms)),
          ("uid", @orm_schema.SqlValue::Text(user_id)),
        ],
      ),
    )
    return
  }
  match notification_ids {
    Some(ids) if !ids.is_empty() => {
      let chunks = chunk_ids(ids, max_chunk=75)
      db.transaction(tx => {
        for chunk in chunks {
          let ph = named_placeholders(chunk.length(), start=3)
          let params : Array[(String, @orm_schema.SqlValue)] = [
            ("p1", @orm_schema.SqlValue::Int64(now_ms)),
            ("p2", @orm_schema.SqlValue::Text(user_id)),
          ]
          for id in chunk {
            params.push(
              ("p\{params.length() + 1}", @orm_schema.SqlValue::Text(id)),
            )
          }
          ignore(
            @orm_query.raw_exec(
              tx,
              "UPDATE notifications SET read_at = :p1 WHERE user_id = :p2 AND read_at IS NULL AND id IN (\{ph})",
              params~,
            ),
          )
        }
      })
    }
    _ => ()
  }
}

///|
pub async fn purge_expired_trash(
  db : @orm_query.Db,
  cutoff_ms : Int64,
  now_ms : Int64,
) -> (Int32, Int32) raise @codec.DataError {
  // 1. Collect expired soft-deleted projects + tasks so FTS & FK order remain clean
  let proj_rows : Array[@orm_schema.SqlRow] = @orm_query.raw_query(
    db,
    "SELECT id FROM projects WHERE deleted_at IS NOT NULL AND deleted_at < :cutoff",
    params=[("cutoff", @orm_schema.SqlValue::Int64(cutoff_ms))],
  )
  let exp_proj_ids : Array[String] = []
  for r in proj_rows {
    exp_proj_ids.push(r.decode_by_name("id"))
  }

  let task_rows : Array[@orm_schema.SqlRow] = @orm_query.raw_query(
    db,
    "SELECT t.id FROM tasks t LEFT JOIN projects p ON p.id = t.project_id WHERE (t.deleted_at IS NOT NULL AND t.deleted_at < :cutoff) OR (p.deleted_at IS NOT NULL AND p.deleted_at < :cutoff)",
    params=[("cutoff", @orm_schema.SqlValue::Int64(cutoff_ms))],
  )
  let exp_task_ids : Array[String] = []
  for r in task_rows {
    exp_task_ids.push(r.decode_by_name("id"))
  }

  for tid in exp_task_ids {
    write_fts_delete(db, tid)
  }

  for chunk in chunk_ids(exp_task_ids, max_chunk=80) {
    let ph = sql_placeholders(chunk.length())
    ignore(
      exec_mutate(
        db,
        "DELETE FROM tasks WHERE id IN (\{ph})",
        text_params(chunk),
      ),
    )
  }

  for chunk in chunk_ids(exp_proj_ids, max_chunk=80) {
    let ph = sql_placeholders(chunk.length())
    let p = text_params(chunk)
    ignore(
      exec_mutate(db, "DELETE FROM columns WHERE project_id IN (\{ph})", p),
    )
    ignore(exec_mutate(db, "DELETE FROM projects WHERE id IN (\{ph})", p))
  }

  // Prune expired leases
  ignore(
    @orm_query.raw_exec(
      db,
      "DELETE FROM presence_leases WHERE expires_at < :now",
      params=[("now", @orm_schema.SqlValue::Int64(now_ms))],
    ),
  )
  ignore(
    @orm_query.raw_exec(db, "DELETE FROM edit_locks WHERE expires_at < :now", params=[
      ("now", @orm_schema.SqlValue::Int64(now_ms)),
    ]),
  )

  (exp_task_ids.length(), exp_proj_ids.length())
}

///|
pub async fn scan_and_insert_due_soon_notifications(
  db : @orm_query.Db,
  clock : &@runtime.Clock,
) -> Int32 {
  let now = now_ms(clock)
  let window_end = now + 86400000L
  let dedupe_since = now - 86400000L
  let rows : Array[@orm_schema.SqlRow] = @orm_query.raw_query(
    db,
    "SELECT t.id AS task_id, t.project_id, t.title, ta.user_id FROM tasks t JOIN projects p ON p.id = t.project_id JOIN task_assignees ta ON ta.task_id = t.id WHERE p.deleted_at IS NULL AND t.deleted_at IS NULL AND t.archived_at IS NULL AND t.completed_at IS NULL AND t.due_at IS NOT NULL AND t.due_at >= :now AND t.due_at <= :wend AND NOT EXISTS (SELECT 1 FROM notifications n WHERE n.user_id = ta.user_id AND n.task_id = t.id AND n.kind = 'due_soon' AND n.created_at >= :dsince)",
    params=[
      ("now", @orm_schema.SqlValue::Int64(now)),
      ("wend", @orm_schema.SqlValue::Int64(window_end)),
      ("dsince", @orm_schema.SqlValue::Int64(dedupe_since)),
    ],
  )
  if rows.is_empty() {
    return 0
  }
  let mut inserted = 0
  let batch : Array[(String, String, String, String, String)] = []
  for r in rows {
    batch.push(
      (
        next_ulid(clock),
        r.decode_by_name("user_id"),
        r.decode_by_name("project_id"),
        r.decode_by_name("task_id"),
        r.decode_by_name("title"),
      ),
    )
  }
  db.transaction(tx => {
    for item in batch {
      insert_notification_stmt(
        tx,
        id=item.0,
        user_id=item.1,
        project_id=Some(item.2),
        task_id=Some(item.3),
        actor_id=None,
        kind="due_soon",
        title="任务即将到期：\{item.4}",
        body="距离截止时间不足 24 小时",
        created_at=now,
      )
      inserted = inserted + 1
    }
  })
  inserted
}
