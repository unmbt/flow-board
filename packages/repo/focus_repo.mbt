///|
pub(all) struct TaskJoinedRow {
  id : String
  project_id : String
  project_name : String
  project_kind : String
  project_color : String
  column_id : String
  column_name : String
  title : String
  has_description : Int32
  priority : Int32
  due_at : Int64?
  planned_today_date : String?
  completed_at : Int64?
  position : String
  version : Int32
}

///|
impl @orm_schema.FromRow for TaskJoinedRow with fn from_row(row) -> TaskJoinedRow raise @codec.DataError {
  {
    id: row.decode_by_name("id"),
    project_id: row.decode_by_name("project_id"),
    project_name: row.decode_by_name("project_name"),
    project_kind: row.decode_by_name("project_kind"),
    project_color: row.decode_by_name("project_color"),
    column_id: row.decode_by_name("column_id"),
    column_name: row.decode_by_name("column_name"),
    title: row.decode_by_name("title"),
    has_description: row.decode_by_name("has_description"),
    priority: row.decode_by_name("priority"),
    due_at: row.decode_by_name("due_at"),
    planned_today_date: row.decode_by_name("planned_today_date"),
    completed_at: row.decode_by_name("completed_at"),
    position: row.decode_by_name("position"),
    version: row.decode_by_name("version"),
  }
}

///|
fn to_nullable_i64(v : Int64?) -> @schema.Nullable[Int64] {
  match v {
    Some(x) => @schema.Nullable::Value(x)
    None => @schema.Nullable::Null
  }
}

///|
fn to_nullable_str(v : String?) -> @schema.Nullable[String] {
  match v {
    Some(s) => @schema.Nullable::Value(s)
    None => @schema.Nullable::Null
  }
}

///|
fn to_nullable_i32(v : Int32?) -> @schema.Nullable[Int32] {
  match v {
    Some(x) => @schema.Nullable::Value(x)
    None => @schema.Nullable::Null
  }
}

///|
/// Hydrates assignees, tags, subtask progress counts, and comment counts for a list of tasks
/// using chunked (`<= 80` params) batch queries so D1's 100-param ceiling is never hit.
pub async fn hydrate_task_cards(
  db : @orm_query.Db,
  raw_tasks : Array[TaskJoinedRow],
) -> Array[@contract.TaskCardDto] raise @codec.DataError {
  if raw_tasks.is_empty() {
    return []
  }
  let task_ids = raw_tasks.map(t => t.id)
  let assignees_map : Map[String, Array[@contract.UserBriefDto]] = Map([])
  let tags_map : Map[String, Array[@contract.TagDto]] = Map([])
  let subtask_map : Map[String, (Int32, Int32)] = Map([])
  let comment_map : Map[String, Int32] = Map([])

  for chunk in chunk_ids(task_ids) {
    let ph = sql_placeholders(chunk.length())
    let p = text_params(chunk)

    let a_rows = exec_query(
      db,
      "SELECT ta.task_id, u.id AS user_id, u.display_name, u.avatar_color FROM task_assignees ta JOIN users u ON u.id = ta.user_id WHERE ta.task_id IN (\{ph}) ORDER BY ta.is_primary DESC, ta.assigned_at ASC",
      p,
    )
    for r in a_rows {
      let tid : String = r.decode_by_name("task_id")
      let brief : @contract.UserBriefDto = {
        id: r.decode_by_name("user_id"),
        display_name: r.decode_by_name("display_name"),
        avatar_color: r.decode_by_name("avatar_color"),
      }
      match assignees_map.get(tid) {
        Some(arr) => arr.push(brief)
        None => assignees_map[tid] = [brief]
      }
    }

    let t_rows = exec_query(
      db,
      "SELECT tt.task_id, tg.id, tg.project_id, tg.name, tg.color FROM task_tags tt JOIN tags tg ON tg.id = tt.tag_id WHERE tt.task_id IN (\{ph}) ORDER BY tg.name ASC",
      p,
    )
    for r in t_rows {
      let tid : String = r.decode_by_name("task_id")
      let tag : @contract.TagDto = {
        id: r.decode_by_name("id"),
        project_id: r.decode_by_name("project_id"),
        name: r.decode_by_name("name"),
        color: r.decode_by_name("color"),
      }
      match tags_map.get(tid) {
        Some(arr) => arr.push(tag)
        None => tags_map[tid] = [tag]
      }
    }

    let s_rows = exec_query(
      db,
      "SELECT task_id, COUNT(*) AS total_cnt, COALESCE(SUM(is_done), 0) AS done_cnt FROM subtasks WHERE task_id IN (\{ph}) GROUP BY task_id",
      p,
    )
    for r in s_rows {
      let tid : String = r.decode_by_name("task_id")
      let total : Int64 = r.decode_by_name("total_cnt")
      let done : Int64 = r.decode_by_name("done_cnt")
      subtask_map[tid] = (done.to_int(), total.to_int())
    }

    let c_rows = exec_query(
      db,
      "SELECT task_id, COUNT(*) AS cnt FROM comments WHERE task_id IN (\{ph}) GROUP BY task_id",
      p,
    )
    for r in c_rows {
      let tid : String = r.decode_by_name("task_id")
      let cnt : Int64 = r.decode_by_name("cnt")
      comment_map[tid] = cnt.to_int()
    }
  }

  let out : Array[@contract.TaskCardDto] = Array(capacity=raw_tasks.length())
  for t in raw_tasks {
    let (sd, st) = subtask_map.get(t.id).unwrap_or((0, 0))
    out.push({
      id: t.id,
      project_id: t.project_id,
      project_name: t.project_name,
      project_kind: t.project_kind,
      project_color: t.project_color,
      column_id: t.column_id,
      column_name: t.column_name,
      title: t.title,
      has_description: t.has_description != 0,
      priority: t.priority,
      due_at_ms: to_nullable_i64(t.due_at),
      planned_today_date: to_nullable_str(t.planned_today_date),
      completed_at_ms: to_nullable_i64(t.completed_at),
      position: t.position,
      version: t.version,
      subtask_done: sd,
      subtask_total: st,
      comment_count: comment_map.get(t.id).unwrap_or(0),
      assignees: assignees_map.get(t.id).unwrap_or([]),
      tags: tags_map.get(t.id).unwrap_or([]),
    })
  }
  out
}

///|
pub async fn list_user_sidebar_projects(
  db : @orm_query.Db,
  user_id : String,
) -> Array[@contract.ProjectSidebarItemDto] raise @codec.DataError {
  let rows = @orm_query.raw_query(
    db,
    "SELECT p.id, p.kind, p.name, p.color, p.default_view, pm.role, pm.is_starred, pm.is_pinned, pm.sidebar_position, (SELECT COUNT(*) FROM tasks t WHERE t.project_id = p.id AND t.deleted_at IS NULL AND t.archived_at IS NULL AND t.completed_at IS NULL) AS open_cnt FROM project_members pm JOIN projects p ON p.id = pm.project_id WHERE pm.user_id = :uid AND p.deleted_at IS NULL AND p.archived_at IS NULL ORDER BY pm.is_pinned DESC, pm.sidebar_position ASC, p.created_at ASC",
    params=[("uid", @orm_schema.SqlValue::Text(user_id))],
  )
  let out : Array[@contract.ProjectSidebarItemDto] = []
  for r in rows {
    let row : @orm_schema.SqlRow = r
    let starred : Int32 = row.decode_by_name("is_starred")
    let pinned : Int32 = row.decode_by_name("is_pinned")
    let open_cnt : Int64 = row.decode_by_name("open_cnt")
    out.push({
      id: row.decode_by_name("id"),
      kind: row.decode_by_name("kind"),
      name: row.decode_by_name("name"),
      color: row.decode_by_name("color"),
      default_view: row.decode_by_name("default_view"),
      role: row.decode_by_name("role"),
      is_starred: starred != 0,
      is_pinned: pinned != 0,
      sidebar_position: row.decode_by_name("sidebar_position"),
      open_task_count: open_cnt.to_int(),
    })
  }
  out
}

///|
pub async fn count_unread_notifications(
  db : @orm_query.Db,
  user_id : String,
) -> Int32 raise @codec.DataError {
  let rows : Array[@orm_schema.SqlRow] = @orm_query.raw_query(
    db,
    "SELECT COUNT(*) AS cnt FROM notifications WHERE user_id = :uid AND read_at IS NULL",
    params=[("uid", @orm_schema.SqlValue::Text(user_id))],
  )
  if rows.is_empty() {
    0
  } else {
    let c : Int64 = rows[0].decode_by_name("cnt")
    c.to_int()
  }
}

///|
pub async fn get_project_with_role(
  db : @orm_query.Db,
  project_id : String,
  user_id : String,
) -> (@contract.ProjectSummaryDto, @domain.MemberRole)? raise @codec.DataError {
  let rows : Array[@orm_schema.SqlRow] = @orm_query.raw_query(
    db,
    "SELECT p.id, p.kind, p.name, p.color, p.announcement, p.default_view, p.viewer_can_comment, p.owner_id, pm.role FROM projects p JOIN project_members pm ON pm.project_id = p.id WHERE p.id = :pid AND pm.user_id = :uid AND p.deleted_at IS NULL LIMIT 1",
    params=[
      ("pid", @orm_schema.SqlValue::Text(project_id)),
      ("uid", @orm_schema.SqlValue::Text(user_id)),
    ],
  )
  if rows.is_empty() {
    return None
  }
  let r = rows[0]
  let kind : String = r.decode_by_name("kind")
  let owner_id : String = r.decode_by_name("owner_id")
  if (kind == "inbox" || kind == "private") && owner_id != user_id {
    return None
  }
  let role_str : String = r.decode_by_name("role")
  let role = match @domain.MemberRole::parse(role_str[:]) {
    Some(mr) => mr
    None => return None
  }
  let vcc : Int32 = r.decode_by_name("viewer_can_comment")
  let summary : @contract.ProjectSummaryDto = {
    id: r.decode_by_name("id"),
    kind,
    name: r.decode_by_name("name"),
    color: r.decode_by_name("color"),
    announcement: r.decode_by_name("announcement"),
    default_view: r.decode_by_name("default_view"),
    viewer_can_comment: vcc != 0,
    owner_id,
    role: role_str,
  }
  Some((summary, role))
}

///|
pub async fn list_project_columns(
  db : @orm_query.Db,
  project_id : String,
) -> Array[@contract.ColumnDto] raise @codec.DataError {
  let rows : Array[@orm_schema.SqlRow] = @orm_query.raw_query(
    db,
    "SELECT id, project_id, name, color, position, wip_limit, is_done_column FROM columns WHERE project_id = :pid ORDER BY position ASC",
    params=[("pid", @orm_schema.SqlValue::Text(project_id))],
  )
  let out : Array[@contract.ColumnDto] = []
  for r in rows {
    let wip : Int32? = r.decode_by_name("wip_limit")
    let is_done : Int32 = r.decode_by_name("is_done_column")
    out.push({
      id: r.decode_by_name("id"),
      project_id: r.decode_by_name("project_id"),
      name: r.decode_by_name("name"),
      color: r.decode_by_name("color"),
      position: r.decode_by_name("position"),
      wip_limit: to_nullable_i32(wip),
      is_done_column: is_done != 0,
    })
  }
  out
}

///|
pub async fn list_project_tags(
  db : @orm_query.Db,
  project_id : String,
) -> Array[@contract.TagDto] raise @codec.DataError {
  let rows : Array[@orm_schema.SqlRow] = @orm_query.raw_query(
    db,
    "SELECT id, project_id, name, color FROM tags WHERE project_id = :pid ORDER BY name ASC",
    params=[("pid", @orm_schema.SqlValue::Text(project_id))],
  )
  let out : Array[@contract.TagDto] = []
  for r in rows {
    out.push({
      id: r.decode_by_name("id"),
      project_id: r.decode_by_name("project_id"),
      name: r.decode_by_name("name"),
      color: r.decode_by_name("color"),
    })
  }
  out
}

///|
pub async fn list_project_members(
  db : @orm_query.Db,
  project_id : String,
) -> Array[@contract.ProjectMemberDto] raise @codec.DataError {
  let rows : Array[@orm_schema.SqlRow] = @orm_query.raw_query(
    db,
    "SELECT pm.user_id, u.email, u.display_name, u.avatar_color, pm.role, pm.joined_at FROM project_members pm JOIN users u ON u.id = pm.user_id WHERE pm.project_id = :pid ORDER BY pm.joined_at ASC",
    params=[("pid", @orm_schema.SqlValue::Text(project_id))],
  )
  let out : Array[@contract.ProjectMemberDto] = []
  for r in rows {
    out.push({
      user_id: r.decode_by_name("user_id"),
      email: r.decode_by_name("email"),
      display_name: r.decode_by_name("display_name"),
      avatar_color: r.decode_by_name("avatar_color"),
      role: r.decode_by_name("role"),
      joined_at_ms: r.decode_by_name("joined_at"),
    })
  }
  out
}

///|
pub async fn list_tasks_for_project(
  db : @orm_query.Db,
  project_id : String,
  include_completed~ : Bool = true,
) -> Array[@contract.TaskCardDto] raise @codec.DataError {
  let done_filter = if include_completed {
    ""
  } else {
    " AND t.completed_at IS NULL"
  }
  let rows : Array[TaskJoinedRow] = @orm_query.raw_query(
    db,
    "SELECT t.id, t.project_id, p.name AS project_name, p.kind AS project_kind, p.color AS project_color, t.column_id, c.name AS column_name, t.title, (CASE WHEN LENGTH(t.description_md) > 0 THEN 1 ELSE 0 END) AS has_description, t.priority, t.due_at, t.planned_today_date, t.completed_at, t.position, t.version FROM tasks t JOIN projects p ON p.id = t.project_id JOIN columns c ON c.id = t.column_id WHERE t.project_id = :pid AND t.deleted_at IS NULL AND t.archived_at IS NULL\{done_filter} ORDER BY c.position ASC, t.position ASC",
    params=[("pid", @orm_schema.SqlValue::Text(project_id))],
  )
  hydrate_task_cards(db, rows)
}

///|
pub async fn find_user_inbox_id(
  db : @orm_query.Db,
  user_id : String,
) -> String? raise @codec.DataError {
  let rows : Array[@orm_schema.SqlRow] = @orm_query.raw_query(
    db,
    "SELECT id FROM projects WHERE owner_id = :uid AND kind = 'inbox' AND deleted_at IS NULL LIMIT 1",
    params=[("uid", @orm_schema.SqlValue::Text(user_id))],
  )
  if rows.is_empty() {
    None
  } else {
    Some(rows[0].decode_by_name("id"))
  }
}

///|
pub async fn list_today_candidate_tasks(
  db : @orm_query.Db,
  user_id : String,
  today_date : String,
  day_end_ms : Int64,
) -> Array[@contract.TaskCardDto] raise @codec.DataError {
  let rows : Array[TaskJoinedRow] = @orm_query.raw_query(
    db,
    "SELECT t.id, t.project_id, p.name AS project_name, p.kind AS project_kind, p.color AS project_color, t.column_id, c.name AS column_name, t.title, (CASE WHEN LENGTH(t.description_md) > 0 THEN 1 ELSE 0 END) AS has_description, t.priority, t.due_at, t.planned_today_date, t.completed_at, t.position, t.version FROM tasks t JOIN projects p ON p.id = t.project_id JOIN project_members pm ON pm.project_id = p.id AND pm.user_id = :uid JOIN columns c ON c.id = t.column_id WHERE p.deleted_at IS NULL AND p.archived_at IS NULL AND t.deleted_at IS NULL AND t.archived_at IS NULL AND t.completed_at IS NULL AND (EXISTS (SELECT 1 FROM task_assignees ta WHERE ta.task_id = t.id AND ta.user_id = :uid) OR (p.kind IN ('inbox', 'private') AND p.owner_id = :uid AND NOT EXISTS (SELECT 1 FROM task_assignees ta2 WHERE ta2.task_id = t.id))) AND ((t.due_at IS NOT NULL AND t.due_at < :day_end) OR t.planned_today_date = :today_date) ORDER BY t.priority ASC, t.due_at ASC, t.created_at ASC",
    params=[
      ("uid", @orm_schema.SqlValue::Text(user_id)),
      ("day_end", @orm_schema.SqlValue::Int64(day_end_ms)),
      ("today_date", @orm_schema.SqlValue::Text(today_date)),
    ],
  )
  hydrate_task_cards(db, rows)
}

///|
pub async fn list_upcoming_tasks(
  db : @orm_query.Db,
  user_id : String,
  day_start_ms : Int64,
) -> Array[@contract.TaskCardDto] raise @codec.DataError {
  let rows : Array[TaskJoinedRow] = @orm_query.raw_query(
    db,
    "SELECT t.id, t.project_id, p.name AS project_name, p.kind AS project_kind, p.color AS project_color, t.column_id, c.name AS column_name, t.title, (CASE WHEN LENGTH(t.description_md) > 0 THEN 1 ELSE 0 END) AS has_description, t.priority, t.due_at, t.planned_today_date, t.completed_at, t.position, t.version FROM tasks t JOIN projects p ON p.id = t.project_id JOIN project_members pm ON pm.project_id = p.id AND pm.user_id = :uid JOIN columns c ON c.id = t.column_id WHERE p.deleted_at IS NULL AND p.archived_at IS NULL AND t.deleted_at IS NULL AND t.archived_at IS NULL AND t.completed_at IS NULL AND t.due_at IS NOT NULL AND t.due_at >= :day_start AND (EXISTS (SELECT 1 FROM task_assignees ta WHERE ta.task_id = t.id AND ta.user_id = :uid) OR (p.kind IN ('inbox', 'private') AND p.owner_id = :uid AND NOT EXISTS (SELECT 1 FROM task_assignees ta2 WHERE ta2.task_id = t.id))) ORDER BY t.due_at ASC, t.priority ASC",
    params=[
      ("uid", @orm_schema.SqlValue::Text(user_id)),
      ("day_start", @orm_schema.SqlValue::Int64(day_start_ms)),
    ],
  )
  hydrate_task_cards(db, rows)
}

///|
pub async fn list_created_by_me_tasks(
  db : @orm_query.Db,
  user_id : String,
  project_id? : String,
  include_completed~ : Bool = false,
) -> Array[@contract.TaskCardDto] raise @codec.DataError {
  let done_filter = if include_completed {
    ""
  } else {
    " AND t.completed_at IS NULL"
  }
  let (proj_filter, params) = match project_id {
    Some(pid) if !pid.is_empty() =>
      (
        " AND t.project_id = :pid",
        [
          ("uid", @orm_schema.SqlValue::Text(user_id)),
          ("pid", @orm_schema.SqlValue::Text(pid)),
        ],
      )
    _ => ("", [("uid", @orm_schema.SqlValue::Text(user_id))])
  }
  let rows : Array[TaskJoinedRow] = @orm_query.raw_query(
    db,
    "SELECT t.id, t.project_id, p.name AS project_name, p.kind AS project_kind, p.color AS project_color, t.column_id, c.name AS column_name, t.title, (CASE WHEN LENGTH(t.description_md) > 0 THEN 1 ELSE 0 END) AS has_description, t.priority, t.due_at, t.planned_today_date, t.completed_at, t.position, t.version FROM tasks t JOIN projects p ON p.id = t.project_id JOIN project_members pm ON pm.project_id = p.id AND pm.user_id = :uid JOIN columns c ON c.id = t.column_id WHERE p.deleted_at IS NULL AND t.deleted_at IS NULL AND t.archived_at IS NULL AND t.creator_id = :uid\{done_filter}\{proj_filter} ORDER BY t.created_at DESC",
    params~,
  )
  hydrate_task_cards(db, rows)
}

///|
pub(all) struct InitColumnSeed {
  id : String
  name : String
  color : String
  position : String
  wip_limit : Int32?
  is_done : Bool
}

///|
pub(all) struct InitTagSeed {
  id : String
  name : String
  color : String
}

///|
pub(all) struct InitTaskSeed {
  id : String
  column_id : String
  title : String
  description_md : String
  priority : Int32
  position : String
}

///|
pub async fn create_project_with_seeds(
  db : @orm_query.Db,
  project_id~ : String,
  kind~ : String,
  name~ : String,
  color~ : String,
  announcement~ : String,
  default_view~ : String,
  owner_id~ : String,
  sidebar_position~ : String,
  columns~ : Array[InitColumnSeed],
  tags~ : Array[InitTagSeed],
  tasks~ : Array[InitTaskSeed],
  now_ms~ : Int64,
) -> Unit {
  db.transaction(tx => {
    ignore(
      @orm_query.raw_exec(
        tx,
        "INSERT INTO projects (id, kind, name, color, announcement, default_view, viewer_can_comment, owner_id, created_at, updated_at) VALUES (:id, :kind, :name, :color, :ann, :dv, 1, :owner, :now, :now)",
        params=[
          ("id", @orm_schema.SqlValue::Text(project_id)),
          ("kind", @orm_schema.SqlValue::Text(kind)),
          ("name", @orm_schema.SqlValue::Text(name)),
          ("color", @orm_schema.SqlValue::Text(color)),
          ("ann", @orm_schema.SqlValue::Text(announcement)),
          ("dv", @orm_schema.SqlValue::Text(default_view)),
          ("owner", @orm_schema.SqlValue::Text(owner_id)),
          ("now", @orm_schema.SqlValue::Int64(now_ms)),
        ],
      ),
    )
    ignore(
      @orm_query.raw_exec(
        tx,
        "INSERT INTO project_members (project_id, user_id, role, is_starred, is_pinned, sidebar_position, joined_at) VALUES (:pid, :uid, 'owner', 0, 0, :pos, :now)",
        params=[
          ("pid", @orm_schema.SqlValue::Text(project_id)),
          ("uid", @orm_schema.SqlValue::Text(owner_id)),
          ("pos", @orm_schema.SqlValue::Text(sidebar_position)),
          ("now", @orm_schema.SqlValue::Int64(now_ms)),
        ],
      ),
    )
    for col in columns {
      let wip_sql = match col.wip_limit {
        Some(w) => @orm_schema.SqlValue::Int32(w)
        None => @orm_schema.SqlValue::Null
      }
      ignore(
        @orm_query.raw_exec(
          tx,
          "INSERT INTO columns (id, project_id, name, color, position, wip_limit, is_done_column, created_at, updated_at) VALUES (:id, :pid, :name, :color, :pos, :wip, :done, :now, :now)",
          params=[
            ("id", @orm_schema.SqlValue::Text(col.id)),
            ("pid", @orm_schema.SqlValue::Text(project_id)),
            ("name", @orm_schema.SqlValue::Text(col.name)),
            ("color", @orm_schema.SqlValue::Text(col.color)),
            ("pos", @orm_schema.SqlValue::Text(col.position)),
            ("wip", wip_sql),
            ("done", @orm_schema.SqlValue::Int32(bool_to_i32(col.is_done))),
            ("now", @orm_schema.SqlValue::Int64(now_ms)),
          ],
        ),
      )
    }
    for tg in tags {
      ignore(
        @orm_query.raw_exec(
          tx,
          "INSERT INTO tags (id, project_id, name, color, created_at) VALUES (:id, :pid, :name, :color, :now)",
          params=[
            ("id", @orm_schema.SqlValue::Text(tg.id)),
            ("pid", @orm_schema.SqlValue::Text(project_id)),
            ("name", @orm_schema.SqlValue::Text(tg.name)),
            ("color", @orm_schema.SqlValue::Text(tg.color)),
            ("now", @orm_schema.SqlValue::Int64(now_ms)),
          ],
        ),
      )
    }
    for t in tasks {
      ignore(
        @orm_query.raw_exec(
          tx,
          "INSERT INTO tasks (id, project_id, column_id, title, description_md, priority, position, creator_id, version, created_at, updated_at) VALUES (:id, :pid, :cid, :title, :desc, :prio, :pos, :uid, 1, :now, :now)",
          params=[
            ("id", @orm_schema.SqlValue::Text(t.id)),
            ("pid", @orm_schema.SqlValue::Text(project_id)),
            ("cid", @orm_schema.SqlValue::Text(t.column_id)),
            ("title", @orm_schema.SqlValue::Text(t.title)),
            ("desc", @orm_schema.SqlValue::Text(t.description_md)),
            ("prio", @orm_schema.SqlValue::Int32(t.priority)),
            ("pos", @orm_schema.SqlValue::Text(t.position)),
            ("uid", @orm_schema.SqlValue::Text(owner_id)),
            ("now", @orm_schema.SqlValue::Int64(now_ms)),
          ],
        ),
      )
      ignore(
        @orm_query.raw_exec(
          tx,
          "INSERT INTO task_search_fts (task_id, project_id, title, description_text, subtasks_text, comments_text) VALUES (:tid, :pid, :title, :desc, '', '')",
          params=[
            ("tid", @orm_schema.SqlValue::Text(t.id)),
            ("pid", @orm_schema.SqlValue::Text(project_id)),
            ("title", @orm_schema.SqlValue::Text(t.title)),
            ("desc", @orm_schema.SqlValue::Text(t.description_md)),
          ],
        ),
      )
    }
  })
}
