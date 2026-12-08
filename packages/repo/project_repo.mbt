///|
pub async fn update_project_fields(
  db : @orm_query.Db,
  project_id~ : String,
  name~ : String,
  color~ : String,
  announcement~ : String,
  default_view~ : String,
  viewer_can_comment~ : Bool,
  now_ms~ : Int64,
) -> Unit raise @codec.DataError {
  ignore(
    @orm_query.raw_exec(
      db,
      "UPDATE projects SET name = :name, color = :color, announcement = :ann, default_view = :dv, viewer_can_comment = :vcc, updated_at = :now WHERE id = :pid",
      params=[
        ("name", @orm_schema.SqlValue::Text(name)),
        ("color", @orm_schema.SqlValue::Text(color)),
        ("ann", @orm_schema.SqlValue::Text(announcement)),
        ("dv", @orm_schema.SqlValue::Text(default_view)),
        ("vcc", @orm_schema.SqlValue::Int32(bool_to_i32(viewer_can_comment))),
        ("now", @orm_schema.SqlValue::Int64(now_ms)),
        ("pid", @orm_schema.SqlValue::Text(project_id)),
      ],
    ),
  )
}

///|
pub async fn get_member_preferences(
  db : @orm_query.Db,
  project_id : String,
  user_id : String,
) -> (Bool, Bool, String)? raise @codec.DataError {
  let rows : Array[@orm_schema.SqlRow] = @orm_query.raw_query(
    db,
    "SELECT is_starred, is_pinned, sidebar_position FROM project_members WHERE project_id = :pid AND user_id = :uid LIMIT 1",
    params=[
      ("pid", @orm_schema.SqlValue::Text(project_id)),
      ("uid", @orm_schema.SqlValue::Text(user_id)),
    ],
  )
  if rows.is_empty() {
    None
  } else {
    let starred : Int32 = rows[0].decode_by_name("is_starred")
    let pinned : Int32 = rows[0].decode_by_name("is_pinned")
    let pos : String = rows[0].decode_by_name("sidebar_position")
    Some((starred != 0, pinned != 0, pos))
  }
}

///|
pub async fn update_member_preferences(
  db : @orm_query.Db,
  project_id~ : String,
  user_id~ : String,
  is_starred~ : Bool,
  is_pinned~ : Bool,
  sidebar_position~ : String,
) -> Unit raise @codec.DataError {
  ignore(
    @orm_query.raw_exec(
      db,
      "UPDATE project_members SET is_starred = :st, is_pinned = :pn, sidebar_position = :pos WHERE project_id = :pid AND user_id = :uid",
      params=[
        ("st", @orm_schema.SqlValue::Int32(bool_to_i32(is_starred))),
        ("pn", @orm_schema.SqlValue::Int32(bool_to_i32(is_pinned))),
        ("pos", @orm_schema.SqlValue::Text(sidebar_position)),
        ("pid", @orm_schema.SqlValue::Text(project_id)),
        ("uid", @orm_schema.SqlValue::Text(user_id)),
      ],
    ),
  )
}

///|
pub async fn transfer_project_ownership_tx(
  db : @orm_query.Db,
  project_id~ : String,
  old_owner_id~ : String,
  new_owner_id~ : String,
  now_ms~ : Int64,
) -> Unit {
  db.transaction(tx => {
    ignore(
      @orm_query.raw_exec(
        tx,
        "UPDATE projects SET owner_id = :new_owner, updated_at = :now WHERE id = :pid",
        params=[
          ("new_owner", @orm_schema.SqlValue::Text(new_owner_id)),
          ("now", @orm_schema.SqlValue::Int64(now_ms)),
          ("pid", @orm_schema.SqlValue::Text(project_id)),
        ],
      ),
    )
    ignore(
      @orm_query.raw_exec(
        tx,
        "UPDATE project_members SET role = 'admin' WHERE project_id = :pid AND user_id = :old_owner",
        params=[
          ("pid", @orm_schema.SqlValue::Text(project_id)),
          ("old_owner", @orm_schema.SqlValue::Text(old_owner_id)),
        ],
      ),
    )
    ignore(
      @orm_query.raw_exec(
        tx,
        "UPDATE project_members SET role = 'owner' WHERE project_id = :pid AND user_id = :new_owner",
        params=[
          ("pid", @orm_schema.SqlValue::Text(project_id)),
          ("new_owner", @orm_schema.SqlValue::Text(new_owner_id)),
        ],
      ),
    )
  })
}

///|
pub async fn soft_delete_project(
  db : @orm_query.Db,
  project_id~ : String,
  deleted_by~ : String,
  now_ms~ : Int64,
) -> Unit raise @codec.DataError {
  ignore(
    @orm_query.raw_exec(
      db,
      "UPDATE projects SET deleted_at = :now, deleted_by = :uid, updated_at = :now WHERE id = :pid AND deleted_at IS NULL",
      params=[
        ("now", @orm_schema.SqlValue::Int64(now_ms)),
        ("uid", @orm_schema.SqlValue::Text(deleted_by)),
        ("pid", @orm_schema.SqlValue::Text(project_id)),
      ],
    ),
  )
}

///|
pub(all) struct ColumnRow {
  id : String
  project_id : String
  name : String
  color : String
  position : String
  wip_limit : Int32?
  is_done_column : Bool
}

///|
pub async fn find_column_by_id(
  db : @orm_query.Db,
  column_id : String,
) -> ColumnRow? raise @codec.DataError {
  let rows : Array[@orm_schema.SqlRow] = @orm_query.raw_query(
    db,
    "SELECT id, project_id, name, color, position, wip_limit, is_done_column FROM columns WHERE id = :cid LIMIT 1",
    params=[("cid", @orm_schema.SqlValue::Text(column_id))],
  )
  if rows.is_empty() {
    None
  } else {
    let r = rows[0]
    let done_i : Int32 = r.decode_by_name("is_done_column")
    Some({
      id: r.decode_by_name("id"),
      project_id: r.decode_by_name("project_id"),
      name: r.decode_by_name("name"),
      color: r.decode_by_name("color"),
      position: r.decode_by_name("position"),
      wip_limit: r.decode_by_name("wip_limit"),
      is_done_column: done_i != 0,
    })
  }
}

///|
pub async fn insert_column(
  db : @orm_query.Db,
  id~ : String,
  project_id~ : String,
  name~ : String,
  color~ : String,
  position~ : String,
  wip_limit~ : Int32?,
  is_done~ : Bool,
  now_ms~ : Int64,
) -> Unit raise @codec.DataError {
  let wip_sql = match wip_limit {
    Some(w) => @orm_schema.SqlValue::Int32(w)
    None => @orm_schema.SqlValue::Null
  }
  ignore(
    @orm_query.raw_exec(
      db,
      "INSERT INTO columns (id, project_id, name, color, position, wip_limit, is_done_column, created_at, updated_at) VALUES (:id, :pid, :name, :color, :pos, :wip, :done, :now, :now)",
      params=[
        ("id", @orm_schema.SqlValue::Text(id)),
        ("pid", @orm_schema.SqlValue::Text(project_id)),
        ("name", @orm_schema.SqlValue::Text(name)),
        ("color", @orm_schema.SqlValue::Text(color)),
        ("pos", @orm_schema.SqlValue::Text(position)),
        ("wip", wip_sql),
        ("done", @orm_schema.SqlValue::Int32(bool_to_i32(is_done))),
        ("now", @orm_schema.SqlValue::Int64(now_ms)),
      ],
    ),
  )
}

///|
pub async fn update_column(
  db : @orm_query.Db,
  column_id~ : String,
  name~ : String,
  color~ : String,
  wip_limit~ : Int32?,
  position~ : String,
  now_ms~ : Int64,
) -> Unit raise @codec.DataError {
  let wip_sql = match wip_limit {
    Some(w) => @orm_schema.SqlValue::Int32(w)
    None => @orm_schema.SqlValue::Null
  }
  ignore(
    @orm_query.raw_exec(
      db,
      "UPDATE columns SET name = :name, color = :color, wip_limit = :wip, position = :pos, updated_at = :now WHERE id = :cid",
      params=[
        ("name", @orm_schema.SqlValue::Text(name)),
        ("color", @orm_schema.SqlValue::Text(color)),
        ("wip", wip_sql),
        ("pos", @orm_schema.SqlValue::Text(position)),
        ("now", @orm_schema.SqlValue::Int64(now_ms)),
        ("cid", @orm_schema.SqlValue::Text(column_id)),
      ],
    ),
  )
}

///|
pub async fn find_tag_by_id(
  db : @orm_query.Db,
  tag_id : String,
) -> @contract.TagDto? raise @codec.DataError {
  let rows : Array[@orm_schema.SqlRow] = @orm_query.raw_query(
    db,
    "SELECT id, project_id, name, color FROM tags WHERE id = :tid LIMIT 1",
    params=[("tid", @orm_schema.SqlValue::Text(tag_id))],
  )
  if rows.is_empty() {
    None
  } else {
    Some({
      id: rows[0].decode_by_name("id"),
      project_id: rows[0].decode_by_name("project_id"),
      name: rows[0].decode_by_name("name"),
      color: rows[0].decode_by_name("color"),
    })
  }
}

///|
pub async fn insert_tag(
  db : @orm_query.Db,
  id~ : String,
  project_id~ : String,
  name~ : String,
  color~ : String,
  now_ms~ : Int64,
) -> Unit raise @codec.DataError {
  ignore(
    @orm_query.raw_exec(
      db,
      "INSERT INTO tags (id, project_id, name, color, created_at) VALUES (:id, :pid, :name, :color, :now)",
      params=[
        ("id", @orm_schema.SqlValue::Text(id)),
        ("pid", @orm_schema.SqlValue::Text(project_id)),
        ("name", @orm_schema.SqlValue::Text(name)),
        ("color", @orm_schema.SqlValue::Text(color)),
        ("now", @orm_schema.SqlValue::Int64(now_ms)),
      ],
    ),
  )
}

///|
pub async fn update_tag(
  db : @orm_query.Db,
  tag_id~ : String,
  name~ : String,
  color~ : String,
) -> Unit raise @codec.DataError {
  ignore(
    @orm_query.raw_exec(
      db,
      "UPDATE tags SET name = :name, color = :color WHERE id = :tid",
      params=[
        ("name", @orm_schema.SqlValue::Text(name)),
        ("color", @orm_schema.SqlValue::Text(color)),
        ("tid", @orm_schema.SqlValue::Text(tag_id)),
      ],
    ),
  )
}

///|
pub async fn delete_tag(
  db : @orm_query.Db,
  tag_id : String,
) -> Unit raise @codec.DataError {
  ignore(
    @orm_query.raw_exec(db, "DELETE FROM tags WHERE id = :tid", params=[
      ("tid", @orm_schema.SqlValue::Text(tag_id)),
    ]),
  )
}

///|
pub async fn count_older_done_tasks(
  db : @orm_query.Db,
  project_id : String,
  done_cutoff_ms : Int64,
) -> Int32 raise @codec.DataError {
  let rows : Array[@orm_schema.SqlRow] = @orm_query.raw_query(
    db,
    "SELECT COUNT(*) AS cnt FROM tasks WHERE project_id = :pid AND deleted_at IS NULL AND archived_at IS NULL AND completed_at IS NOT NULL AND completed_at < :cutoff",
    params=[
      ("pid", @orm_schema.SqlValue::Text(project_id)),
      ("cutoff", @orm_schema.SqlValue::Int64(done_cutoff_ms)),
    ],
  )
  if rows.is_empty() {
    0
  } else {
    let c : Int64 = rows[0].decode_by_name("cnt")
    c.to_int()
  }
}

///|
pub async fn list_board_tasks_filtered(
  db : @orm_query.Db,
  project_id~ : String,
  viewer_user_id~ : String,
  now_ms~ : Int64,
  done_cutoff_ms~ : Int64,
  query~ : @contract.BoardQuery,
) -> Array[@contract.TaskCardDto] raise @codec.DataError {
  let filters : Array[String] = [
    "t.project_id = ?", "t.deleted_at IS NULL", "t.archived_at IS NULL", "(t.completed_at IS NULL OR t.completed_at >= ?)",
  ]
  let params : Array[@orm_schema.SqlValue] = [
    @orm_schema.SqlValue::Text(project_id),
    @orm_schema.SqlValue::Int64(done_cutoff_ms),
  ]

  if query.hide_completed.unwrap_or(false) {
    filters.push("t.completed_at IS NULL")
  }
  if query.only_mine.unwrap_or(false) {
    filters.push(
      "EXISTS (SELECT 1 FROM task_assignees ta WHERE ta.task_id = t.id AND ta.user_id = ?)",
    )
    params.push(@orm_schema.SqlValue::Text(viewer_user_id))
  }
  if query.only_overdue.unwrap_or(false) {
    filters.push(
      "t.completed_at IS NULL AND t.due_at IS NOT NULL AND t.due_at < ?",
    )
    params.push(@orm_schema.SqlValue::Int64(now_ms))
  }
  match query.assignee_id {
    Some(aid) if !aid.is_empty() => {
      filters.push(
        "EXISTS (SELECT 1 FROM task_assignees ta2 WHERE ta2.task_id = t.id AND ta2.user_id = ?)",
      )
      params.push(@orm_schema.SqlValue::Text(aid))
    }
    _ => ()
  }
  match query.priority {
    Some(pr) => {
      filters.push("t.priority = ?")
      params.push(@orm_schema.SqlValue::Int32(pr))
    }
    None => ()
  }
  match query.tag_id {
    Some(tid) if !tid.is_empty() => {
      filters.push(
        "EXISTS (SELECT 1 FROM task_tags tt WHERE tt.task_id = t.id AND tt.tag_id = ?)",
      )
      params.push(@orm_schema.SqlValue::Text(tid))
    }
    _ => ()
  }

  let order_by = match query.sort {
    Some("priority") => "t.priority ASC, t.position ASC"
    Some("due_at") =>
      "CASE WHEN t.due_at IS NULL THEN 1 ELSE 0 END ASC, t.due_at ASC, t.position ASC"
    Some("created_desc") => "t.created_at DESC"
    _ => "c.position ASC, t.position ASC"
  }
  let where_sql = filters.join(" AND ")
  let sql = "SELECT t.id, t.project_id, p.name AS project_name, p.kind AS project_kind, p.color AS project_color, t.column_id, c.name AS column_name, t.title, (CASE WHEN LENGTH(t.description_md) > 0 THEN 1 ELSE 0 END) AS has_description, t.priority, t.due_at, t.planned_today_date, t.completed_at, t.position, t.version FROM tasks t JOIN projects p ON p.id = t.project_id JOIN columns c ON c.id = t.column_id WHERE \{where_sql} ORDER BY \{order_by}"
  let rows = exec_query(db, sql, params)
  let joined : Array[TaskJoinedRow] = []
  for r in rows {
    joined.push(@orm_schema.FromRow::from_row(r))
  }
  hydrate_task_cards(db, joined)
}
