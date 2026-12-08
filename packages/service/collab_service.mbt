///|
pub async fn list_project_members_and_invites(
  db : @orm_query.Db,
  clock : &@ciallo.Clock,
  user_id : String,
  project_id : String,
) -> @contract.ProjectMembersResp {
  let (proj, role) = require_project_access(
    db,
    project_id,
    user_id,
    @domain.ProjectAction::ViewBoard,
  )
  let members = @repo.list_project_members(db, project_id)
  let can_manage = proj.kind == "shared" &&
    @domain.can_perform(
      role,
      @domain.ProjectAction::InviteAndManageMembers(target_role=None),
    )
  let invites = if can_manage {
    @repo.list_project_invites(db, project_id, @repo.now_ms(clock))
  } else {
    []
  }
  let join_requests = if can_manage {
    @repo.list_project_join_requests(db, project_id)
  } else {
    []
  }
  { members, invites, join_requests, }
}

///|
pub async fn create_invite(
  db : @orm_query.Db,
  clock : &@ciallo.Clock,
  user_id : String,
  project_id : String,
  req : @contract.CreateInviteReq,
) -> @contract.InviteDto {
  let (proj, _role) = require_project_access(
    db,
    project_id,
    user_id,
    @domain.ProjectAction::InviteAndManageMembers(target_role=None),
  )
  if proj.kind != "shared" {
    raise @ciallo.HttpError::bad_request(
      "仅团队协作项目支持邀请成员",
    )
  }
  let kind = req.kind.trim().to_owned()
  if kind != "email" && kind != "link" {
    raise @ciallo.HttpError::unprocessable([
      {
        path: "/kind",
        message: "邀请类型仅支持 email 或 link",
        expected: "email | link",
      },
    ])
  }
  let target_email : String? = if kind == "email" {
    let e = req.target_email.unwrap_or("").trim().to_lower().to_owned()
    if e.is_empty() || !e.contains("@") {
      raise @ciallo.HttpError::unprocessable([
        {
          path: "/target_email",
          message: "邮箱定向邀请必须提供有效邮箱",
          expected: "valid email",
        },
      ])
    }
    Some(e)
  } else {
    None
  }
  let preset_role = match @domain.MemberRole::parse(req.preset_role) {
    Some(r) =>
      if r == @domain.MemberRole::Owner {
        raise @ciallo.HttpError::unprocessable([
          {
            path: "/preset_role",
            message: "邀请预设角色不能为 owner",
            expected: "admin | member | viewer",
          },
        ])
      } else {
        r.as_str()
      }
    None =>
      raise @ciallo.HttpError::unprocessable([
        {
          path: "/preset_role",
          message: "无效的角色值",
          expected: "admin | member | viewer",
        },
      ])
  }
  let now = @repo.now_ms(clock)
  let hours = req.expires_in_hours.unwrap_or(168)
  let clamped_hours = if hours < 1 {
    1
  } else if hours > 720 {
    720
  } else {
    hours
  }
  let expires_at_ms = now + clamped_hours.to_int64() * 3600_000L
  let id = @repo.next_ulid(clock)
  let token = "inv_" + @repo.next_ulid(clock) + "_" + @repo.next_ulid(clock)
  @repo.insert_invite(
    db,
    id~,
    project_id~,
    inviter_id=user_id,
    kind~,
    target_email~,
    token~,
    preset_role~,
    requires_approval=req.requires_approval,
    expires_at_ms~,
    now_ms=now,
  )
  {
    id,
    project_id,
    kind,
    target_email: match target_email {
      Some(e) => @schema.Nullable::Value(e)
      None => @schema.Nullable::Null
    },
    token,
    preset_role,
    requires_approval: req.requires_approval,
    expires_at_ms,
    created_at_ms: now,
  }
}

///|
pub async fn revoke_invite(
  db : @orm_query.Db,
  clock : &@ciallo.Clock,
  user_id : String,
  project_id : String,
  invite_id : String,
) -> Unit {
  ignore(
    require_project_access(
      db,
      project_id,
      user_id,
      @domain.ProjectAction::InviteAndManageMembers(target_role=None),
    ),
  )
  let inv = match @repo.find_invite_by_id(db, invite_id) {
    Some(i) if i.dto.project_id == project_id => i
    _ => raise @ciallo.HttpError::not_found("邀请记录不存在")
  }
  ignore(inv)
  @repo.revoke_invite(db, invite_id, @repo.now_ms(clock))
}

///|
pub async fn preview_invite(
  db : @orm_query.Db,
  clock : &@ciallo.Clock,
  token : String,
) -> @contract.InvitePreviewResp {
  let inv = match @repo.find_invite_by_token(db, token) {
    Some(i) => i
    None => raise @ciallo.HttpError::not_found("邀请链接无效或不存在")
  }
  let proj = match @repo.find_project_summary_by_id(db, inv.dto.project_id) {
    Some(p) => p
    None =>
      raise @ciallo.HttpError::not_found("关联项目已不存在或已删除")
  }
  let now = @repo.now_ms(clock)
  let expired = inv.revoked_at_ms is Some(_) || inv.dto.expires_at_ms < now
  {
    project_id: proj.id,
    project_name: proj.name,
    project_color: proj.color,
    preset_role: inv.dto.preset_role,
    requires_approval: inv.dto.requires_approval,
    expired,
  }
}

///|
pub async fn accept_invite(
  db : @orm_query.Db,
  clock : &@ciallo.Clock,
  user_id : String,
  user_email : String,
  token : String,
) -> @contract.AcceptInviteResp {
  let inv = match @repo.find_invite_by_token(db, token) {
    Some(i) => i
    None => raise @ciallo.HttpError::not_found("邀请链接无效或不存在")
  }
  let now = @repo.now_ms(clock)
  if inv.revoked_at_ms is Some(_) || inv.dto.expires_at_ms < now {
    raise @ciallo.HttpError::custom(
      status=410,
      code="INVITE_EXPIRED",
      message="邀请链接已过期或已被撤销",
    )
  }
  let proj = match @repo.find_project_summary_by_id(db, inv.dto.project_id) {
    Some(p) => p
    None => raise @ciallo.HttpError::not_found("关联项目已不存在")
  }
  match inv.dto.target_email {
    @schema.Nullable::Value(expected_email) =>
      if user_email.to_lower() != expected_email.to_lower() {
        raise @ciallo.HttpError::forbidden(
          "该定向邀请仅限指定邮箱账号接收",
        )
      }
    @schema.Nullable::Null => ()
  }
  if @repo.find_member_role(db, proj.id, user_id) is Some(_) {
    return { status: "already_member", project_id: proj.id, }
  }
  if inv.dto.requires_approval {
    @repo.insert_pending_join_request(
      db,
      id=@repo.next_ulid(clock),
      project_id=proj.id,
      invite_id=inv.dto.id,
      user_id~,
      now_ms=now,
    )
    { status: "pending_approval", project_id: proj.id, }
  } else {
    @repo.join_project_via_invite_tx(
      db,
      project_id=proj.id,
      user_id~,
      role=inv.dto.preset_role,
      activity_id=@repo.next_ulid(clock),
      now_ms=now,
    )
    { status: "joined", project_id: proj.id, }
  }
}

///|
pub async fn review_join_request(
  db : @orm_query.Db,
  clock : &@ciallo.Clock,
  user_id : String,
  project_id : String,
  request_id : String,
  approve : Bool,
) -> Unit {
  ignore(
    require_project_access(
      db,
      project_id,
      user_id,
      @domain.ProjectAction::InviteAndManageMembers(target_role=None),
    ),
  )
  let jr = match @repo.find_join_request_by_id(db, request_id) {
    Some(r) if r.project_id == project_id => r
    _ => raise @ciallo.HttpError::not_found("入组申请不存在")
  }
  if jr.status != "pending" {
    raise @ciallo.HttpError::custom(
      status=409,
      code="ALREADY_REVIEWED",
      message="该入组申请已处理",
    )
  }
  @repo.review_join_request_tx(
    db,
    request_id~,
    project_id~,
    target_user_id=jr.user_id,
    preset_role=jr.preset_role,
    reviewer_id=user_id,
    approve~,
    activity_id=@repo.next_ulid(clock),
    now_ms=@repo.now_ms(clock),
  )
}

///|
pub async fn update_member_role(
  db : @orm_query.Db,
  clock : &@ciallo.Clock,
  actor_user_id : String,
  project_id : String,
  target_user_id : String,
  req : @contract.UpdateMemberRoleReq,
) -> Unit {
  let target_existing = match
    @repo.find_member_role(db, project_id, target_user_id) {
    Some(r) => r
    None => raise @ciallo.HttpError::not_found("项目成员不存在")
  }
  let (proj, actor_role) = require_project_access(
    db,
    project_id,
    actor_user_id,
    @domain.ProjectAction::InviteAndManageMembers(
      target_role=Some(target_existing),
    ),
  )
  if proj.kind != "shared" {
    raise @ciallo.HttpError::bad_request(
      "仅团队协作项目支持调整成员角色",
    )
  }
  if target_existing == @domain.MemberRole::Owner {
    raise @ciallo.HttpError::forbidden(
      "不能直接修改所有者的角色，请使用所有者移交功能",
    )
  }
  let new_role = match @domain.MemberRole::parse(req.role) {
    Some(r) => r
    None =>
      raise @ciallo.HttpError::unprocessable([
        {
          path: "/role",
          message: "无效成员角色",
          expected: "admin | member | viewer",
        },
      ])
  }
  if !@domain.can_assign_role(actor_role, new_role) {
    raise @ciallo.HttpError::forbidden("当前角色无权分配目标角色")
  }
  @repo.update_member_role(
    db,
    project_id~,
    target_user_id~,
    role=new_role.as_str(),
    actor_id=actor_user_id,
    activity_id=@repo.next_ulid(clock),
    now_ms=@repo.now_ms(clock),
  )
}

///|
pub async fn remove_member(
  db : @orm_query.Db,
  clock : &@ciallo.Clock,
  actor_user_id : String,
  project_id : String,
  target_user_id : String,
  req : @contract.RemoveMemberReq,
) -> Unit {
  let target_existing = match
    @repo.find_member_role(db, project_id, target_user_id) {
    Some(r) => r
    None => raise @ciallo.HttpError::not_found("项目成员不存在")
  }
  if target_existing == @domain.MemberRole::Owner {
    raise @ciallo.HttpError::forbidden(
      "不能移除项目所有者，请先移交所有者权限",
    )
  }
  let (proj, _) = if actor_user_id == target_user_id {
    require_project_access(
      db,
      project_id,
      actor_user_id,
      @domain.ProjectAction::ViewBoard,
    )
  } else {
    require_project_access(
      db,
      project_id,
      actor_user_id,
      @domain.ProjectAction::InviteAndManageMembers(
        target_role=Some(target_existing),
      ),
    )
  }
  if proj.kind != "shared" {
    raise @ciallo.HttpError::bad_request("不能移除私人空间拥有者")
  }

  let active_tids = @repo.list_member_active_task_ids(
    db, project_id, target_user_id,
  )
  let reassign_to : String? = match req.handover_mode {
    Some("reassign") => {
      let target_uid = req.reassign_to_user_id.unwrap_or("").trim().to_owned()
      if target_uid.is_empty() || target_uid == target_user_id {
        raise @ciallo.HttpError::unprocessable([
          {
            path: "/reassign_to_user_id",
            message: "转交目标成员必须为其他在组项目成员",
            expected: "valid member user_id",
          },
        ])
      }
      if @repo.find_member_role(db, project_id, target_uid) is None {
        raise @ciallo.HttpError::unprocessable([
          {
            path: "/reassign_to_user_id",
            message: "转交目标不是该项目的成员",
            expected: "project member user_id",
          },
        ])
      }
      Some(target_uid)
    }
    Some("unassign") => None
    Some(_) =>
      raise @ciallo.HttpError::unprocessable([
        {
          path: "/handover_mode",
          message: "交接模式仅支持 reassign 或 unassign",
          expected: "reassign | unassign",
        },
      ])
    None =>
      if !active_tids.is_empty() {
        let ext : Map[String, Json] = Map([])
        ext["active_task_count"] = Json::number(
          active_tids.length().to_double(),
        )
        raise @ciallo.HttpError::custom(
          status=409,
          code="MEMBER_HAS_ACTIVE_TASKS",
          message="该成员仍有 \{active_tids.length()} 个未完成任务，请选择转交或置为未分配后再移除",
          extensions=ext,
        )
      } else {
        None
      }
  }

  @repo.remove_member_with_handover_tx(
    db,
    project_id~,
    target_user_id~,
    reassign_to_user_id=reassign_to,
    actor_id=actor_user_id,
    activity_id=@repo.next_ulid(clock),
    now_ms=@repo.now_ms(clock),
  )
}

///|
pub async fn delete_column_with_guard(
  db : @orm_query.Db,
  clock : &@ciallo.Clock,
  user_id : String,
  project_id : String,
  column_id : String,
  migrate_to_column_id : String?,
) -> Unit {
  ignore(
    require_project_access(
      db,
      project_id,
      user_id,
      @domain.ProjectAction::ManageColumnsAndTags,
    ),
  )
  let cols = @repo.list_project_columns(db, project_id)
  if cols.length() <= 1 {
    raise @ciallo.HttpError::bad_request(
      "不能删除项目的最后一个分栏",
    )
  }
  let mut found_src = false
  for c in cols {
    if c.id == column_id {
      found_src = true
      break
    }
  }
  if !found_src {
    raise @ciallo.HttpError::not_found(
      "分栏不存在或不属于当前项目",
    )
  }
  let active_cnt = @repo.count_active_tasks_in_column(db, column_id)
  let target_col : @contract.ColumnDto = match migrate_to_column_id {
    Some(tid) if !tid.trim().is_empty() => {
      let clean_tid = tid.trim().to_owned()
      if clean_tid == column_id {
        raise @ciallo.HttpError::unprocessable([
          {
            path: "/migrate_to_column_id",
            message: "迁移目标分栏不能与待删除分栏相同",
            expected: "different column id",
          },
        ])
      }
      let mut picked : @contract.ColumnDto? = None
      for c in cols {
        if c.id == clean_tid {
          picked = Some(c)
          break
        }
      }
      match picked {
        Some(c) => c
        None =>
          raise @ciallo.HttpError::unprocessable([
            {
              path: "/migrate_to_column_id",
              message: "迁移目标分栏不存在于当前项目中",
              expected: "valid column id in project",
            },
          ])
      }
    }
    _ => {
      if active_cnt > 0 {
        let ext : Map[String, Json] = Map([])
        ext["task_count"] = Json::number(active_cnt.to_double())
        raise @ciallo.HttpError::custom(
          status=409,
          code="COLUMN_NOT_EMPTY",
          message="该分栏下仍有 \{active_cnt} 个任务，请先选择迁移目标分栏",
          extensions=ext,
        )
      }
      let mut fallback : @contract.ColumnDto? = None
      for c in cols {
        if c.id != column_id {
          fallback = Some(c)
          break
        }
      }
      match fallback {
        Some(c) => c
        None =>
          raise @ciallo.HttpError::bad_request("缺少可用迁移目标分栏")
      }
    }
  }

  @repo.delete_column_with_migration_tx(
    db,
    project_id~,
    column_id~,
    target_column_id=target_col.id,
    target_is_done=target_col.is_done_column,
    actor_id=user_id,
    activity_id=@repo.next_ulid(clock),
    now_ms=@repo.now_ms(clock),
  )
}

///|
pub async fn list_trash(
  db : @orm_query.Db,
  user_id : String,
  project_id : String,
  deleted_by : String?,
) -> @contract.TrashListResp {
  ignore(
    require_project_access(
      db,
      project_id,
      user_id,
      @domain.ProjectAction::ViewBoard,
    ),
  )
  let tasks = @repo.list_project_trash_tasks(db, project_id, deleted_by)
  let deleted_projects = @repo.list_deleted_projects_owned(db, user_id)
  { tasks, deleted_projects, }
}

///|
pub async fn restore_project(
  db : @orm_query.Db,
  clock : &@ciallo.Clock,
  user_id : String,
  project_id : String,
) -> @contract.ProjectBoardResp {
  let owner_id = match @repo.find_deleted_project_owner(db, project_id) {
    Some(oid) => oid
    None => raise @ciallo.HttpError::not_found("回收站中未找到该项目")
  }
  if owner_id != user_id {
    raise @ciallo.HttpError::forbidden(
      "仅项目所有者可以恢复已删除的项目",
    )
  }
  @repo.restore_project_tx(
    db,
    project_id~,
    actor_id=user_id,
    activity_id=@repo.next_ulid(clock),
    now_ms=@repo.now_ms(clock),
  )
  get_project_board(db, clock, user_id, project_id, {
    only_mine: None,
    only_overdue: None,
    assignee_id: None,
    priority: None,
    tag_id: None,
    hide_completed: None,
    sort: None,
  })
}

///|
pub async fn list_notifications(
  db : @orm_query.Db,
  user_id : String,
) -> @contract.NotificationsResp {
  let (items, unread_count) = @repo.list_user_notifications(db, user_id)
  { items, unread_count, }
}

///|
pub async fn mark_notifications_read(
  db : @orm_query.Db,
  clock : &@ciallo.Clock,
  user_id : String,
  req : @contract.MarkNotificationsReadReq,
) -> Unit {
  @repo.mark_notifications_read(
    db,
    user_id~,
    notification_ids=req.notification_ids,
    mark_all=req.mark_all.unwrap_or(false),
    now_ms=@repo.now_ms(clock),
  )
}

///|
pub async fn run_maintenance_tick(
  db : @orm_query.Db,
  clock : &@ciallo.Clock,
) -> (Int32, Int32, Int32) {
  let now = @repo.now_ms(clock)
  let cutoff_30d = now - 30L * 86400_000L
  let (purged_tasks, purged_projects) = @repo.purge_expired_trash(
    db, cutoff_30d, now,
  )
  let due_soon_notifs = @repo.scan_and_insert_due_soon_notifications(db, clock)
  (purged_tasks, purged_projects, due_soon_notifs)
}
