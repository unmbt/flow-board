///|
pub(all) struct TaskRawRow {
  id : String
  project_id : String
  column_id : String
  prev_column_id : String?
  title : String
  description_md : String
  priority : Int32
  due_at : Int64?
  remind_at : Int64?
  planned_today_date : String?
  completed_at : Int64?
  position : String
  creator_id : String
  version : Int32
  archived_at : Int64?
  deleted_at : Int64?
  deleted_by : String?
  created_at : Int64
  updated_at : Int64
}

///|
pub impl @orm_schema.FromRow for TaskRawRow with fn from_row(row) -> TaskRawRow raise @codec.DataError {
  {
    id: row.decode_by_name("id"),
    project_id: row.decode_by_name("project_id"),
    column_id: row.decode_by_name("column_id"),
    prev_column_id: row.decode_by_name("prev_column_id"),
    title: row.decode_by_name("title"),
    description_md: row.decode_by_name("description_md"),
    priority: row.decode_by_name("priority"),
    due_at: row.decode_by_name("due_at"),
    remind_at: row.decode_by_name("remind_at"),
    planned_today_date: row.decode_by_name("planned_today_date"),
    completed_at: row.decode_by_name("completed_at"),
    position: row.decode_by_name("position"),
    creator_id: row.decode_by_name("creator_id"),
    version: row.decode_by_name("version"),
    archived_at: row.decode_by_name("archived_at"),
    deleted_at: row.decode_by_name("deleted_at"),
    deleted_by: row.decode_by_name("deleted_by"),
    created_at: row.decode_by_name("created_at"),
    updated_at: row.decode_by_name("updated_at"),
  }
}

///|
pub async fn find_task_raw(
  db : @orm_query.Db,
  task_id : String,
  include_deleted~ : Bool = false,
) -> TaskRawRow? raise @codec.DataError {
  let del_cond = if include_deleted { "" } else { " AND deleted_at IS NULL" }
  let rows : Array[TaskRawRow] = @orm_query.raw_query(
    db,
    "SELECT id, project_id, column_id, prev_column_id, title, description_md, priority, due_at, remind_at, planned_today_date, completed_at, position, creator_id, version, archived_at, deleted_at, deleted_by, created_at, updated_at FROM tasks WHERE id = :tid\{del_cond} LIMIT 1",
    params=[("tid", @orm_schema.SqlValue::Text(task_id))],
  )
  if rows.is_empty() {
    None
  } else {
    Some(rows[0])
  }
}

///|
pub async fn get_task_card_by_id(
  db : @orm_query.Db,
  task_id : String,
) -> @contract.TaskCardDto? raise @codec.DataError {
  let rows : Array[TaskJoinedRow] = @orm_query.raw_query(
    db,
    "SELECT t.id, t.project_id, p.name AS project_name, p.kind AS project_kind, p.color AS project_color, t.column_id, c.name AS column_name, t.title, (CASE WHEN LENGTH(t.description_md) > 0 THEN 1 ELSE 0 END) AS has_description, t.priority, t.due_at, t.planned_today_date, t.completed_at, t.position, t.version FROM tasks t JOIN projects p ON p.id = t.project_id JOIN columns c ON c.id = t.column_id WHERE t.id = :tid AND t.deleted_at IS NULL LIMIT 1",
    params=[("tid", @orm_schema.SqlValue::Text(task_id))],
  )
  if rows.is_empty() {
    None
  } else {
    let cards = hydrate_task_cards(db, rows)
    if cards.is_empty() {
      None
    } else {
      Some(cards[0])
    }
  }
}

///|
pub async fn list_column_task_positions(
  db : @orm_query.Db,
  column_id : String,
) -> Array[(String, String)] raise @codec.DataError {
  let rows : Array[@orm_schema.SqlRow] = @orm_query.raw_query(
    db,
    "SELECT id, position FROM tasks WHERE column_id = :cid AND deleted_at IS NULL AND archived_at IS NULL ORDER BY position ASC",
    params=[("cid", @orm_schema.SqlValue::Text(column_id))],
  )
  let out : Array[(String, String)] = []
  for r in rows {
    out.push((r.decode_by_name("id"), r.decode_by_name("position")))
  }
  out
}

///|
pub async fn list_task_assignee_ids(
  db : @orm_query.Db,
  task_id : String,
) -> Array[String] raise @codec.DataError {
  let rows : Array[@orm_schema.SqlRow] = @orm_query.raw_query(
    db,
    "SELECT user_id FROM task_assignees WHERE task_id = :tid ORDER BY is_primary DESC, assigned_at ASC",
    params=[("tid", @orm_schema.SqlValue::Text(task_id))],
  )
  rows.map(r => r.decode_by_name("user_id"))
}

///|
pub async fn insert_activity_log_stmt(
  exec : &@driver.SqlExecutor,
  id~ : String,
  project_id~ : String,
  task_id~ : String?,
  actor_id~ : String,
  action~ : String,
  payload_json~ : String,
  created_at~ : Int64,
) -> Unit raise @codec.DataError {
  let tid_sql = match task_id {
    Some(t) => @orm_schema.SqlValue::Text(t)
    None => @orm_schema.SqlValue::Null
  }
  ignore(
    @orm_query.raw_exec(
      exec,
      "INSERT INTO activity_logs (id, project_id, task_id, actor_id, action, payload_json, created_at) VALUES (:id, :pid, :tid, :actor, :act, :payload, :now)",
      params=[
        ("id", @orm_schema.SqlValue::Text(id)),
        ("pid", @orm_schema.SqlValue::Text(project_id)),
        ("tid", tid_sql),
        ("actor", @orm_schema.SqlValue::Text(actor_id)),
        ("act", @orm_schema.SqlValue::Text(action)),
        ("payload", @orm_schema.SqlValue::Text(payload_json)),
        ("now", @orm_schema.SqlValue::Int64(created_at)),
      ],
    ),
  )
}

///|
pub async fn insert_notification_stmt(
  exec : &@driver.SqlExecutor,
  id~ : String,
  user_id~ : String,
  project_id~ : String?,
  task_id~ : String?,
  actor_id~ : String?,
  kind~ : String,
  title~ : String,
  body~ : String,
  created_at~ : Int64,
) -> Unit raise @codec.DataError {
  let pid_sql = match project_id {
    Some(p) => @orm_schema.SqlValue::Text(p)
    None => @orm_schema.SqlValue::Null
  }
  let tid_sql = match task_id {
    Some(t) => @orm_schema.SqlValue::Text(t)
    None => @orm_schema.SqlValue::Null
  }
  let aid_sql = match actor_id {
    Some(a) => @orm_schema.SqlValue::Text(a)
    None => @orm_schema.SqlValue::Null
  }
  ignore(
    @orm_query.raw_exec(
      exec,
      "INSERT INTO notifications (id, user_id, project_id, task_id, actor_id, kind, title, body, created_at) VALUES (:id, :uid, :pid, :tid, :aid, :kind, :title, :body, :now)",
      params=[
        ("id", @orm_schema.SqlValue::Text(id)),
        ("uid", @orm_schema.SqlValue::Text(user_id)),
        ("pid", pid_sql),
        ("tid", tid_sql),
        ("aid", aid_sql),
        ("kind", @orm_schema.SqlValue::Text(kind)),
        ("title", @orm_schema.SqlValue::Text(title)),
        ("body", @orm_schema.SqlValue::Text(body)),
        ("now", @orm_schema.SqlValue::Int64(created_at)),
      ],
    ),
  )
}

///|
pub async fn create_task_tx(
  db : @orm_query.Db,
  task_id~ : String,
  project_id~ : String,
  column_id~ : String,
  title~ : String,
  description_md~ : String,
  priority~ : Int32,
  due_at~ : Int64?,
  remind_at~ : Int64?,
  planned_today_date~ : String?,
  completed_at~ : Int64?,
  position~ : String,
  creator_id~ : String,
  assignee_ids~ : Array[String],
  tag_ids~ : Array[String],
  activity_id~ : String,
  notif_ids~ : Array[(String, String)],
  now_ms~ : Int64,
) -> Unit {
  let due_sql = match due_at {
    Some(v) => @orm_schema.SqlValue::Int64(v)
    None => @orm_schema.SqlValue::Null
  }
  let rem_sql = match remind_at {
    Some(v) => @orm_schema.SqlValue::Int64(v)
    None => @orm_schema.SqlValue::Null
  }
  let ptd_sql = match planned_today_date {
    Some(v) => @orm_schema.SqlValue::Text(v)
    None => @orm_schema.SqlValue::Null
  }
  let comp_sql = match completed_at {
    Some(v) => @orm_schema.SqlValue::Int64(v)
    None => @orm_schema.SqlValue::Null
  }
  db.transaction(tx => {
    ignore(
      @orm_query.raw_exec(
        tx,
        "INSERT INTO tasks (id, project_id, column_id, title, description_md, priority, due_at, remind_at, planned_today_date, completed_at, position, creator_id, version, created_at, updated_at) VALUES (:id, :pid, :cid, :title, :desc, :prio, :due, :rem, :ptd, :comp, :pos, :creator, 1, :now, :now)",
        params=[
          ("id", @orm_schema.SqlValue::Text(task_id)),
          ("pid", @orm_schema.SqlValue::Text(project_id)),
          ("cid", @orm_schema.SqlValue::Text(column_id)),
          ("title", @orm_schema.SqlValue::Text(title)),
          ("desc", @orm_schema.SqlValue::Text(description_md)),
          ("prio", @orm_schema.SqlValue::Int32(priority)),
          ("due", due_sql),
          ("rem", rem_sql),
          ("ptd", ptd_sql),
          ("comp", comp_sql),
          ("pos", @orm_schema.SqlValue::Text(position)),
          ("creator", @orm_schema.SqlValue::Text(creator_id)),
          ("now", @orm_schema.SqlValue::Int64(now_ms)),
        ],
      ),
    )
    for i in 0..<assignee_ids.length() {
      ignore(
        @orm_query.raw_exec(
          tx,
          "INSERT OR IGNORE INTO task_assignees (task_id, user_id, is_primary, assigned_at) VALUES (:tid, :uid, :prim, :now)",
          params=[
            ("tid", @orm_schema.SqlValue::Text(task_id)),
            ("uid", @orm_schema.SqlValue::Text(assignee_ids[i])),
            ("prim", @orm_schema.SqlValue::Int32(if i == 0 { 1 } else { 0 })),
            ("now", @orm_schema.SqlValue::Int64(now_ms)),
          ],
        ),
      )
    }
    for tg_id in tag_ids {
      ignore(
        @orm_query.raw_exec(
          tx,
          "INSERT OR IGNORE INTO task_tags (task_id, tag_id) VALUES (:tid, :tgid)",
          params=[
            ("tid", @orm_schema.SqlValue::Text(task_id)),
            ("tgid", @orm_schema.SqlValue::Text(tg_id)),
          ],
        ),
      )
    }
    insert_activity_log_stmt(
      tx,
      id=activity_id,
      project_id~,
      task_id=Some(task_id),
      actor_id=creator_id,
      action="task.created",
      payload_json="{\"title\":\{Json::string(title).stringify()}}",
      created_at=now_ms,
    )
    for pair in notif_ids {
      insert_notification_stmt(
        tx,
        id=pair.0,
        user_id=pair.1,
        project_id=Some(project_id),
        task_id=Some(task_id),
        actor_id=Some(creator_id),
        kind="assigned",
        title="被指派新任务：\{title}",
        body="",
        created_at=now_ms,
      )
    }
    write_fts_upsert(tx, {
      task_id,
      project_id,
      title,
      description_md,
      subtasks_text: "",
      comments_text: "",
    })
  })
}

///|
/// Single-statement CAS update outside transaction so `rows_affected` is accurate on both SQLite and D1.
pub async fn update_task_cas(
  db : @orm_query.Db,
  task_id~ : String,
  expected_version~ : Int32,
  title~ : String,
  description_md~ : String,
  priority~ : Int32,
  due_at~ : Int64?,
  remind_at~ : Int64?,
  planned_today_date~ : String?,
  now_ms~ : Int64,
) -> Bool raise @codec.DataError {
  let due_sql = match due_at {
    Some(v) => @orm_schema.SqlValue::Int64(v)
    None => @orm_schema.SqlValue::Null
  }
  let rem_sql = match remind_at {
    Some(v) => @orm_schema.SqlValue::Int64(v)
    None => @orm_schema.SqlValue::Null
  }
  let ptd_sql = match planned_today_date {
    Some(v) => @orm_schema.SqlValue::Text(v)
    None => @orm_schema.SqlValue::Null
  }
  let res = @orm_query.raw_exec(
    db,
    "UPDATE tasks SET title = :title, description_md = :desc, priority = :prio, due_at = :due, remind_at = :rem, planned_today_date = :ptd, version = version + 1, updated_at = :now WHERE id = :tid AND version = :ver AND deleted_at IS NULL",
    params=[
      ("title", @orm_schema.SqlValue::Text(title)),
      ("desc", @orm_schema.SqlValue::Text(description_md)),
      ("prio", @orm_schema.SqlValue::Int32(priority)),
      ("due", due_sql),
      ("rem", rem_sql),
      ("ptd", ptd_sql),
      ("now", @orm_schema.SqlValue::Int64(now_ms)),
      ("tid", @orm_schema.SqlValue::Text(task_id)),
      ("ver", @orm_schema.SqlValue::Int32(expected_version)),
    ],
  )
  res.rows_affected > 0L
}

///|
pub async fn replace_task_assignees_and_tags_tx(
  db : @orm_query.Db,
  task_id~ : String,
  project_id~ : String,
  actor_id~ : String,
  replace_assignees~ : Array[String]?,
  primary_assignee_id~ : String?,
  replace_tags~ : Array[String]?,
  activity_id~ : String,
  notif_ids~ : Array[(String, String)],
  task_title~ : String,
  now_ms~ : Int64,
) -> Unit {
  db.transaction(tx => {
    match replace_assignees {
      Some(ids) => {
        ignore(
          @orm_query.raw_exec(
            tx,
            "DELETE FROM task_assignees WHERE task_id = :tid",
            params=[("tid", @orm_schema.SqlValue::Text(task_id))],
          ),
        )
        for i in 0..<ids.length() {
          let is_prim = match primary_assignee_id {
            Some(pid) => ids[i] == pid
            None => i == 0
          }
          ignore(
            @orm_query.raw_exec(
              tx,
              "INSERT OR IGNORE INTO task_assignees (task_id, user_id, is_primary, assigned_at) VALUES (:tid, :uid, :prim, :now)",
              params=[
                ("tid", @orm_schema.SqlValue::Text(task_id)),
                ("uid", @orm_schema.SqlValue::Text(ids[i])),
                ("prim", @orm_schema.SqlValue::Int32(bool_to_i32(is_prim))),
                ("now", @orm_schema.SqlValue::Int64(now_ms)),
              ],
            ),
          )
        }
      }
      None => ()
    }
    match replace_tags {
      Some(tids) => {
        ignore(
          @orm_query.raw_exec(
            tx,
            "DELETE FROM task_tags WHERE task_id = :tid",
            params=[("tid", @orm_schema.SqlValue::Text(task_id))],
          ),
        )
        for tgid in tids {
          ignore(
            @orm_query.raw_exec(
              tx,
              "INSERT OR IGNORE INTO task_tags (task_id, tag_id) VALUES (:tid, :tgid)",
              params=[
                ("tid", @orm_schema.SqlValue::Text(task_id)),
                ("tgid", @orm_schema.SqlValue::Text(tgid)),
              ],
            ),
          )
        }
      }
      None => ()
    }
    insert_activity_log_stmt(
      tx,
      id=activity_id,
      project_id~,
      task_id=Some(task_id),
      actor_id~,
      action="task.updated",
      payload_json="{}",
      created_at=now_ms,
    )
    for pair in notif_ids {
      insert_notification_stmt(
        tx,
        id=pair.0,
        user_id=pair.1,
        project_id=Some(project_id),
        task_id=Some(task_id),
        actor_id=Some(actor_id),
        kind="assigned",
        title="被指派任务：\{task_title}",
        body="",
        created_at=now_ms,
      )
    }
  })
}

///|
pub async fn move_task_cas(
  db : @orm_query.Db,
  task_id~ : String,
  expected_version~ : Int32,
  project_id~ : String,
  column_id~ : String,
  prev_column_id~ : String?,
  completed_at~ : Int64?,
  position~ : String,
  now_ms~ : Int64,
) -> Bool raise @codec.DataError {
  let prev_sql = match prev_column_id {
    Some(p) => @orm_schema.SqlValue::Text(p)
    None => @orm_schema.SqlValue::Null
  }
  let comp_sql = match completed_at {
    Some(c) => @orm_schema.SqlValue::Int64(c)
    None => @orm_schema.SqlValue::Null
  }
  let res = @orm_query.raw_exec(
    db,
    "UPDATE tasks SET project_id = :pid, column_id = :cid, prev_column_id = :prev, completed_at = :comp, position = :pos, version = version + 1, updated_at = :now WHERE id = :tid AND version = :ver AND deleted_at IS NULL",
    params=[
      ("pid", @orm_schema.SqlValue::Text(project_id)),
      ("cid", @orm_schema.SqlValue::Text(column_id)),
      ("prev", prev_sql),
      ("comp", comp_sql),
      ("pos", @orm_schema.SqlValue::Text(position)),
      ("now", @orm_schema.SqlValue::Int64(now_ms)),
      ("tid", @orm_schema.SqlValue::Text(task_id)),
      ("ver", @orm_schema.SqlValue::Int32(expected_version)),
    ],
  )
  res.rows_affected > 0L
}

///|
pub async fn set_task_archived(
  db : @orm_query.Db,
  task_id~ : String,
  project_id~ : String,
  actor_id~ : String,
  archived~ : Bool,
  activity_id~ : String,
  now_ms~ : Int64,
) -> Unit {
  let arch_sql = if archived {
    @orm_schema.SqlValue::Int64(now_ms)
  } else {
    @orm_schema.SqlValue::Null
  }
  let maybe_snap = if archived { None } else { load_fts_snapshot(db, task_id) }
  db.transaction(tx => {
    ignore(
      @orm_query.raw_exec(
        tx,
        "UPDATE tasks SET archived_at = :arch, version = version + 1, updated_at = :now WHERE id = :tid AND deleted_at IS NULL",
        params=[
          ("arch", arch_sql),
          ("now", @orm_schema.SqlValue::Int64(now_ms)),
          ("tid", @orm_schema.SqlValue::Text(task_id)),
        ],
      ),
    )
    insert_activity_log_stmt(
      tx,
      id=activity_id,
      project_id~,
      task_id=Some(task_id),
      actor_id~,
      action=if archived { "task.archived" } else { "task.unarchived" },
      payload_json="{}",
      created_at=now_ms,
    )
    if archived {
      write_fts_delete(tx, task_id)
    } else {
      match maybe_snap {
        Some(s) => write_fts_upsert(tx, s)
        None => ()
      }
    }
  })
}

///|
pub async fn soft_delete_task_tx(
  db : @orm_query.Db,
  task_id~ : String,
  project_id~ : String,
  actor_id~ : String,
  activity_id~ : String,
  now_ms~ : Int64,
) -> Unit {
  db.transaction(tx => {
    ignore(
      @orm_query.raw_exec(
        tx,
        "UPDATE tasks SET deleted_at = :now, deleted_by = :uid, version = version + 1, updated_at = :now WHERE id = :tid AND deleted_at IS NULL",
        params=[
          ("now", @orm_schema.SqlValue::Int64(now_ms)),
          ("uid", @orm_schema.SqlValue::Text(actor_id)),
          ("tid", @orm_schema.SqlValue::Text(task_id)),
        ],
      ),
    )
    insert_activity_log_stmt(
      tx,
      id=activity_id,
      project_id~,
      task_id=Some(task_id),
      actor_id~,
      action="task.deleted",
      payload_json="{}",
      created_at=now_ms,
    )
    write_fts_delete(tx, task_id)
  })
}

///|
pub async fn restore_task_tx(
  db : @orm_query.Db,
  task_id~ : String,
  project_id~ : String,
  column_id~ : String,
  actor_id~ : String,
  activity_id~ : String,
  now_ms~ : Int64,
) -> Unit {
  db.transaction(tx => {
    ignore(
      @orm_query.raw_exec(
        tx,
        "UPDATE tasks SET deleted_at = NULL, deleted_by = NULL, archived_at = NULL, column_id = :cid, version = version + 1, updated_at = :now WHERE id = :tid",
        params=[
          ("cid", @orm_schema.SqlValue::Text(column_id)),
          ("now", @orm_schema.SqlValue::Int64(now_ms)),
          ("tid", @orm_schema.SqlValue::Text(task_id)),
        ],
      ),
    )
    insert_activity_log_stmt(
      tx,
      id=activity_id,
      project_id~,
      task_id=Some(task_id),
      actor_id~,
      action="task.restored",
      payload_json="{}",
      created_at=now_ms,
    )
  })
  refresh_task_fts(db, task_id)
}

///|
pub async fn list_archived_done_tasks_page(
  db : @orm_query.Db,
  project_id : String,
  done_cutoff_ms : Int64,
  cursor_opt : String?,
  limit : Int32,
) -> @schema.CursorPage[@contract.TaskCardDto] raise @codec.DataError {
  let eff_limit = if limit <= 0 {
    30
  } else if limit > 100 {
    100
  } else {
    limit
  }
  let fetch_n = eff_limit + 1
  let (cursor_cond, params) = match cursor_opt {
    Some(cur) if !cur.is_empty() =>
      match cur.find("|") {
        Some(sep) => {
          let ts = @string.parse_int64(cur[:sep]) catch { _ => done_cutoff_ms }
          let id = cur[sep + 1:].to_owned()
          (
            " AND (t.completed_at < ? OR (t.completed_at = ? AND t.id < ?))",
            [
              @orm_schema.SqlValue::Text(project_id),
              @orm_schema.SqlValue::Int64(done_cutoff_ms),
              @orm_schema.SqlValue::Int64(ts),
              @orm_schema.SqlValue::Int64(ts),
              @orm_schema.SqlValue::Text(id),
              @orm_schema.SqlValue::Int32(fetch_n),
            ],
          )
        }
        None =>
          (
            "",
            [
              @orm_schema.SqlValue::Text(project_id),
              @orm_schema.SqlValue::Int64(done_cutoff_ms),
              @orm_schema.SqlValue::Int32(fetch_n),
            ],
          )
      }
    _ =>
      (
        "",
        [
          @orm_schema.SqlValue::Text(project_id),
          @orm_schema.SqlValue::Int64(done_cutoff_ms),
          @orm_schema.SqlValue::Int32(fetch_n),
        ],
      )
  }
  let rows = exec_query(
    db,
    "SELECT t.id, t.project_id, p.name AS project_name, p.kind AS project_kind, p.color AS project_color, t.column_id, c.name AS column_name, t.title, (CASE WHEN LENGTH(t.description_md) > 0 THEN 1 ELSE 0 END) AS has_description, t.priority, t.due_at, t.planned_today_date, t.completed_at, t.position, t.version FROM tasks t JOIN projects p ON p.id = t.project_id JOIN columns c ON c.id = t.column_id WHERE t.project_id = ? AND t.deleted_at IS NULL AND t.archived_at IS NULL AND t.completed_at IS NOT NULL AND t.completed_at < ?\{cursor_cond} ORDER BY t.completed_at DESC, t.id DESC LIMIT ?",
    params,
  )
  let has_more = rows.length() > eff_limit
  let slice_len = if has_more { eff_limit } else { rows.length() }
  let joined : Array[TaskJoinedRow] = []
  for i in 0..<slice_len {
    joined.push(@orm_schema.FromRow::from_row(rows[i]))
  }
  let items = hydrate_task_cards(db, joined)
  let next_cursor : String? = if has_more && !items.is_empty() {
    let last = items[items.length() - 1]
    match last.completed_at_ms {
      @schema.Nullable::Value(ms) => Some("\{ms}|\{last.id}")
      @schema.Nullable::Null => None
    }
  } else {
    None
  }
  { items, next_cursor, has_more, }
}

///|
pub async fn list_task_subtasks(
  db : @orm_query.Db,
  task_id : String,
) -> Array[@contract.SubtaskDto] raise @codec.DataError {
  let rows : Array[@orm_schema.SqlRow] = @orm_query.raw_query(
    db,
    "SELECT id, task_id, title, is_done, position FROM subtasks WHERE task_id = :tid ORDER BY position ASC",
    params=[("tid", @orm_schema.SqlValue::Text(task_id))],
  )
  let out : Array[@contract.SubtaskDto] = []
  for r in rows {
    let done_i : Int32 = r.decode_by_name("is_done")
    out.push({
      id: r.decode_by_name("id"),
      task_id: r.decode_by_name("task_id"),
      title: r.decode_by_name("title"),
      is_done: done_i != 0,
      position: r.decode_by_name("position"),
    })
  }
  out
}

///|
pub(all) struct SubtaskRow {
  id : String
  task_id : String
  title : String
  is_done : Bool
  position : String
}

///|
pub async fn find_subtask_by_id(
  db : @orm_query.Db,
  subtask_id : String,
) -> SubtaskRow? raise @codec.DataError {
  let rows : Array[@orm_schema.SqlRow] = @orm_query.raw_query(
    db,
    "SELECT id, task_id, title, is_done, position FROM subtasks WHERE id = :sid LIMIT 1",
    params=[("sid", @orm_schema.SqlValue::Text(subtask_id))],
  )
  if rows.is_empty() {
    None
  } else {
    let done_i : Int32 = rows[0].decode_by_name("is_done")
    Some({
      id: rows[0].decode_by_name("id"),
      task_id: rows[0].decode_by_name("task_id"),
      title: rows[0].decode_by_name("title"),
      is_done: done_i != 0,
      position: rows[0].decode_by_name("position"),
    })
  }
}

///|
pub async fn insert_subtask(
  db : @orm_query.Db,
  id~ : String,
  task_id~ : String,
  title~ : String,
  position~ : String,
  now_ms~ : Int64,
) -> Unit {
  ignore(
    @orm_query.raw_exec(
      db,
      "INSERT INTO subtasks (id, task_id, title, is_done, position, created_at, updated_at) VALUES (:id, :tid, :title, 0, :pos, :now, :now)",
      params=[
        ("id", @orm_schema.SqlValue::Text(id)),
        ("tid", @orm_schema.SqlValue::Text(task_id)),
        ("title", @orm_schema.SqlValue::Text(title)),
        ("pos", @orm_schema.SqlValue::Text(position)),
        ("now", @orm_schema.SqlValue::Int64(now_ms)),
      ],
    ),
  )
  refresh_task_fts(db, task_id)
}

///|
pub async fn update_subtask(
  db : @orm_query.Db,
  subtask_id~ : String,
  task_id~ : String,
  title~ : String,
  is_done~ : Bool,
  position~ : String,
  now_ms~ : Int64,
) -> Unit {
  ignore(
    @orm_query.raw_exec(
      db,
      "UPDATE subtasks SET title = :title, is_done = :done, position = :pos, updated_at = :now WHERE id = :sid",
      params=[
        ("title", @orm_schema.SqlValue::Text(title)),
        ("done", @orm_schema.SqlValue::Int32(bool_to_i32(is_done))),
        ("pos", @orm_schema.SqlValue::Text(position)),
        ("now", @orm_schema.SqlValue::Int64(now_ms)),
        ("sid", @orm_schema.SqlValue::Text(subtask_id)),
      ],
    ),
  )
  refresh_task_fts(db, task_id)
}

///|
pub async fn delete_subtask(
  db : @orm_query.Db,
  subtask_id~ : String,
  task_id~ : String,
) -> Unit {
  ignore(
    @orm_query.raw_exec(db, "DELETE FROM subtasks WHERE id = :sid", params=[
      ("sid", @orm_schema.SqlValue::Text(subtask_id)),
    ]),
  )
  refresh_task_fts(db, task_id)
}

///|
pub async fn list_task_comments(
  db : @orm_query.Db,
  task_id : String,
) -> Array[@contract.CommentDto] raise @codec.DataError {
  let rows : Array[@orm_schema.SqlRow] = @orm_query.raw_query(
    db,
    "SELECT c.id, c.task_id, c.author_id, u.display_name AS author_name, u.avatar_color AS author_avatar_color, c.body_md, c.mentions_json, c.created_at FROM comments c JOIN users u ON u.id = c.author_id WHERE c.task_id = :tid ORDER BY c.created_at ASC",
    params=[("tid", @orm_schema.SqlValue::Text(task_id))],
  )
  let out : Array[@contract.CommentDto] = []
  for r in rows {
    let raw_m : String = r.decode_by_name("mentions_json")
    let mentioned : Array[String] = @json.from_json(
      @json.parse(raw_m[:]) catch {
        _ => Json::array([])
      },
    ) catch {
      _ => []
    }
    out.push({
      id: r.decode_by_name("id"),
      task_id: r.decode_by_name("task_id"),
      author_id: r.decode_by_name("author_id"),
      author_name: r.decode_by_name("author_name"),
      author_avatar_color: r.decode_by_name("author_avatar_color"),
      body_md: r.decode_by_name("body_md"),
      mentioned_user_ids: mentioned,
      created_at_ms: r.decode_by_name("created_at"),
    })
  }
  out
}

///|
pub async fn list_task_activities(
  db : @orm_query.Db,
  task_id : String,
) -> Array[@contract.ActivityLogDto] raise @codec.DataError {
  let rows : Array[@orm_schema.SqlRow] = @orm_query.raw_query(
    db,
    "SELECT a.id, a.project_id, a.task_id, a.actor_id, u.display_name AS actor_name, a.action, a.payload_json, a.created_at FROM activity_logs a JOIN users u ON u.id = a.actor_id WHERE a.task_id = :tid ORDER BY a.created_at ASC",
    params=[("tid", @orm_schema.SqlValue::Text(task_id))],
  )
  let out : Array[@contract.ActivityLogDto] = []
  for r in rows {
    let tid : String? = r.decode_by_name("task_id")
    out.push({
      id: r.decode_by_name("id"),
      project_id: r.decode_by_name("project_id"),
      task_id: to_nullable_str(tid),
      actor_id: r.decode_by_name("actor_id"),
      actor_name: r.decode_by_name("actor_name"),
      action: r.decode_by_name("action"),
      payload_json: r.decode_by_name("payload_json"),
      created_at_ms: r.decode_by_name("created_at"),
    })
  }
  out
}

///|
pub async fn list_task_attachments(
  db : @orm_query.Db,
  task_id : String,
) -> Array[@contract.AttachmentDto] raise @codec.DataError {
  let rows : Array[@orm_schema.SqlRow] = @orm_query.raw_query(
    db,
    "SELECT id, project_id, task_id, comment_id, uploader_id, file_name, content_type, size_bytes, created_at FROM attachments WHERE task_id = :tid ORDER BY created_at ASC",
    params=[("tid", @orm_schema.SqlValue::Text(task_id))],
  )
  let out : Array[@contract.AttachmentDto] = []
  for r in rows {
    let cid : String? = r.decode_by_name("comment_id")
    out.push({
      id: r.decode_by_name("id"),
      project_id: r.decode_by_name("project_id"),
      task_id: r.decode_by_name("task_id"),
      comment_id: to_nullable_str(cid),
      uploader_id: r.decode_by_name("uploader_id"),
      file_name: r.decode_by_name("file_name"),
      content_type: r.decode_by_name("content_type"),
      size_bytes: r.decode_by_name("size_bytes"),
      created_at_ms: r.decode_by_name("created_at"),
    })
  }
  out
}

///|
pub async fn create_comment_tx(
  db : @orm_query.Db,
  comment_id~ : String,
  project_id~ : String,
  task_id~ : String,
  task_title~ : String,
  author_id~ : String,
  body_md~ : String,
  mentioned_user_ids~ : Array[String],
  attachment_ids~ : Array[String],
  activity_id~ : String,
  notif_ids~ : Array[(String, String)],
  now_ms~ : Int64,
) -> Unit {
  let mentions_json = ToJson::to_json(mentioned_user_ids).stringify()
  db.transaction(tx => {
    ignore(
      @orm_query.raw_exec(
        tx,
        "INSERT INTO comments (id, task_id, author_id, body_md, mentions_json, created_at, updated_at) VALUES (:id, :tid, :aid, :body, :mj, :now, :now)",
        params=[
          ("id", @orm_schema.SqlValue::Text(comment_id)),
          ("tid", @orm_schema.SqlValue::Text(task_id)),
          ("aid", @orm_schema.SqlValue::Text(author_id)),
          ("body", @orm_schema.SqlValue::Text(body_md)),
          ("mj", @orm_schema.SqlValue::Text(mentions_json)),
          ("now", @orm_schema.SqlValue::Int64(now_ms)),
        ],
      ),
    )
    for att_id in attachment_ids {
      ignore(
        @orm_query.raw_exec(
          tx,
          "UPDATE attachments SET comment_id = :cid WHERE id = :aid AND task_id = :tid",
          params=[
            ("cid", @orm_schema.SqlValue::Text(comment_id)),
            ("aid", @orm_schema.SqlValue::Text(att_id)),
            ("tid", @orm_schema.SqlValue::Text(task_id)),
          ],
        ),
      )
    }
    insert_activity_log_stmt(
      tx,
      id=activity_id,
      project_id~,
      task_id=Some(task_id),
      actor_id=author_id,
      action="comment.created",
      payload_json="{\"comment_id\":\{Json::string(comment_id).stringify()}}",
      created_at=now_ms,
    )
    for pair in notif_ids {
      insert_notification_stmt(
        tx,
        id=pair.0,
        user_id=pair.1,
        project_id=Some(project_id),
        task_id=Some(task_id),
        actor_id=Some(author_id),
        kind="mentioned",
        title="在任务「\{task_title}」中 @提及了你",
        body=body_md,
        created_at=now_ms,
      )
    }
  })
  refresh_task_fts(db, task_id)
}

///|
pub async fn find_active_edit_lock(
  db : @orm_query.Db,
  task_id : String,
  now_ms : Int64,
) -> @contract.EditLockDto? raise @codec.DataError {
  let rows : Array[@orm_schema.SqlRow] = @orm_query.raw_query(
    db,
    "SELECT l.task_id, l.field_name, l.holder_user_id, u.display_name AS holder_name, l.lease_token, l.expires_at FROM edit_locks l JOIN users u ON u.id = l.holder_user_id WHERE l.task_id = :tid AND l.field_name = 'description' AND l.expires_at >= :now LIMIT 1",
    params=[
      ("tid", @orm_schema.SqlValue::Text(task_id)),
      ("now", @orm_schema.SqlValue::Int64(now_ms)),
    ],
  )
  if rows.is_empty() {
    None
  } else {
    Some({
      task_id: rows[0].decode_by_name("task_id"),
      field_name: rows[0].decode_by_name("field_name"),
      holder_user_id: rows[0].decode_by_name("holder_user_id"),
      holder_name: rows[0].decode_by_name("holder_name"),
      lease_token: rows[0].decode_by_name("lease_token"),
      expires_at_ms: rows[0].decode_by_name("expires_at"),
    })
  }
}

///|
pub async fn clear_task_tags_stmt(
  tx : @orm_query.DbTx,
  task_id : String,
) -> Unit raise @codec.DataError {
  ignore(
    @orm_query.raw_exec(tx, "DELETE FROM task_tags WHERE task_id = :tid", params=[
      ("tid", @orm_schema.SqlValue::Text(task_id)),
    ]),
  )
}

///|
pub async fn find_tasks_project_map(
  db : @orm_query.Db,
  task_ids : Array[String],
) -> Array[(String, String)] raise @codec.DataError {
  let out : Array[(String, String)] = []
  for chunk in chunk_ids(task_ids, max_chunk=80) {
    let ph = sql_placeholders(chunk.length())
    let rows = exec_query(
      db,
      "SELECT id, project_id FROM tasks WHERE deleted_at IS NULL AND id IN (\{ph})",
      text_params(chunk),
    )
    for r in rows {
      out.push((r.decode_by_name("id"), r.decode_by_name("project_id")))
    }
  }
  out
}

///|
pub async fn batch_assign_tasks_tx(
  db : @orm_query.Db,
  task_ids~ : Array[String],
  assignee_id~ : String,
  now_ms~ : Int64,
) -> Unit {
  let chunks = chunk_ids(task_ids, max_chunk=75)
  db.transaction(tx => {
    for chunk in chunks {
      let ph = named_placeholders(chunk.length(), start=3)
      let params : Array[(String, @orm_schema.SqlValue)] = [
        ("p1", @orm_schema.SqlValue::Text(assignee_id)),
        ("p2", @orm_schema.SqlValue::Int64(now_ms)),
      ]
      for tid in chunk {
        params.push(
          ("p\{params.length() + 1}", @orm_schema.SqlValue::Text(tid)),
        )
      }
      ignore(
        @orm_query.raw_exec(
          tx,
          "INSERT OR IGNORE INTO task_assignees (task_id, user_id, is_primary, assigned_at) SELECT id, :p1, 0, :p2 FROM tasks WHERE id IN (\{ph})",
          params~,
        ),
      )
      let u_ph = named_placeholders(chunk.length(), start=2)
      let u_params : Array[(String, @orm_schema.SqlValue)] = [
        ("p1", @orm_schema.SqlValue::Int64(now_ms)),
      ]
      for tid in chunk {
        u_params.push(
          ("p\{u_params.length() + 1}", @orm_schema.SqlValue::Text(tid)),
        )
      }
      ignore(
        @orm_query.raw_exec(
          tx,
          "UPDATE tasks SET version = version + 1, updated_at = :p1 WHERE id IN (\{u_ph})",
          params=u_params,
        ),
      )
    }
  })
}

///|
pub async fn batch_shift_due_days_tx(
  db : @orm_query.Db,
  task_ids~ : Array[String],
  delta_ms~ : Int64,
  now_ms~ : Int64,
) -> Unit {
  let chunks = chunk_ids(task_ids, max_chunk=75)
  db.transaction(tx => {
    for chunk in chunks {
      let ph = named_placeholders(chunk.length(), start=3)
      let params : Array[(String, @orm_schema.SqlValue)] = [
        ("p1", @orm_schema.SqlValue::Int64(delta_ms)),
        ("p2", @orm_schema.SqlValue::Int64(now_ms)),
      ]
      for tid in chunk {
        params.push(
          ("p\{params.length() + 1}", @orm_schema.SqlValue::Text(tid)),
        )
      }
      ignore(
        @orm_query.raw_exec(
          tx,
          "UPDATE tasks SET due_at = CASE WHEN due_at IS NULL THEN NULL ELSE due_at + :p1 END, version = version + 1, updated_at = :p2 WHERE id IN (\{ph})",
          params~,
        ),
      )
    }
  })
}

///|
pub async fn batch_move_column_tx(
  db : @orm_query.Db,
  task_ids~ : Array[String],
  target_column_id~ : String,
  target_is_done~ : Bool,
  now_ms~ : Int64,
) -> Unit {
  let chunks = chunk_ids(task_ids, max_chunk=70)
  db.transaction(tx => {
    for chunk in chunks {
      let ph = named_placeholders(chunk.length(), start=4)
      let params : Array[(String, @orm_schema.SqlValue)] = [
        ("p1", @orm_schema.SqlValue::Text(target_column_id)),
        ("p2", @orm_schema.SqlValue::Int32(bool_to_i32(target_is_done))),
        ("p3", @orm_schema.SqlValue::Int64(now_ms)),
      ]
      for tid in chunk {
        params.push(
          ("p\{params.length() + 1}", @orm_schema.SqlValue::Text(tid)),
        )
      }
      ignore(
        @orm_query.raw_exec(
          tx,
          "UPDATE tasks SET prev_column_id = CASE WHEN column_id <> :p1 THEN column_id ELSE prev_column_id END, column_id = :p1, completed_at = CASE WHEN :p2 = 1 THEN COALESCE(completed_at, :p3) ELSE NULL END, version = version + 1, updated_at = :p3 WHERE id IN (\{ph})",
          params~,
        ),
      )
    }
  })
}

///|
pub async fn batch_add_tags_tx(
  db : @orm_query.Db,
  task_ids~ : Array[String],
  tag_ids~ : Array[String],
  now_ms~ : Int64,
) -> Unit {
  let chunks = chunk_ids(task_ids, max_chunk=75)
  db.transaction(tx => {
    for chunk in chunks {
      for tg_id in tag_ids {
        let ph = named_placeholders(chunk.length(), start=2)
        let params : Array[(String, @orm_schema.SqlValue)] = [
          ("p1", @orm_schema.SqlValue::Text(tg_id)),
        ]
        for tid in chunk {
          params.push(
            ("p\{params.length() + 1}", @orm_schema.SqlValue::Text(tid)),
          )
        }
        ignore(
          @orm_query.raw_exec(
            tx,
            "INSERT OR IGNORE INTO task_tags (task_id, tag_id) SELECT id, :p1 FROM tasks WHERE id IN (\{ph})",
            params~,
          ),
        )
      }
      let u_ph = named_placeholders(chunk.length(), start=2)
      let u_params : Array[(String, @orm_schema.SqlValue)] = [
        ("p1", @orm_schema.SqlValue::Int64(now_ms)),
      ]
      for tid in chunk {
        u_params.push(
          ("p\{u_params.length() + 1}", @orm_schema.SqlValue::Text(tid)),
        )
      }
      ignore(
        @orm_query.raw_exec(
          tx,
          "UPDATE tasks SET version = version + 1, updated_at = :p1 WHERE id IN (\{u_ph})",
          params=u_params,
        ),
      )
    }
  })
}

///|
pub async fn batch_archive_tasks_tx(
  db : @orm_query.Db,
  task_ids~ : Array[String],
  archived~ : Bool,
  now_ms~ : Int64,
) -> Unit {
  let chunks = chunk_ids(task_ids, max_chunk=75)
  let arch_sql = if archived {
    @orm_schema.SqlValue::Int64(now_ms)
  } else {
    @orm_schema.SqlValue::Null
  }
  db.transaction(tx => {
    for chunk in chunks {
      let ph = named_placeholders(chunk.length(), start=3)
      let params : Array[(String, @orm_schema.SqlValue)] = [
        ("p1", arch_sql),
        ("p2", @orm_schema.SqlValue::Int64(now_ms)),
      ]
      for tid in chunk {
        params.push(
          ("p\{params.length() + 1}", @orm_schema.SqlValue::Text(tid)),
        )
      }
      ignore(
        @orm_query.raw_exec(
          tx,
          "UPDATE tasks SET archived_at = :p1, version = version + 1, updated_at = :p2 WHERE id IN (\{ph})",
          params~,
        ),
      )
    }
  })
}
