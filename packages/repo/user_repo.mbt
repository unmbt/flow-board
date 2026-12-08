///|
pub(all) struct UserRow {
  id : String
  email : String
  password_hash : String
  display_name : String
  avatar_color : String
  timezone : String
  created_at : Int64
  updated_at : Int64
}

///|
pub impl @orm_schema.FromRow for UserRow with fn from_row(row) -> UserRow raise @codec.DataError {
  {
    id: row.decode_by_name("id"),
    email: row.decode_by_name("email"),
    password_hash: row.decode_by_name("password_hash"),
    display_name: row.decode_by_name("display_name"),
    avatar_color: row.decode_by_name("avatar_color"),
    timezone: row.decode_by_name("timezone"),
    created_at: row.decode_by_name("created_at"),
    updated_at: row.decode_by_name("updated_at"),
  }
}

///|
pub fn UserRow::to_profile(self : UserRow) -> @contract.UserProfileDto {
  {
    id: self.id,
    email: self.email,
    display_name: self.display_name,
    avatar_color: self.avatar_color,
    timezone: self.timezone,
  }
}

///|
pub async fn find_user_by_email(
  db : @orm_query.Db,
  email : String,
) -> UserRow? raise @codec.DataError {
  let rows : Array[UserRow] = @orm_query.raw_query(
    db,
    "SELECT id, email, password_hash, display_name, avatar_color, timezone, created_at, updated_at FROM users WHERE email = :email LIMIT 1",
    params=[("email", @orm_schema.SqlValue::Text(email))],
  )
  if rows.is_empty() {
    None
  } else {
    Some(rows[0])
  }
}

///|
pub async fn find_user_by_id(
  db : @orm_query.Db,
  user_id : String,
) -> UserRow? raise @codec.DataError {
  let rows : Array[UserRow] = @orm_query.raw_query(
    db,
    "SELECT id, email, password_hash, display_name, avatar_color, timezone, created_at, updated_at FROM users WHERE id = :id LIMIT 1",
    params=[("id", @orm_schema.SqlValue::Text(user_id))],
  )
  if rows.is_empty() {
    None
  } else {
    Some(rows[0])
  }
}

///|
pub async fn update_user_profile(
  db : @orm_query.Db,
  user_id : String,
  display_name~ : String,
  avatar_color~ : String,
  timezone~ : String,
  now_ms~ : Int64,
) -> Unit raise @codec.DataError {
  ignore(
    @orm_query.raw_exec(
      db,
      "UPDATE users SET display_name = :name, avatar_color = :color, timezone = :tz, updated_at = :now WHERE id = :id",
      params=[
        ("name", @orm_schema.SqlValue::Text(display_name)),
        ("color", @orm_schema.SqlValue::Text(avatar_color)),
        ("tz", @orm_schema.SqlValue::Text(timezone)),
        ("now", @orm_schema.SqlValue::Int64(now_ms)),
        ("id", @orm_schema.SqlValue::Text(user_id)),
      ],
    ),
  )
}

///|
/// Atomically creates a newly registered user, their private Inbox, and a Demo Shared Project
/// with 4 interactive onboarding cards per PRD §5.3 (pure D1-safe writes inside tx).
pub async fn create_onboarding_workspace(
  db : @orm_query.Db,
  user_id~ : String,
  email~ : String,
  password_hash~ : String,
  display_name~ : String,
  avatar_color~ : String,
  timezone~ : String,
  inbox_id~ : String,
  inbox_col_id~ : String,
  demo_proj_id~ : String,
  demo_col_ids~ : Array[String],
  demo_tag_ids~ : Array[String],
  demo_task_ids~ : Array[String],
  demo_subtask_ids~ : Array[String],
  now_ms~ : Int64,
) -> Unit {
  let col_ranks = @domain.rebalance_ranks(4)
  let task_ranks = @domain.rebalance_ranks(4)
  let sub_ranks = @domain.rebalance_ranks(2)
  db.transaction(tx => {
    ignore(
      @orm_query.raw_exec(
        tx,
        "INSERT INTO users (id, email, password_hash, display_name, avatar_color, timezone, created_at, updated_at) VALUES (:id, :email, :hash, :name, :color, :tz, :now, :now)",
        params=[
          ("id", @orm_schema.SqlValue::Text(user_id)),
          ("email", @orm_schema.SqlValue::Text(email)),
          ("hash", @orm_schema.SqlValue::Text(password_hash)),
          ("name", @orm_schema.SqlValue::Text(display_name)),
          ("color", @orm_schema.SqlValue::Text(avatar_color)),
          ("tz", @orm_schema.SqlValue::Text(timezone)),
          ("now", @orm_schema.SqlValue::Int64(now_ms)),
        ],
      ),
    )

    // System Inbox
    ignore(
      @orm_query.raw_exec(
        tx,
        "INSERT INTO projects (id, kind, name, color, announcement, default_view, viewer_can_comment, owner_id, created_at, updated_at) VALUES (:id, 'inbox', '收集箱', '#64748B', '', 'list', 1, :owner, :now, :now)",
        params=[
          ("id", @orm_schema.SqlValue::Text(inbox_id)),
          ("owner", @orm_schema.SqlValue::Text(user_id)),
          ("now", @orm_schema.SqlValue::Int64(now_ms)),
        ],
      ),
    )
    ignore(
      @orm_query.raw_exec(
        tx,
        "INSERT INTO project_members (project_id, user_id, role, is_starred, is_pinned, sidebar_position, joined_at) VALUES (:pid, :uid, 'owner', 0, 0, '000U', :now)",
        params=[
          ("pid", @orm_schema.SqlValue::Text(inbox_id)),
          ("uid", @orm_schema.SqlValue::Text(user_id)),
          ("now", @orm_schema.SqlValue::Int64(now_ms)),
        ],
      ),
    )
    ignore(
      @orm_query.raw_exec(
        tx,
        "INSERT INTO columns (id, project_id, name, color, position, is_done_column, created_at, updated_at) VALUES (:cid, :pid, '待整理', '#94A3B8', 'U', 0, :now, :now)",
        params=[
          ("cid", @orm_schema.SqlValue::Text(inbox_col_id)),
          ("pid", @orm_schema.SqlValue::Text(inbox_id)),
          ("now", @orm_schema.SqlValue::Int64(now_ms)),
        ],
      ),
    )

    // Demo Shared Onboarding Project
    ignore(
      @orm_query.raw_exec(
        tx,
        "INSERT INTO projects (id, kind, name, color, announcement, default_view, viewer_can_comment, owner_id, created_at, updated_at) VALUES (:id, 'shared', '快速上手 · 团队演示看板', '#4F46E5', '欢迎使用 FlowBoard！试试勾选完成、悬停按 D 设日期，或邀请伙伴一起协作。', 'board', 1, :owner, :now, :now)",
        params=[
          ("id", @orm_schema.SqlValue::Text(demo_proj_id)),
          ("owner", @orm_schema.SqlValue::Text(user_id)),
          ("now", @orm_schema.SqlValue::Int64(now_ms)),
        ],
      ),
    )
    ignore(
      @orm_query.raw_exec(
        tx,
        "INSERT INTO project_members (project_id, user_id, role, is_starred, is_pinned, sidebar_position, joined_at) VALUES (:pid, :uid, 'owner', 1, 1, '001U', :now)",
        params=[
          ("pid", @orm_schema.SqlValue::Text(demo_proj_id)),
          ("uid", @orm_schema.SqlValue::Text(user_id)),
          ("now", @orm_schema.SqlValue::Int64(now_ms)),
        ],
      ),
    )

    let col_specs : Array[(String, String, Int32)] = [
      ("待处理", "#94A3B8", 0),
      ("进行中", "#3B82F6", 0),
      ("待验收", "#F59E0B", 0),
      ("已完成", "#10B981", 1),
    ]
    for i in 0..<4 {
      let spec = col_specs[i]
      ignore(
        @orm_query.raw_exec(
          tx,
          "INSERT INTO columns (id, project_id, name, color, position, is_done_column, created_at, updated_at) VALUES (:id, :pid, :name, :color, :pos, :done, :now, :now)",
          params=[
            ("id", @orm_schema.SqlValue::Text(demo_col_ids[i])),
            ("pid", @orm_schema.SqlValue::Text(demo_proj_id)),
            ("name", @orm_schema.SqlValue::Text(spec.0)),
            ("color", @orm_schema.SqlValue::Text(spec.1)),
            ("pos", @orm_schema.SqlValue::Text(col_ranks[i])),
            ("done", @orm_schema.SqlValue::Int32(spec.2)),
            ("now", @orm_schema.SqlValue::Int64(now_ms)),
          ],
        ),
      )
    }

    // Tags
    ignore(
      @orm_query.raw_exec(
        tx,
        "INSERT INTO tags (id, project_id, name, color, created_at) VALUES (:id, :pid, '新手引导', '#4F46E5', :now)",
        params=[
          ("id", @orm_schema.SqlValue::Text(demo_tag_ids[0])),
          ("pid", @orm_schema.SqlValue::Text(demo_proj_id)),
          ("now", @orm_schema.SqlValue::Int64(now_ms)),
        ],
      ),
    )
    ignore(
      @orm_query.raw_exec(
        tx,
        "INSERT INTO tags (id, project_id, name, color, created_at) VALUES (:id, :pid, '团队协作', '#10B981', :now)",
        params=[
          ("id", @orm_schema.SqlValue::Text(demo_tag_ids[1])),
          ("pid", @orm_schema.SqlValue::Text(demo_proj_id)),
          ("now", @orm_schema.SqlValue::Int64(now_ms)),
        ],
      ),
    )

    // 4 interactive onboarding cards per PRD §5.3
    let cards : Array[(Int32, String, String, Int32, Int64?)] = [
      (
        0,
        "试着点击左侧圆圈完成这条待办",
        "勾选完成框后，卡片会停顿展示动效并自动归入「已完成」列；再次取消勾选会退回原列。",
        2,
        Some(now_ms + 3600000L),
      ),
      (
        0,
        "把鼠标停在这张卡片上按一下 D 键设个日期",
        "悬停任意卡片即可使用单键快捷键：Space 详情、M 认领、D 日期、P 优先级、E 重命名。",
        3,
        Some(now_ms + 7200000L),
      ),
      (
        1,
        "点击右上角邀请一位伙伴体验实时共享看板",
        "支持邮箱定向邀请或生成带角色预设与审批开关的邀请链接。",
        2,
        None,
      ),
      (
        2,
        "点开详情拆解子任务，或切换顶部清单/看板视图",
        "同一份项目数据支持纵向清单视图与横向看板视图无损切换。",
        3,
        None,
      ),
    ]
    for i in 0..<4 {
      let c = cards[i]
      let tid = demo_task_ids[i]
      let cid = demo_col_ids[c.0]
      let due_sql = match c.4 {
        Some(ms) => @orm_schema.SqlValue::Int64(ms)
        None => @orm_schema.SqlValue::Null
      }
      ignore(
        @orm_query.raw_exec(
          tx,
          "INSERT INTO tasks (id, project_id, column_id, title, description_md, priority, due_at, position, creator_id, version, created_at, updated_at) VALUES (:id, :pid, :cid, :title, :desc, :prio, :due, :pos, :uid, 1, :now, :now)",
          params=[
            ("id", @orm_schema.SqlValue::Text(tid)),
            ("pid", @orm_schema.SqlValue::Text(demo_proj_id)),
            ("cid", @orm_schema.SqlValue::Text(cid)),
            ("title", @orm_schema.SqlValue::Text(c.1)),
            ("desc", @orm_schema.SqlValue::Text(c.2)),
            ("prio", @orm_schema.SqlValue::Int32(c.3)),
            ("due", due_sql),
            ("pos", @orm_schema.SqlValue::Text(task_ranks[i])),
            ("uid", @orm_schema.SqlValue::Text(user_id)),
            ("now", @orm_schema.SqlValue::Int64(now_ms)),
          ],
        ),
      )
      ignore(
        @orm_query.raw_exec(
          tx,
          "INSERT INTO task_assignees (task_id, user_id, is_primary, assigned_at) VALUES (:tid, :uid, 1, :now)",
          params=[
            ("tid", @orm_schema.SqlValue::Text(tid)),
            ("uid", @orm_schema.SqlValue::Text(user_id)),
            ("now", @orm_schema.SqlValue::Int64(now_ms)),
          ],
        ),
      )
      let tag_id = if i == 2 { demo_tag_ids[1] } else { demo_tag_ids[0] }
      ignore(
        @orm_query.raw_exec(
          tx,
          "INSERT INTO task_tags (task_id, tag_id) VALUES (:tid, :tag_id)",
          params=[
            ("tid", @orm_schema.SqlValue::Text(tid)),
            ("tag_id", @orm_schema.SqlValue::Text(tag_id)),
          ],
        ),
      )
      ignore(
        @orm_query.raw_exec(
          tx,
          "INSERT INTO task_search_fts (task_id, project_id, title, description_text, subtasks_text, comments_text) VALUES (:tid, :pid, :title, :desc, '', '')",
          params=[
            ("tid", @orm_schema.SqlValue::Text(tid)),
            ("pid", @orm_schema.SqlValue::Text(demo_proj_id)),
            ("title", @orm_schema.SqlValue::Text(c.1)),
            ("desc", @orm_schema.SqlValue::Text(c.2)),
          ],
        ),
      )
    }

    // 2 subtasks on card 4 so external card shows 1/2 progress
    ignore(
      @orm_query.raw_exec(
        tx,
        "INSERT INTO subtasks (id, task_id, title, is_done, position, created_at, updated_at) VALUES (:id, :tid, '试试在任务详情里勾选子任务', 1, :pos, :now, :now)",
        params=[
          ("id", @orm_schema.SqlValue::Text(demo_subtask_ids[0])),
          ("tid", @orm_schema.SqlValue::Text(demo_task_ids[3])),
          ("pos", @orm_schema.SqlValue::Text(sub_ranks[0])),
          ("now", @orm_schema.SqlValue::Int64(now_ms)),
        ],
      ),
    )
    ignore(
      @orm_query.raw_exec(
        tx,
        "INSERT INTO subtasks (id, task_id, title, is_done, position, created_at, updated_at) VALUES (:id, :tid, '也可以尝试将卡片拖入其他分栏', 0, :pos, :now, :now)",
        params=[
          ("id", @orm_schema.SqlValue::Text(demo_subtask_ids[1])),
          ("tid", @orm_schema.SqlValue::Text(demo_task_ids[3])),
          ("pos", @orm_schema.SqlValue::Text(sub_ranks[1])),
          ("now", @orm_schema.SqlValue::Int64(now_ms)),
        ],
      ),
    )
  })
}
