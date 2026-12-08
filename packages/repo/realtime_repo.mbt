///|
pub struct SqlLeaseRealtimeHub {
  priv db : @orm_query.Db
}

///|
pub fn SqlLeaseRealtimeHub::new(db : @orm_query.Db) -> SqlLeaseRealtimeHub {
  { db, }
}

///|
async fn query_edit_lock_row(
  db : @orm_query.Db,
  task_id : String,
  field_name : String,
  now_ms : Int64,
) -> @ports.EditLockInfo? raise @codec.DataError {
  let rows : Array[@orm_schema.SqlRow] = @orm_query.raw_query(
    db,
    "SELECT l.task_id, l.field_name, l.holder_user_id, u.display_name AS holder_name, l.lease_token, l.expires_at FROM edit_locks l JOIN users u ON u.id = l.holder_user_id WHERE l.task_id = :tid AND l.field_name = :fn AND l.expires_at >= :now LIMIT 1",
    params=[
      ("tid", @orm_schema.SqlValue::Text(task_id)),
      ("fn", @orm_schema.SqlValue::Text(field_name)),
      ("now", @orm_schema.SqlValue::Int64(now_ms)),
    ],
  )
  if rows.is_empty() {
    None
  } else {
    let r = rows[0]
    Some({
      task_id: r.decode_by_name("task_id"),
      field_name: r.decode_by_name("field_name"),
      holder_user_id: r.decode_by_name("holder_user_id"),
      holder_name: r.decode_by_name("holder_name"),
      lease_token: r.decode_by_name("lease_token"),
      expires_at_ms: r.decode_by_name("expires_at"),
    })
  }
}

///|
pub impl @ports.RealtimeHub for SqlLeaseRealtimeHub with fn heartbeat(
  self,
  project_id~ : String,
  user_id~ : String,
  active_task_id~ : String?,
  now_ms~ : Int64,
) -> Array[@ports.PresenceMember] {
  let expires_at = now_ms + 30_000L
  let atid_sql = match active_task_id {
    Some(tid) if !tid.is_empty() => @orm_schema.SqlValue::Text(tid)
    _ => @orm_schema.SqlValue::Null
  }
  try {
    ignore(
      @orm_query.raw_exec(
        self.db,
        "INSERT INTO presence_leases (project_id, user_id, active_task_id, expires_at, updated_at) VALUES (:pid, :uid, :atid, :exp, :now) ON CONFLICT(project_id, user_id) DO UPDATE SET active_task_id = excluded.active_task_id, expires_at = excluded.expires_at, updated_at = excluded.updated_at",
        params=[
          ("pid", @orm_schema.SqlValue::Text(project_id)),
          ("uid", @orm_schema.SqlValue::Text(user_id)),
          ("atid", atid_sql),
          ("exp", @orm_schema.SqlValue::Int64(expires_at)),
          ("now", @orm_schema.SqlValue::Int64(now_ms)),
        ],
      ),
    )
    let rows : Array[@orm_schema.SqlRow] = @orm_query.raw_query(
      self.db,
      "SELECT p.user_id, u.display_name, u.avatar_color, p.active_task_id, p.expires_at FROM presence_leases p JOIN users u ON u.id = p.user_id WHERE p.project_id = :pid AND p.expires_at >= :now ORDER BY u.display_name ASC",
      params=[
        ("pid", @orm_schema.SqlValue::Text(project_id)),
        ("now", @orm_schema.SqlValue::Int64(now_ms)),
      ],
    )
    let out : Array[@ports.PresenceMember] = []
    for r in rows {
      out.push({
        user_id: r.decode_by_name("user_id"),
        display_name: r.decode_by_name("display_name"),
        avatar_color: r.decode_by_name("avatar_color"),
        active_task_id: r.decode_by_name("active_task_id"),
        expires_at_ms: r.decode_by_name("expires_at"),
      })
    }
    out
  } catch {
    _ => []
  }
}

///|
pub impl @ports.RealtimeHub for SqlLeaseRealtimeHub with fn acquire_edit_lock(
  self,
  task_id~ : String,
  field_name~ : String,
  user_id~ : String,
  lease_token~ : String,
  now_ms~ : Int64,
) -> @ports.EditLockOutcome {
  let expires_at = now_ms + 45_000L
  try {
    ignore(
      @orm_query.raw_exec(
        self.db,
        "INSERT INTO edit_locks (task_id, field_name, holder_user_id, lease_token, expires_at, updated_at) VALUES (:tid, :fn, :uid, :tok, :exp, :now) ON CONFLICT(task_id, field_name) DO UPDATE SET holder_user_id = excluded.holder_user_id, lease_token = excluded.lease_token, expires_at = excluded.expires_at, updated_at = excluded.updated_at WHERE edit_locks.expires_at < excluded.updated_at OR edit_locks.holder_user_id = excluded.holder_user_id",
        params=[
          ("tid", @orm_schema.SqlValue::Text(task_id)),
          ("fn", @orm_schema.SqlValue::Text(field_name)),
          ("uid", @orm_schema.SqlValue::Text(user_id)),
          ("tok", @orm_schema.SqlValue::Text(lease_token)),
          ("exp", @orm_schema.SqlValue::Int64(expires_at)),
          ("now", @orm_schema.SqlValue::Int64(now_ms)),
        ],
      ),
    )
    match query_edit_lock_row(self.db, task_id, field_name, now_ms) {
      Some(info) =>
        if info.holder_user_id == user_id && info.lease_token == lease_token {
          @ports.EditLockOutcome::Acquired(info)
        } else {
          @ports.EditLockOutcome::HeldByOther(info)
        }
      None =>
        @ports.EditLockOutcome::Acquired({
          task_id,
          field_name,
          holder_user_id: user_id,
          holder_name: "",
          lease_token,
          expires_at_ms: expires_at,
        })
    }
  } catch {
    _ =>
      @ports.EditLockOutcome::HeldByOther({
        task_id,
        field_name,
        holder_user_id: "",
        holder_name: "Other",
        lease_token: "",
        expires_at_ms: expires_at,
      })
  }
}

///|
pub impl @ports.RealtimeHub for SqlLeaseRealtimeHub with fn renew_edit_lock(
  self,
  task_id~ : String,
  field_name~ : String,
  user_id~ : String,
  lease_token~ : String,
  now_ms~ : Int64,
) -> Bool {
  let expires_at = now_ms + 45_000L
  try {
    let res = @orm_query.raw_exec(
      self.db,
      "UPDATE edit_locks SET expires_at = :exp, updated_at = :now WHERE task_id = :tid AND field_name = :fn AND holder_user_id = :uid AND lease_token = :tok AND expires_at >= :now",
      params=[
        ("exp", @orm_schema.SqlValue::Int64(expires_at)),
        ("now", @orm_schema.SqlValue::Int64(now_ms)),
        ("tid", @orm_schema.SqlValue::Text(task_id)),
        ("fn", @orm_schema.SqlValue::Text(field_name)),
        ("uid", @orm_schema.SqlValue::Text(user_id)),
        ("tok", @orm_schema.SqlValue::Text(lease_token)),
      ],
    )
    res.rows_affected > 0L
  } catch {
    _ => false
  }
}

///|
pub impl @ports.RealtimeHub for SqlLeaseRealtimeHub with fn release_edit_lock(
  self,
  task_id~ : String,
  field_name~ : String,
  user_id~ : String,
  lease_token~ : String,
) -> Unit {
  ignore(
    @orm_query.raw_exec(
      self.db,
      "DELETE FROM edit_locks WHERE task_id = :tid AND field_name = :fn AND holder_user_id = :uid AND lease_token = :tok",
      params=[
        ("tid", @orm_schema.SqlValue::Text(task_id)),
        ("fn", @orm_schema.SqlValue::Text(field_name)),
        ("uid", @orm_schema.SqlValue::Text(user_id)),
        ("tok", @orm_schema.SqlValue::Text(lease_token)),
      ],
    ) catch {
      _ => @driver.ExecResult::{ rows_affected: 0L, last_insert_id: None, }
    },
  )
}

///|
pub impl @ports.RealtimeHub for SqlLeaseRealtimeHub with fn get_edit_lock(
  self,
  task_id~ : String,
  field_name~ : String,
  now_ms~ : Int64,
) -> @ports.EditLockInfo? {
  query_edit_lock_row(self.db, task_id, field_name, now_ms) catch {
    _ => None
  }
}

///|
pub async fn list_project_active_locks(
  db : @orm_query.Db,
  project_id : String,
  now_ms : Int64,
) -> Array[@contract.EditLockDto] raise @codec.DataError {
  let rows : Array[@orm_schema.SqlRow] = @orm_query.raw_query(
    db,
    "SELECT l.task_id, l.field_name, l.holder_user_id, u.display_name AS holder_name, l.lease_token, l.expires_at FROM edit_locks l JOIN tasks t ON t.id = l.task_id JOIN users u ON u.id = l.holder_user_id WHERE t.project_id = :pid AND t.deleted_at IS NULL AND l.expires_at >= :now",
    params=[
      ("pid", @orm_schema.SqlValue::Text(project_id)),
      ("now", @orm_schema.SqlValue::Int64(now_ms)),
    ],
  )
  let out : Array[@contract.EditLockDto] = []
  for r in rows {
    out.push({
      task_id: r.decode_by_name("task_id"),
      field_name: r.decode_by_name("field_name"),
      holder_user_id: r.decode_by_name("holder_user_id"),
      holder_name: r.decode_by_name("holder_name"),
      lease_token: r.decode_by_name("lease_token"),
      expires_at_ms: r.decode_by_name("expires_at"),
    })
  }
  out
}

///|
async fn hydrate_sql_rows(
  db : @orm_query.Db,
  rows : Array[@orm_schema.SqlRow],
) -> Array[@contract.TaskCardDto] raise @codec.DataError {
  let joined : Array[TaskJoinedRow] = []
  for r in rows {
    joined.push(@orm_schema.FromRow::from_row(r))
  }
  hydrate_task_cards(db, joined)
}

///|
pub async fn list_changed_tasks_since(
  db : @orm_query.Db,
  project_id : String,
  since_ms : Int64,
) -> Array[@contract.TaskCardDto] raise @codec.DataError {
  let rows : Array[@orm_schema.SqlRow] = @orm_query.raw_query(
    db,
    "SELECT t.id, t.project_id, p.name AS project_name, p.kind AS project_kind, p.color AS project_color, t.column_id, c.name AS column_name, t.title, (CASE WHEN LENGTH(t.description_md) > 0 THEN 1 ELSE 0 END) AS has_description, t.priority, t.due_at, t.planned_today_date, t.completed_at, t.position, t.version FROM tasks t JOIN projects p ON p.id = t.project_id JOIN columns c ON c.id = t.column_id WHERE t.project_id = :pid AND t.deleted_at IS NULL AND t.updated_at > :since ORDER BY t.updated_at ASC",
    params=[
      ("pid", @orm_schema.SqlValue::Text(project_id)),
      ("since", @orm_schema.SqlValue::Int64(since_ms)),
    ],
  )
  hydrate_sql_rows(db, rows)
}

///|
pub async fn list_deleted_task_ids_since(
  db : @orm_query.Db,
  project_id : String,
  since_ms : Int64,
) -> Array[String] raise @codec.DataError {
  let rows : Array[@orm_schema.SqlRow] = @orm_query.raw_query(
    db,
    "SELECT id FROM tasks WHERE project_id = :pid AND deleted_at IS NOT NULL AND deleted_at > :since",
    params=[
      ("pid", @orm_schema.SqlValue::Text(project_id)),
      ("since", @orm_schema.SqlValue::Int64(since_ms)),
    ],
  )
  let out : Array[String] = []
  for r in rows {
    out.push(r.decode_by_name("id"))
  }
  out
}

///|
fn build_safe_fts_query(raw : String) -> String {
  let cleaned = StringBuilder()
  for ch in raw.trim() {
    match ch {
      '"'
      | '\''
      | '*'
      | '^'
      | ':'
      | '('
      | ')'
      | '['
      | ']'
      | '{'
      | '}'
      | '+'
      | '-'
      | '!' => cleaned.write_char(' ')
      _ => cleaned.write_char(ch)
    }
  }
  let s = cleaned.to_string()
  let tokens : Array[String] = []
  for part in s.split(" ") {
    let tok = part.trim().to_owned()
    if !tok.is_empty() {
      tokens.push("\"\{tok}\"*")
    }
  }
  tokens.join(" ")
}

///|
pub async fn fts_search_user_tasks(
  db : @orm_query.Db,
  user_id~ : String,
  query~ : String,
  project_id~ : String?,
  assignee_id~ : String?,
  limit~ : Int32,
) -> Array[@contract.TaskCardDto] raise @codec.DataError {
  let clean_raw = query.trim().to_owned()
  if clean_raw.is_empty() {
    return []
  }
  let capped_limit = if limit < 1 {
    1
  } else if limit > 100 {
    100
  } else {
    limit
  }

  let fts_expr = build_safe_fts_query(clean_raw)
  let base_filters : Array[String] = [
    "pm.user_id = ?", "p.deleted_at IS NULL", "t.deleted_at IS NULL",
  ]
  let extra_params : Array[@orm_schema.SqlValue] = [
    @orm_schema.SqlValue::Text(user_id),
  ]
  match project_id {
    Some(pid) if !pid.trim().is_empty() => {
      base_filters.push("t.project_id = ?")
      extra_params.push(@orm_schema.SqlValue::Text(pid.trim().to_owned()))
    }
    _ => ()
  }
  match assignee_id {
    Some(aid) if !aid.trim().is_empty() => {
      base_filters.push(
        "EXISTS (SELECT 1 FROM task_assignees ta WHERE ta.task_id = t.id AND ta.user_id = ?)",
      )
      extra_params.push(@orm_schema.SqlValue::Text(aid.trim().to_owned()))
    }
    _ => ()
  }

  let fts_rows : Array[@orm_schema.SqlRow] = if !fts_expr.is_empty() {
    let fts_params : Array[@orm_schema.SqlValue] = [
      @orm_schema.SqlValue::Text(fts_expr),
    ]
    for p in extra_params {
      fts_params.push(p)
    }
    fts_params.push(@orm_schema.SqlValue::Int32(capped_limit))
    let where_clause = base_filters.join(" AND ")
    exec_query(
      db,
      "SELECT t.id, t.project_id, p.name AS project_name, p.kind AS project_kind, p.color AS project_color, t.column_id, c.name AS column_name, t.title, (CASE WHEN LENGTH(t.description_md) > 0 THEN 1 ELSE 0 END) AS has_description, t.priority, t.due_at, t.planned_today_date, t.completed_at, t.position, t.version FROM task_search_fts f JOIN tasks t ON t.id = f.task_id JOIN projects p ON p.id = t.project_id JOIN project_members pm ON pm.project_id = t.project_id JOIN columns c ON c.id = t.column_id WHERE task_search_fts MATCH ? AND \{where_clause} ORDER BY bm25(task_search_fts) ASC, t.updated_at DESC LIMIT ?",
      fts_params,
    ) catch {
      _ => []
    }
  } else {
    []
  }

  if !fts_rows.is_empty() {
    return hydrate_sql_rows(db, fts_rows)
  }

  // Fallback for CJK substrings not separated by unicode61 word boundaries
  let like_pattern = "%\{clean_raw}%"
  let like_params : Array[@orm_schema.SqlValue] = []
  for p in extra_params {
    like_params.push(p)
  }
  for _i in 0..<4 {
    like_params.push(@orm_schema.SqlValue::Text(like_pattern))
  }
  like_params.push(@orm_schema.SqlValue::Int32(capped_limit))
  let where_clause = base_filters.join(" AND ")
  let like_rows = exec_query(
    db,
    "SELECT t.id, t.project_id, p.name AS project_name, p.kind AS project_kind, p.color AS project_color, t.column_id, c.name AS column_name, t.title, (CASE WHEN LENGTH(t.description_md) > 0 THEN 1 ELSE 0 END) AS has_description, t.priority, t.due_at, t.planned_today_date, t.completed_at, t.position, t.version FROM tasks t JOIN projects p ON p.id = t.project_id JOIN project_members pm ON pm.project_id = t.project_id JOIN columns c ON c.id = t.column_id WHERE \{where_clause} AND (t.title LIKE ? OR t.description_md LIKE ? OR EXISTS (SELECT 1 FROM subtasks st WHERE st.task_id = t.id AND st.title LIKE ?) OR EXISTS (SELECT 1 FROM comments cm WHERE cm.task_id = t.id AND cm.body_md LIKE ?)) ORDER BY t.updated_at DESC LIMIT ?",
    like_params,
  )
  hydrate_sql_rows(db, like_rows)
}

///|
pub(all) struct AttachmentRecord {
  dto : @contract.AttachmentDto
  storage_key : String
}

///|
pub async fn insert_attachment(
  db : @orm_query.Db,
  id~ : String,
  project_id~ : String,
  task_id~ : String,
  uploader_id~ : String,
  file_name~ : String,
  content_type~ : String,
  size_bytes~ : Int64,
  storage_key~ : String,
  now_ms~ : Int64,
) -> Unit raise @codec.DataError {
  ignore(
    @orm_query.raw_exec(
      db,
      "INSERT INTO attachments (id, project_id, task_id, comment_id, uploader_id, file_name, content_type, size_bytes, storage_key, created_at) VALUES (:id, :pid, :tid, NULL, :uid, :fname, :ct, :sz, :skey, :now)",
      params=[
        ("id", @orm_schema.SqlValue::Text(id)),
        ("pid", @orm_schema.SqlValue::Text(project_id)),
        ("tid", @orm_schema.SqlValue::Text(task_id)),
        ("uid", @orm_schema.SqlValue::Text(uploader_id)),
        ("fname", @orm_schema.SqlValue::Text(file_name)),
        ("ct", @orm_schema.SqlValue::Text(content_type)),
        ("sz", @orm_schema.SqlValue::Int64(size_bytes)),
        ("skey", @orm_schema.SqlValue::Text(storage_key)),
        ("now", @orm_schema.SqlValue::Int64(now_ms)),
      ],
    ),
  )
}

///|
pub async fn find_attachment_by_id(
  db : @orm_query.Db,
  attachment_id : String,
) -> AttachmentRecord? raise @codec.DataError {
  let rows : Array[@orm_schema.SqlRow] = @orm_query.raw_query(
    db,
    "SELECT id, project_id, task_id, comment_id, uploader_id, file_name, content_type, size_bytes, storage_key, created_at FROM attachments WHERE id = :id LIMIT 1",
    params=[("id", @orm_schema.SqlValue::Text(attachment_id))],
  )
  if rows.is_empty() {
    None
  } else {
    let r = rows[0]
    let cid : String? = r.decode_by_name("comment_id")
    Some({
      dto: {
        id: r.decode_by_name("id"),
        project_id: r.decode_by_name("project_id"),
        task_id: r.decode_by_name("task_id"),
        comment_id: to_nullable_str(cid),
        uploader_id: r.decode_by_name("uploader_id"),
        file_name: r.decode_by_name("file_name"),
        content_type: r.decode_by_name("content_type"),
        size_bytes: r.decode_by_name("size_bytes"),
        created_at_ms: r.decode_by_name("created_at"),
      },
      storage_key: r.decode_by_name("storage_key"),
    })
  }
}

///|
pub async fn delete_attachment_row(
  db : @orm_query.Db,
  attachment_id : String,
) -> Unit raise @codec.DataError {
  ignore(
    @orm_query.raw_exec(db, "DELETE FROM attachments WHERE id = :id", params=[
      ("id", @orm_schema.SqlValue::Text(attachment_id)),
    ]),
  )
}
