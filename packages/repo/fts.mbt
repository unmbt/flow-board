///|
pub(all) struct FtsContentSnapshot {
  task_id : String
  project_id : String
  title : String
  description_md : String
  subtasks_text : String
  comments_text : String
}

///|
pub async fn load_fts_snapshot(
  db : @orm_query.Db,
  task_id : String,
) -> FtsContentSnapshot? raise @codec.DataError {
  let t_rows : Array[@orm_schema.SqlRow] = @orm_query.raw_query(
    db,
    "SELECT id, project_id, title, description_md FROM tasks WHERE id = :tid AND deleted_at IS NULL AND archived_at IS NULL LIMIT 1",
    params=[("tid", @orm_schema.SqlValue::Text(task_id))],
  )
  if t_rows.is_empty() {
    return None
  }
  let s_rows : Array[@orm_schema.SqlRow] = @orm_query.raw_query(
    db,
    "SELECT title FROM subtasks WHERE task_id = :tid ORDER BY position ASC",
    params=[("tid", @orm_schema.SqlValue::Text(task_id))],
  )
  let s_parts : Array[String] = []
  for r in s_rows {
    s_parts.push(r.decode_by_name("title"))
  }
  let c_rows : Array[@orm_schema.SqlRow] = @orm_query.raw_query(
    db,
    "SELECT body_md FROM comments WHERE task_id = :tid ORDER BY created_at ASC",
    params=[("tid", @orm_schema.SqlValue::Text(task_id))],
  )
  let c_parts : Array[String] = []
  for r in c_rows {
    c_parts.push(r.decode_by_name("body_md"))
  }
  Some({
    task_id,
    project_id: t_rows[0].decode_by_name("project_id"),
    title: t_rows[0].decode_by_name("title"),
    description_md: t_rows[0].decode_by_name("description_md"),
    subtasks_text: s_parts.join("\n"),
    comments_text: c_parts.join("\n"),
  })
}

///|
pub async fn write_fts_delete(
  exec : &@driver.SqlExecutor,
  task_id : String,
) -> Unit raise @codec.DataError {
  ignore(
    @orm_query.raw_exec(
      exec,
      "DELETE FROM task_search_fts WHERE task_id = :tid",
      params=[("tid", @orm_schema.SqlValue::Text(task_id))],
    ),
  )
}

///|
pub async fn write_fts_upsert(
  exec : &@driver.SqlExecutor,
  snap : FtsContentSnapshot,
) -> Unit raise @codec.DataError {
  write_fts_delete(exec, snap.task_id)
  ignore(
    @orm_query.raw_exec(
      exec,
      "INSERT INTO task_search_fts (task_id, project_id, title, description_text, subtasks_text, comments_text) VALUES (:tid, :pid, :title, :desc, :subs, :comms)",
      params=[
        ("tid", @orm_schema.SqlValue::Text(snap.task_id)),
        ("pid", @orm_schema.SqlValue::Text(snap.project_id)),
        ("title", @orm_schema.SqlValue::Text(snap.title)),
        ("desc", @orm_schema.SqlValue::Text(snap.description_md)),
        ("subs", @orm_schema.SqlValue::Text(snap.subtasks_text)),
        ("comms", @orm_schema.SqlValue::Text(snap.comments_text)),
      ],
    ),
  )
}

///|
/// Rebuilds the FTS5 entry for a task using a pre-read snapshot and a pure-write transaction.
pub async fn refresh_task_fts(db : @orm_query.Db, task_id : String) -> Unit {
  let maybe_snap = load_fts_snapshot(db, task_id)
  db.transaction(tx => {
    match maybe_snap {
      Some(snap) => write_fts_upsert(tx, snap)
      None => write_fts_delete(tx, task_id)
    }
  })
}
