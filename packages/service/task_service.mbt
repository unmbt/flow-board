///|
fn pick_insert_position(
  positions : Array[(String, String)],
  insert_at_top : Bool,
) -> String {
  if positions.is_empty() {
    return @domain.rank_initial()
  }
  if insert_at_top {
    @domain.rank_between(None, Some(positions[0].1))
  } else {
    @domain.rank_between(Some(positions[positions.length() - 1].1), None)
  }
}

///|
fn pick_between_position(
  positions : Array[(String, String)],
  before_task_id : String?,
  after_task_id : String?,
  moving_task_id : String,
) -> String {
  let filtered : Array[(String, String)] = []
  for p in positions {
    if p.0 != moving_task_id {
      filtered.push(p)
    }
  }
  if filtered.is_empty() {
    return @domain.rank_initial()
  }
  let mut after_pos : String? = None
  let mut before_pos : String? = None
  match after_task_id {
    Some(aid) =>
      for i in 0..<filtered.length() {
        if filtered[i].0 == aid {
          after_pos = Some(filtered[i].1)
          if before_task_id is None && i + 1 < filtered.length() {
            before_pos = Some(filtered[i + 1].1)
          }
          break
        }
      }
    None => ()
  }
  match before_task_id {
    Some(bid) =>
      for i in 0..<filtered.length() {
        if filtered[i].0 == bid {
          before_pos = Some(filtered[i].1)
          if after_pos is None && i > 0 {
            after_pos = Some(filtered[i - 1].1)
          }
          break
        }
      }
    None => ()
  }
  if after_pos is None && before_pos is None {
    @domain.rank_between(Some(filtered[filtered.length() - 1].1), None)
  } else {
    @domain.rank_between(after_pos, before_pos)
  }
}

///|
fn raise_optimistic_lock_conflict(
  current_card : @contract.TaskCardDto?,
) -> Unit raise @ciallo.HttpError {
  let ext : Map[String, Json] = Map([])
  match current_card {
    Some(c) => {
      ext["current_version"] = Json::number(c.version.to_double())
      ext["server_task"] = ToJson::to_json(c)
    }
    None => ()
  }
  raise @ciallo.HttpError::custom(
    status=409,
    code="OPTIMISTIC_LOCK_CONFLICT",
    message="任务已被其他人更新，请刷新后重试",
    extensions=ext,
  )
}

///|
pub async fn check_active_edit_lock(
  db : @orm_query.Db,
  task_id : String,
  now_ms : Int64,
) -> @contract.EditLockDto? {
  @repo.find_active_edit_lock(db, task_id, now_ms)
}

///|
pub async fn create_task(
  db : @orm_query.Db,
  clock : &@ciallo.Clock,
  user_id : String,
  project_id : String,
  req : @contract.CreateTaskReq,
) -> @contract.TaskCardDto {
  ignore(
    require_project_access(
      db,
      project_id,
      user_id,
      @domain.ProjectAction::EditTasks,
    ),
  )
  let title = req.title.trim().to_owned()
  if title.is_empty() {
    raise @ciallo.HttpError::unprocessable([
      {
        path: "/title",
        message: "任务标题不能为空",
        expected: "non-empty string",
      },
    ])
  }
  let cols = @repo.list_project_columns(db, project_id)
  if cols.is_empty() {
    raise @ciallo.HttpError::bad_request("项目暂无可用分栏")
  }
  let target_col = match req.column_id {
    Some(cid) => {
      let mut found : @contract.ColumnDto? = None
      for c in cols {
        if c.id == cid {
          found = Some(c)
          break
        }
      }
      match found {
        Some(c) => c
        None =>
          raise @ciallo.HttpError::bad_request("目标分栏不属于该项目")
      }
    }
    None => {
      let mut chosen = cols[0]
      for c in cols {
        if !c.is_done_column {
          chosen = c
          break
        }
      }
      chosen
    }
  }
  let positions = @repo.list_column_task_positions(db, target_col.id)
  let insert_top = req.insert_at.unwrap_or("bottom") == "top"
  let pos = pick_insert_position(positions, insert_top)
  let now = @repo.now_ms(clock)
  let completed_at : Int64? = if target_col.is_done_column {
    Some(now)
  } else {
    None
  }
  let priority = match req.priority {
    Some(p) if p >= 1 && p <= 4 => p
    _ => 3
  }
  let assignees = req.assignee_ids.unwrap_or([])
  let tags = req.tag_ids.unwrap_or([])
  let task_id = @repo.next_ulid(clock)
  let activity_id = @repo.next_ulid(clock)
  let notif_ids : Array[(String, String)] = []
  for aid in assignees {
    if aid != user_id {
      notif_ids.push((@repo.next_ulid(clock), aid))
    }
  }

  @repo.create_task_tx(
    db,
    task_id~,
    project_id~,
    column_id=target_col.id,
    title~,
    description_md=req.description_md.unwrap_or(""),
    priority~,
    due_at=req.due_at_ms,
    remind_at=req.remind_at_ms,
    planned_today_date=req.planned_today_date,
    completed_at~,
    position=pos,
    creator_id=user_id,
    assignee_ids=assignees,
    tag_ids=tags,
    activity_id~,
    notif_ids~,
    now_ms=now,
  )

  match @repo.get_task_card_by_id(db, task_id) {
    Some(card) => card
    None => raise @ciallo.HttpError::internal("创建任务后读取失败")
  }
}

///|
pub async fn get_task_detail(
  db : @orm_query.Db,
  clock : &@ciallo.Clock,
  user_id : String,
  task_id : String,
) -> @contract.TaskDetailResp {
  let raw = match @repo.find_task_raw(db, task_id) {
    Some(t) => t
    None => raise @ciallo.HttpError::not_found("任务不存在")
  }
  ignore(
    require_project_access(
      db,
      raw.project_id,
      user_id,
      @domain.ProjectAction::ViewBoard,
    ),
  )
  let card = match @repo.get_task_card_by_id(db, task_id) {
    Some(c) => c
    None => raise @ciallo.HttpError::not_found("任务不存在")
  }
  let subtasks = @repo.list_task_subtasks(db, task_id)
  let attachments = @repo.list_task_attachments(db, task_id)
  let comments = @repo.list_task_comments(db, task_id)
  let activities = @repo.list_task_activities(db, task_id)
  let edit_lock = match
    check_active_edit_lock(db, task_id, @repo.now_ms(clock)) {
    Some(l) => @schema.Nullable::Value(l)
    None => @schema.Nullable::Null
  }
  {
    task: card,
    description_md: raw.description_md,
    subtasks,
    attachments,
    comments,
    activities,
    edit_lock,
  }
}

///|
pub async fn update_task(
  db : @orm_query.Db,
  clock : &@ciallo.Clock,
  user_id : String,
  task_id : String,
  req : @contract.UpdateTaskReq,
) -> @contract.TaskDetailResp {
  let raw = match @repo.find_task_raw(db, task_id) {
    Some(t) => t
    None => raise @ciallo.HttpError::not_found("任务不存在")
  }
  ignore(
    require_project_access(
      db,
      raw.project_id,
      user_id,
      @domain.ProjectAction::EditTasks,
    ),
  )
  let now = @repo.now_ms(clock)

  // Enforce description edit lock if description_md is being changed
  let next_desc = match req.description_md {
    Some(d) => {
      if d != raw.description_md {
        match check_active_edit_lock(db, task_id, now) {
          Some(lock) =>
            if lock.holder_user_id != user_id ||
              req.lease_token.unwrap_or("") != lock.lease_token {
              let ext : Map[String, Json] = Map([])
              ext["holder_user_id"] = Json::string(lock.holder_user_id)
              ext["holder_name"] = Json::string(lock.holder_name)
              ext["expires_at_ms"] = Json::string(
                lock.expires_at_ms.to_string(),
              )
              raise @ciallo.HttpError::custom(
                status=423,
                code="EDIT_LOCK_HELD",
                message="\{lock.holder_name} 正在编辑此描述，请稍后再试",
                extensions=ext,
              )
            }
          None => ()
        }
      }
      d
    }
    None => raw.description_md
  }

  let next_title = match req.title {
    Some(t) => {
      let trimmed = t.trim().to_owned()
      if trimmed.is_empty() {
        raise @ciallo.HttpError::unprocessable([
          {
            path: "/title",
            message: "任务标题不能为空",
            expected: "non-empty string",
          },
        ])
      }
      trimmed
    }
    None => raw.title
  }
  let next_prio = match req.priority {
    Some(p) if p >= 1 && p <= 4 => p
    Some(_) =>
      raise @ciallo.HttpError::unprocessable([
        {
          path: "/priority",
          message: "优先级范围需为 1..4",
          expected: "1..4",
        },
      ])
    None => raw.priority
  }
  let next_due : Int64? = match req.due_at_ms {
    None => raw.due_at
    Some(@schema.Nullable::Null) => None
    Some(@schema.Nullable::Value(v)) => Some(v)
  }
  let next_rem : Int64? = match req.remind_at_ms {
    None => raw.remind_at
    Some(@schema.Nullable::Null) => None
    Some(@schema.Nullable::Value(v)) => Some(v)
  }
  let next_ptd : String? = match req.planned_today_date {
    None => raw.planned_today_date
    Some(@schema.Nullable::Null) => None
    Some(@schema.Nullable::Value(v)) => Some(v)
  }

  let old_assignees = if req.assignee_ids is Some(_) {
    @repo.list_task_assignee_ids(db, task_id)
  } else {
    []
  }

  let ok = @repo.update_task_cas(
    db,
    task_id~,
    expected_version=req.version,
    title=next_title,
    description_md=next_desc,
    priority=next_prio,
    due_at=next_due,
    remind_at=next_rem,
    planned_today_date=next_ptd,
    now_ms=now,
  )
  if !ok {
    raise_optimistic_lock_conflict(@repo.get_task_card_by_id(db, task_id))
  }

  let prim_opt : String? = match req.primary_assignee_id {
    Some(@schema.Nullable::Value(p)) => Some(p)
    _ => None
  }
  let notif_ids : Array[(String, String)] = []
  match req.assignee_ids {
    Some(new_ids) =>
      for aid in new_ids {
        if aid != user_id && !old_assignees.contains(aid) {
          notif_ids.push((@repo.next_ulid(clock), aid))
        }
      }
    None => ()
  }
  @repo.replace_task_assignees_and_tags_tx(
    db,
    task_id~,
    project_id=raw.project_id,
    actor_id=user_id,
    replace_assignees=req.assignee_ids,
    primary_assignee_id=prim_opt,
    replace_tags=req.tag_ids,
    activity_id=@repo.next_ulid(clock),
    notif_ids~,
    task_title=next_title,
    now_ms=now,
  )
  if next_title != raw.title || next_desc != raw.description_md {
    @repo.refresh_task_fts(db, task_id)
  }
  get_task_detail(db, clock, user_id, task_id)
}

///|
pub async fn toggle_complete_task(
  db : @orm_query.Db,
  clock : &@ciallo.Clock,
  user_id : String,
  task_id : String,
  req : @contract.ToggleCompleteReq,
) -> @contract.TaskCardDto {
  let raw = match @repo.find_task_raw(db, task_id) {
    Some(t) => t
    None => raise @ciallo.HttpError::not_found("任务不存在")
  }
  ignore(
    require_project_access(
      db,
      raw.project_id,
      user_id,
      @domain.ProjectAction::EditTasks,
    ),
  )
  let cols = @repo.list_project_columns(db, raw.project_id)
  let mut done_col : @contract.ColumnDto? = None
  let mut first_non_done : @contract.ColumnDto? = None
  for c in cols {
    if c.is_done_column && done_col is None {
      done_col = Some(c)
    } else if !c.is_done_column && first_non_done is None {
      first_non_done = Some(c)
    }
  }
  let now = @repo.now_ms(clock)

  if req.completed {
    let target_col_id = match done_col {
      Some(dc) => dc.id
      None => raw.column_id
    }
    let prev_col : String? = if target_col_id != raw.column_id {
      Some(raw.column_id)
    } else {
      raw.prev_column_id
    }
    let positions = @repo.list_column_task_positions(db, target_col_id)
    let pos = if target_col_id != raw.column_id {
      pick_insert_position(positions, true)
    } else {
      raw.position
    }
    let ok = @repo.move_task_cas(
      db,
      task_id~,
      expected_version=req.version,
      project_id=raw.project_id,
      column_id=target_col_id,
      prev_column_id=prev_col,
      completed_at=Some(now),
      position=pos,
      now_ms=now,
    )
    if !ok {
      raise_optimistic_lock_conflict(@repo.get_task_card_by_id(db, task_id))
    }
    let act_id = @repo.next_ulid(clock)
    db.transaction(tx => {
      @repo.insert_activity_log_stmt(
        tx,
        id=act_id,
        project_id=raw.project_id,
        task_id=Some(task_id),
        actor_id=user_id,
        action="task.completed",
        payload_json="{}",
        created_at=now,
      )
    })
  } else {
    let mut target_col_id = match first_non_done {
      Some(c) => c.id
      None => raw.column_id
    }
    match raw.prev_column_id {
      Some(prev_id) =>
        for c in cols {
          if c.id == prev_id && !c.is_done_column {
            target_col_id = prev_id
            break
          }
        }
      None => ()
    }
    let positions = @repo.list_column_task_positions(db, target_col_id)
    let pos = if target_col_id != raw.column_id {
      pick_insert_position(positions, false)
    } else {
      raw.position
    }
    let assignees = @repo.list_task_assignee_ids(db, task_id)
    let ok = @repo.move_task_cas(
      db,
      task_id~,
      expected_version=req.version,
      project_id=raw.project_id,
      column_id=target_col_id,
      prev_column_id=None,
      completed_at=None,
      position=pos,
      now_ms=now,
    )
    if !ok {
      raise_optimistic_lock_conflict(@repo.get_task_card_by_id(db, task_id))
    }
    let act_id = @repo.next_ulid(clock)
    let notifs : Array[(String, String)] = []
    for aid in assignees {
      if aid != user_id {
        notifs.push((@repo.next_ulid(clock), aid))
      }
    }
    db.transaction(tx => {
      @repo.insert_activity_log_stmt(
        tx,
        id=act_id,
        project_id=raw.project_id,
        task_id=Some(task_id),
        actor_id=user_id,
        action="task.reopened",
        payload_json="{}",
        created_at=now,
      )
      for n in notifs {
        @repo.insert_notification_stmt(
          tx,
          id=n.0,
          user_id=n.1,
          project_id=Some(raw.project_id),
          task_id=Some(task_id),
          actor_id=Some(user_id),
          kind="reopened",
          title="任务被退回待处理：\{raw.title}",
          body="",
          created_at=now,
        )
      }
    })
  }

  match @repo.get_task_card_by_id(db, task_id) {
    Some(card) => card
    None => raise @ciallo.HttpError::not_found("任务不存在")
  }
}

///|
pub async fn move_task(
  db : @orm_query.Db,
  clock : &@ciallo.Clock,
  user_id : String,
  task_id : String,
  req : @contract.MoveTaskReq,
) -> @contract.TaskCardDto {
  let raw = match @repo.find_task_raw(db, task_id) {
    Some(t) => t
    None => raise @ciallo.HttpError::not_found("任务不存在")
  }
  ignore(
    require_project_access(
      db,
      raw.project_id,
      user_id,
      @domain.ProjectAction::EditTasks,
    ),
  )
  let target_project_id = match req.target_project_id {
    Some(pid) if !pid.is_empty() => pid
    _ => raw.project_id
  }
  if target_project_id != raw.project_id {
    ignore(
      require_project_access(
        db,
        target_project_id,
        user_id,
        @domain.ProjectAction::EditTasks,
      ),
    )
  }
  let target_col = match @repo.find_column_by_id(db, req.target_column_id) {
    Some(c) if c.project_id == target_project_id => c
    _ =>
      raise @ciallo.HttpError::bad_request("目标分栏不属于目标项目")
  }
  let now = @repo.now_ms(clock)
  let positions = @repo.list_column_task_positions(db, target_col.id)
  let new_pos = pick_between_position(
    positions,
    req.before_task_id,
    req.after_task_id,
    task_id,
  )

  let cross_project = target_project_id != raw.project_id
  let (next_completed, next_prev) : (Int64?, String?) = if target_col.is_done_column {
    let comp = match raw.completed_at {
      Some(c) => Some(c)
      None => Some(now)
    }
    let prev = if raw.column_id != target_col.id && !cross_project {
      Some(raw.column_id)
    } else {
      None
    }
    (comp, prev)
  } else {
    (None, None)
  }
  let was_completed = raw.completed_at is Some(_)
  let reopened_by_move = was_completed && !target_col.is_done_column
  let assignees = if reopened_by_move {
    @repo.list_task_assignee_ids(db, task_id)
  } else {
    []
  }

  let ok = @repo.move_task_cas(
    db,
    task_id~,
    expected_version=req.version,
    project_id=target_project_id,
    column_id=target_col.id,
    prev_column_id=next_prev,
    completed_at=next_completed,
    position=new_pos,
    now_ms=now,
  )
  if !ok {
    raise_optimistic_lock_conflict(@repo.get_task_card_by_id(db, task_id))
  }

  let act_id = @repo.next_ulid(clock)
  let notifs : Array[(String, String)] = []
  if reopened_by_move {
    for aid in assignees {
      if aid != user_id {
        notifs.push((@repo.next_ulid(clock), aid))
      }
    }
  }
  let action_name = if cross_project {
    "task.transferred"
  } else if reopened_by_move {
    "task.reopened"
  } else {
    "task.moved"
  }

  db.transaction(tx => {
    if cross_project {
      @repo.clear_task_tags_stmt(tx, task_id)
    }
    @repo.insert_activity_log_stmt(
      tx,
      id=act_id,
      project_id=target_project_id,
      task_id=Some(task_id),
      actor_id=user_id,
      action=action_name,
      payload_json="{\"column_id\":\{Json::string(target_col.id).stringify()}}",
      created_at=now,
    )
    for n in notifs {
      @repo.insert_notification_stmt(
        tx,
        id=n.0,
        user_id=n.1,
        project_id=Some(target_project_id),
        task_id=Some(task_id),
        actor_id=Some(user_id),
        kind="reopened",
        title="任务被退回「\{target_col.name}」：\{raw.title}",
        body="",
        created_at=now,
      )
    }
  })
  if cross_project {
    @repo.refresh_task_fts(db, task_id)
  }

  match @repo.get_task_card_by_id(db, task_id) {
    Some(card) => card
    None => raise @ciallo.HttpError::not_found("任务不存在")
  }
}

///|
pub async fn archive_task(
  db : @orm_query.Db,
  clock : &@ciallo.Clock,
  user_id : String,
  task_id : String,
  archived : Bool,
) -> Unit {
  let raw = match @repo.find_task_raw(db, task_id) {
    Some(t) => t
    None => raise @ciallo.HttpError::not_found("任务不存在")
  }
  ignore(
    require_project_access(
      db,
      raw.project_id,
      user_id,
      @domain.ProjectAction::EditTasks,
    ),
  )
  @repo.set_task_archived(
    db,
    task_id~,
    project_id=raw.project_id,
    actor_id=user_id,
    archived~,
    activity_id=@repo.next_ulid(clock),
    now_ms=@repo.now_ms(clock),
  )
}

///|
pub async fn soft_delete_task(
  db : @orm_query.Db,
  clock : &@ciallo.Clock,
  user_id : String,
  task_id : String,
) -> @contract.DeletedTaskResp {
  let raw = match @repo.find_task_raw(db, task_id) {
    Some(t) => t
    None => raise @ciallo.HttpError::not_found("任务不存在")
  }
  ignore(
    require_project_access(
      db,
      raw.project_id,
      user_id,
      @domain.ProjectAction::DeleteTask(is_creator=raw.creator_id == user_id),
    ),
  )
  let now = @repo.now_ms(clock)
  @repo.soft_delete_task_tx(
    db,
    task_id~,
    project_id=raw.project_id,
    actor_id=user_id,
    activity_id=@repo.next_ulid(clock),
    now_ms=now,
  )
  { task_id, deleted_at_ms: now, }
}

///|
pub async fn restore_task(
  db : @orm_query.Db,
  clock : &@ciallo.Clock,
  user_id : String,
  task_id : String,
) -> @contract.TaskCardDto {
  let raw = match @repo.find_task_raw(db, task_id, include_deleted=true) {
    Some(t) => t
    None => raise @ciallo.HttpError::not_found("任务不存在")
  }
  ignore(
    require_project_access(
      db,
      raw.project_id,
      user_id,
      @domain.ProjectAction::DeleteTask(is_creator=raw.creator_id == user_id),
    ),
  )
  let cols = @repo.list_project_columns(db, raw.project_id)
  if cols.is_empty() {
    raise @ciallo.HttpError::bad_request("项目已无可用分栏")
  }
  let mut target_col_id = cols[0].id
  let mut found_orig = false
  for c in cols {
    if c.id == raw.column_id {
      target_col_id = c.id
      found_orig = true
      break
    }
  }
  if !found_orig {
    for c in cols {
      if !c.is_done_column {
        target_col_id = c.id
        break
      }
    }
  }
  @repo.restore_task_tx(
    db,
    task_id~,
    project_id=raw.project_id,
    column_id=target_col_id,
    actor_id=user_id,
    activity_id=@repo.next_ulid(clock),
    now_ms=@repo.now_ms(clock),
  )
  match @repo.get_task_card_by_id(db, task_id) {
    Some(card) => card
    None => raise @ciallo.HttpError::not_found("任务恢复后读取失败")
  }
}

///|
pub async fn list_archived_done_tasks(
  db : @orm_query.Db,
  clock : &@ciallo.Clock,
  user_id : String,
  project_id : String,
  cursor_opt : String?,
  limit_opt : Int32?,
) -> @schema.CursorPage[@contract.TaskCardDto] {
  ignore(
    require_project_access(
      db,
      project_id,
      user_id,
      @domain.ProjectAction::ViewBoard,
    ),
  )
  let cutoff = @repo.now_ms(clock) - 7L * 86400000L
  @repo.list_archived_done_tasks_page(
    db,
    project_id,
    cutoff,
    cursor_opt,
    limit_opt.unwrap_or(30),
  )
}

///|
pub async fn create_subtask(
  db : @orm_query.Db,
  clock : &@ciallo.Clock,
  user_id : String,
  task_id : String,
  req : @contract.CreateSubtaskReq,
) -> @contract.SubtaskDto {
  let raw = match @repo.find_task_raw(db, task_id) {
    Some(t) => t
    None => raise @ciallo.HttpError::not_found("任务不存在")
  }
  ignore(
    require_project_access(
      db,
      raw.project_id,
      user_id,
      @domain.ProjectAction::EditTasks,
    ),
  )
  let title = req.title.trim().to_owned()
  if title.is_empty() {
    raise @ciallo.HttpError::unprocessable([
      {
        path: "/title",
        message: "子任务标题不能为空",
        expected: "non-empty string",
      },
    ])
  }
  let existing = @repo.list_task_subtasks(db, task_id)
  let last_pos : String? = if existing.is_empty() {
    None
  } else {
    Some(existing[existing.length() - 1].position)
  }
  let pos = @domain.rank_between(last_pos, None)
  let id = @repo.next_ulid(clock)
  @repo.insert_subtask(
    db,
    id~,
    task_id~,
    title~,
    position=pos,
    now_ms=@repo.now_ms(clock),
  )
  { id, task_id, title, is_done: false, position: pos, }
}

///|
pub async fn update_subtask(
  db : @orm_query.Db,
  clock : &@ciallo.Clock,
  user_id : String,
  subtask_id : String,
  req : @contract.UpdateSubtaskReq,
) -> @contract.SubtaskDto {
  let sub = match @repo.find_subtask_by_id(db, subtask_id) {
    Some(s) => s
    None => raise @ciallo.HttpError::not_found("子任务不存在")
  }
  let raw = match @repo.find_task_raw(db, sub.task_id) {
    Some(t) => t
    None => raise @ciallo.HttpError::not_found("任务不存在")
  }
  ignore(
    require_project_access(
      db,
      raw.project_id,
      user_id,
      @domain.ProjectAction::EditTasks,
    ),
  )
  let next_title = match req.title {
    Some(t) => {
      let trimmed = t.trim().to_owned()
      if trimmed.is_empty() {
        raise @ciallo.HttpError::unprocessable([
          {
            path: "/title",
            message: "子任务标题不能为空",
            expected: "non-empty string",
          },
        ])
      }
      trimmed
    }
    None => sub.title
  }
  let next_done = req.is_done.unwrap_or(sub.is_done)
  let next_pos = req.position.unwrap_or(sub.position)
  @repo.update_subtask(
    db,
    subtask_id~,
    task_id=sub.task_id,
    title=next_title,
    is_done=next_done,
    position=next_pos,
    now_ms=@repo.now_ms(clock),
  )
  {
    id: sub.id,
    task_id: sub.task_id,
    title: next_title,
    is_done: next_done,
    position: next_pos,
  }
}

///|
pub async fn delete_subtask(
  db : @orm_query.Db,
  user_id : String,
  subtask_id : String,
) -> Unit {
  let sub = match @repo.find_subtask_by_id(db, subtask_id) {
    Some(s) => s
    None => raise @ciallo.HttpError::not_found("子任务不存在")
  }
  let raw = match @repo.find_task_raw(db, sub.task_id) {
    Some(t) => t
    None => raise @ciallo.HttpError::not_found("任务不存在")
  }
  ignore(
    require_project_access(
      db,
      raw.project_id,
      user_id,
      @domain.ProjectAction::EditTasks,
    ),
  )
  @repo.delete_subtask(db, subtask_id~, task_id=sub.task_id)
}

///|
pub async fn create_comment(
  db : @orm_query.Db,
  clock : &@ciallo.Clock,
  user_id : String,
  task_id : String,
  req : @contract.CreateCommentReq,
) -> @contract.CommentDto {
  let raw = match @repo.find_task_raw(db, task_id) {
    Some(t) => t
    None => raise @ciallo.HttpError::not_found("任务不存在")
  }
  ignore(
    require_project_access(
      db,
      raw.project_id,
      user_id,
      @domain.ProjectAction::Comment,
    ),
  )
  let body_md = req.body_md.trim().to_owned()
  if body_md.is_empty() {
    raise @ciallo.HttpError::unprocessable([
      {
        path: "/body_md",
        message: "评论内容不能为空",
        expected: "non-empty string",
      },
    ])
  }
  let user = match @repo.find_user_by_id(db, user_id) {
    Some(u) => u
    None => raise @ciallo.HttpError::unauthorized("用户不存在")
  }
  let mentioned = req.mentioned_user_ids.unwrap_or([])
  let atts = req.attachment_ids.unwrap_or([])
  let comment_id = @repo.next_ulid(clock)
  let now = @repo.now_ms(clock)
  let notif_ids : Array[(String, String)] = []
  for mid in mentioned {
    if mid != user_id {
      notif_ids.push((@repo.next_ulid(clock), mid))
    }
  }
  @repo.create_comment_tx(
    db,
    comment_id~,
    project_id=raw.project_id,
    task_id~,
    task_title=raw.title,
    author_id=user_id,
    body_md~,
    mentioned_user_ids=mentioned,
    attachment_ids=atts,
    activity_id=@repo.next_ulid(clock),
    notif_ids~,
    now_ms=now,
  )
  {
    id: comment_id,
    task_id,
    author_id: user_id,
    author_name: user.display_name,
    author_avatar_color: user.avatar_color,
    body_md,
    mentioned_user_ids: mentioned,
    created_at_ms: now,
  }
}

///|
pub async fn batch_update_tasks(
  db : @orm_query.Db,
  clock : &@ciallo.Clock,
  user_id : String,
  req : @contract.BatchTasksReq,
) -> @contract.BatchTasksResp {
  let seen : Map[String, Bool] = Map([])
  let unique_ids : Array[String] = []
  for raw_id in req.task_ids {
    let tid = raw_id.trim().to_owned()
    if !tid.is_empty() && !seen.contains(tid) {
      seen[tid] = true
      unique_ids.push(tid)
    }
  }
  if unique_ids.is_empty() {
    return { updated_count: 0, }
  }
  let pairs = @repo.find_tasks_project_map(db, unique_ids)
  if pairs.length() != unique_ids.length() {
    raise @ciallo.HttpError::not_found(
      "部分选中的任务已不存在或已被删除",
    )
  }
  let distinct_projects : Array[String] = []
  let proj_seen : Map[String, Bool] = Map([])
  for pair in pairs {
    let pid = pair.1
    if !proj_seen.contains(pid) {
      proj_seen[pid] = true
      distinct_projects.push(pid)
    }
  }
  for pid in distinct_projects {
    ignore(
      require_project_access(db, pid, user_id, @domain.ProjectAction::EditTasks),
    )
  }

  let now = @repo.now_ms(clock)
  match req.op.trim() {
    "assign" => {
      let aid = req.assignee_id.unwrap_or("").trim().to_owned()
      if aid.is_empty() {
        raise @ciallo.HttpError::unprocessable([
          {
            path: "/assignee_id",
            message: "批量指派需要指定成员 ID",
            expected: "non-empty user_id",
          },
        ])
      }
      for pid in distinct_projects {
        if @repo.find_member_role(db, pid, aid) is None {
          raise @ciallo.HttpError::forbidden(
            "指派目标成员未加入所选任务所属的所有项目",
          )
        }
      }
      @repo.batch_assign_tasks_tx(
        db,
        task_ids=unique_ids,
        assignee_id=aid,
        now_ms=now,
      )
    }
    "shift_due_days" => {
      let days = match req.shift_days {
        Some(d) => d
        None =>
          raise @ciallo.HttpError::unprocessable([
            {
              path: "/shift_days",
              message: "顺延天数 shift_days 不能为空",
              expected: "Int32",
            },
          ])
      }
      let delta_ms = days.to_int64() * 86400_000L
      @repo.batch_shift_due_days_tx(
        db,
        task_ids=unique_ids,
        delta_ms~,
        now_ms=now,
      )
    }
    "move_column" => {
      let target_cid = req.target_column_id.unwrap_or("").trim().to_owned()
      let target_col = match @repo.find_column_by_id(db, target_cid) {
        Some(c) => c
        None => raise @ciallo.HttpError::not_found("目标分栏不存在")
      }
      for pid in distinct_projects {
        if pid != target_col.project_id {
          raise @ciallo.HttpError::bad_request(
            "批量移动分栏仅支持同一项目下的任务",
          )
        }
      }
      @repo.batch_move_column_tx(
        db,
        task_ids=unique_ids,
        target_column_id=target_col.id,
        target_is_done=target_col.is_done_column,
        now_ms=now,
      )
    }
    "add_tags" => {
      let tags = req.tag_ids.unwrap_or([])
      if tags.is_empty() {
        raise @ciallo.HttpError::unprocessable([
          {
            path: "/tag_ids",
            message: "批量打标签需要至少选择一个标签",
            expected: "non-empty tag_ids",
          },
        ])
      }
      @repo.batch_add_tags_tx(db, task_ids=unique_ids, tag_ids=tags, now_ms=now)
    }
    "archive" => {
      let archived = req.archived.unwrap_or(true)
      @repo.batch_archive_tasks_tx(
        db,
        task_ids=unique_ids,
        archived~,
        now_ms=now,
      )
      for tid in unique_ids {
        if archived {
          @repo.write_fts_delete(db, tid)
        } else {
          @repo.refresh_task_fts(db, tid)
        }
      }
    }
    _ =>
      raise @ciallo.HttpError::unprocessable([
        {
          path: "/op",
          message: "不支持的批量操作类型",
          expected: "assign | shift_due_days | move_column | add_tags | archive",
        },
      ])
  }
  { updated_count: unique_ids.length(), }
}
