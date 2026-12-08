///|
pub async fn require_project_access(
  db : @orm_query.Db,
  project_id : String,
  user_id : String,
  action : @domain.ProjectAction,
) -> (@contract.ProjectSummaryDto, @domain.MemberRole) {
  let (proj, role) = match
    @repo.get_project_with_role(db, project_id, user_id) {
    Some(pair) => pair
    None =>
      raise @ciallo.HttpError::forbidden(
        "无权访问该项目或项目不存在",
      )
  }
  if !@domain.can_perform(
      role,
      action,
      viewer_can_comment=proj.viewer_can_comment,
    ) {
    raise @ciallo.HttpError::forbidden(
      "当前项目角色无权执行此操作",
    )
  }
  (proj, role)
}

///|
pub async fn create_project(
  db : @orm_query.Db,
  clock : &@ciallo.Clock,
  user_id : String,
  req : @contract.CreateProjectReq,
) -> @contract.ProjectBoardResp {
  let kind = req.kind.trim().to_owned()
  if kind != "private" && kind != "shared" {
    raise @ciallo.HttpError::unprocessable([
      {
        path: "/kind",
        message: "项目类型仅支持 private 或 shared",
        expected: "private | shared",
      },
    ])
  }
  let name = req.name.trim().to_owned()
  if name.is_empty() {
    raise @ciallo.HttpError::unprocessable([
      {
        path: "/name",
        message: "项目名称不能为空",
        expected: "non-empty string",
      },
    ])
  }
  let tpl_key = req.template_key.unwrap_or("blank").trim().to_owned()
  let default_view = match req.default_view {
    Some("list") => "list"
    Some("board") => "board"
    None =>
      if kind == "private" {
        "list"
      } else if tpl_key == "content" {
        "list"
      } else {
        "board"
      }
    Some(_) =>
      raise @ciallo.HttpError::unprocessable([
        {
          path: "/default_view",
          message: "默认视图仅支持 list 或 board",
          expected: "list | board",
        },
      ])
  }
  let color = match req.color {
    Some(c) if !c.trim().is_empty() => c.trim().to_owned()
    _ => if kind == "private" { "#64748B" } else { "#4F46E5" }
  }
  let announcement = match req.announcement {
    Some(a) => a.trim().to_owned()
    None => ""
  }
  let project_id = @repo.next_ulid(clock)
  let now = @repo.now_ms(clock)

  let existing = @repo.list_user_sidebar_projects(db, user_id)
  let mut last_pos : String? = None
  for item in existing {
    if @domain.lex_compare(last_pos.unwrap_or(""), item.sidebar_position) < 0 {
      last_pos = Some(item.sidebar_position)
    }
  }
  let sidebar_pos = @domain.rank_between(last_pos, None)

  let (cols, tags, tasks) = if kind == "private" {
    let ranks = @domain.rebalance_ranks(2)
    (
      [
        @repo.InitColumnSeed::{
          id: @repo.next_ulid(clock),
          name: "待办",
          color: "#64748B",
          position: ranks[0],
          wip_limit: None,
          is_done: false,
        },
        @repo.InitColumnSeed::{
          id: @repo.next_ulid(clock),
          name: "已完成",
          color: "#10B981",
          position: ranks[1],
          wip_limit: None,
          is_done: true,
        },
      ],
      [],
      [],
    )
  } else {
    build_template_seeds(clock, tpl_key)
  }

  @repo.create_project_with_seeds(
    db,
    project_id~,
    kind~,
    name~,
    color~,
    announcement~,
    default_view~,
    owner_id=user_id,
    sidebar_position=sidebar_pos,
    columns=cols,
    tags~,
    tasks~,
    now_ms=now,
  )

  get_project_board(db, clock, user_id, project_id, @contract.BoardQuery::{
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
pub async fn get_project_board(
  db : @orm_query.Db,
  clock : &@ciallo.Clock,
  user_id : String,
  project_id : String,
  query : @contract.BoardQuery,
) -> @contract.ProjectBoardResp {
  let (project, _role) = require_project_access(
    db,
    project_id,
    user_id,
    @domain.ProjectAction::ViewBoard,
  )
  let now = @repo.now_ms(clock)
  let done_cutoff = now - 7L * 86400000L
  let columns = @repo.list_project_columns(db, project_id)
  let tasks = @repo.list_board_tasks_filtered(
    db,
    project_id~,
    viewer_user_id=user_id,
    now_ms=now,
    done_cutoff_ms=done_cutoff,
    query~,
  )
  let older_done_count = @repo.count_older_done_tasks(
    db, project_id, done_cutoff,
  )
  let members = if project.kind == "shared" {
    @repo.list_project_members(db, project_id)
  } else {
    []
  }
  let tags = @repo.list_project_tags(db, project_id)
  { project, columns, tasks, members, tags, older_done_count, }
}

///|
pub async fn update_project(
  db : @orm_query.Db,
  clock : &@ciallo.Clock,
  user_id : String,
  project_id : String,
  req : @contract.UpdateProjectReq,
) -> @contract.ProjectSummaryDto {
  let (proj, _role) = require_project_access(
    db,
    project_id,
    user_id,
    @domain.ProjectAction::ManageProjectSettings,
  )
  if proj.kind == "inbox" {
    raise @ciallo.HttpError::bad_request(
      "系统收集箱不支持修改基本信息",
    )
  }
  let next_name = match req.name {
    Some(n) => {
      let t = n.trim().to_owned()
      if t.is_empty() {
        raise @ciallo.HttpError::unprocessable([
          {
            path: "/name",
            message: "项目名称不能为空",
            expected: "non-empty string",
          },
        ])
      }
      t
    }
    None => proj.name
  }
  let next_color = match req.color {
    Some(c) if !c.trim().is_empty() => c.trim().to_owned()
    _ => proj.color
  }
  let next_ann = match req.announcement {
    Some(a) => a.trim().to_owned()
    None => proj.announcement
  }
  let next_dv = match req.default_view {
    Some("list") => "list"
    Some("board") => "board"
    Some(_) =>
      raise @ciallo.HttpError::unprocessable([
        {
          path: "/default_view",
          message: "默认视图仅支持 list 或 board",
          expected: "list | board",
        },
      ])
    None => proj.default_view
  }
  let next_vcc = req.viewer_can_comment.unwrap_or(proj.viewer_can_comment)
  @repo.update_project_fields(
    db,
    project_id~,
    name=next_name,
    color=next_color,
    announcement=next_ann,
    default_view=next_dv,
    viewer_can_comment=next_vcc,
    now_ms=@repo.now_ms(clock),
  )
  {
    ..proj,
    name: next_name,
    color: next_color,
    announcement: next_ann,
    default_view: next_dv,
    viewer_can_comment: next_vcc,
  }
}

///|
pub async fn update_project_preferences(
  db : @orm_query.Db,
  user_id : String,
  project_id : String,
  req : @contract.UpdateProjectPreferencesReq,
) -> Unit {
  ignore(
    require_project_access(
      db,
      project_id,
      user_id,
      @domain.ProjectAction::ViewBoard,
    ),
  )
  let (cur_star, cur_pin, cur_pos) = match
    @repo.get_member_preferences(db, project_id, user_id) {
    Some(p) => p
    None => raise @ciallo.HttpError::not_found("成员关系不存在")
  }
  @repo.update_member_preferences(
    db,
    project_id~,
    user_id~,
    is_starred=req.is_starred.unwrap_or(cur_star),
    is_pinned=req.is_pinned.unwrap_or(cur_pin),
    sidebar_position=req.sidebar_position.unwrap_or(cur_pos),
  )
}

///|
pub async fn transfer_project_ownership(
  db : @orm_query.Db,
  clock : &@ciallo.Clock,
  user_id : String,
  project_id : String,
  req : @contract.TransferOwnershipReq,
) -> Unit {
  let (proj, _role) = require_project_access(
    db,
    project_id,
    user_id,
    @domain.ProjectAction::ManageProjectSettings,
  )
  if proj.kind != "shared" {
    raise @ciallo.HttpError::bad_request("仅共享项目支持移交所有权")
  }
  if req.new_owner_user_id == user_id {
    return
  }
  match @repo.get_project_with_role(db, project_id, req.new_owner_user_id) {
    Some(_) => ()
    None =>
      raise @ciallo.HttpError::bad_request(
        "目标接收人不是本项目成员",
      )
  }
  @repo.transfer_project_ownership_tx(
    db,
    project_id~,
    old_owner_id=user_id,
    new_owner_id=req.new_owner_user_id,
    now_ms=@repo.now_ms(clock),
  )
}

///|
pub async fn soft_delete_project(
  db : @orm_query.Db,
  clock : &@ciallo.Clock,
  user_id : String,
  project_id : String,
) -> @contract.DeletedProjectResp {
  let (proj, _role) = require_project_access(
    db,
    project_id,
    user_id,
    @domain.ProjectAction::ManageProjectSettings,
  )
  if proj.kind == "inbox" {
    raise @ciallo.HttpError::bad_request("系统收集箱不可删除")
  }
  let now = @repo.now_ms(clock)
  @repo.soft_delete_project(db, project_id~, deleted_by=user_id, now_ms=now)
  { project_id, deleted_at_ms: now, }
}

///|
pub async fn create_column(
  db : @orm_query.Db,
  clock : &@ciallo.Clock,
  user_id : String,
  project_id : String,
  req : @contract.CreateColumnReq,
) -> @contract.ColumnDto {
  ignore(
    require_project_access(
      db,
      project_id,
      user_id,
      @domain.ProjectAction::ManageColumnsAndTags,
    ),
  )
  let name = req.name.trim().to_owned()
  if name.is_empty() {
    raise @ciallo.HttpError::unprocessable([
      {
        path: "/name",
        message: "分栏名称不能为空",
        expected: "non-empty string",
      },
    ])
  }
  match req.wip_limit {
    Some(w) if w <= 0 =>
      raise @ciallo.HttpError::unprocessable([
        {
          path: "/wip_limit",
          message: "WIP 上限必须大于 0",
          expected: "> 0",
        },
      ])
    _ => ()
  }
  let cols = @repo.list_project_columns(db, project_id)
  let pos = match req.after_column_id {
    Some(after_id) => {
      let mut prev_pos : String? = None
      let mut next_pos : String? = None
      for i in 0..<cols.length() {
        if cols[i].id == after_id {
          prev_pos = Some(cols[i].position)
          if i + 1 < cols.length() {
            next_pos = Some(cols[i + 1].position)
          }
          break
        }
      }
      @domain.rank_between(prev_pos, next_pos)
    }
    None => {
      // Insert before done column if one exists at the tail
      let mut last_non_done : String? = None
      let mut done_pos : String? = None
      for c in cols {
        if c.is_done_column && done_pos is None {
          done_pos = Some(c.position)
        } else if done_pos is None {
          last_non_done = Some(c.position)
        }
      }
      @domain.rank_between(last_non_done, done_pos)
    }
  }
  let color = match req.color {
    Some(c) if !c.trim().is_empty() => c.trim().to_owned()
    _ => "#64748B"
  }
  let col_id = @repo.next_ulid(clock)
  let now = @repo.now_ms(clock)
  @repo.insert_column(
    db,
    id=col_id,
    project_id~,
    name~,
    color~,
    position=pos,
    wip_limit=req.wip_limit,
    is_done=false,
    now_ms=now,
  )
  let wip_dto = match req.wip_limit {
    Some(w) => @schema.Nullable::Value(w)
    None => @schema.Nullable::Null
  }
  {
    id: col_id,
    project_id,
    name,
    color,
    position: pos,
    wip_limit: wip_dto,
    is_done_column: false,
  }
}

///|
pub async fn update_column(
  db : @orm_query.Db,
  clock : &@ciallo.Clock,
  user_id : String,
  column_id : String,
  req : @contract.UpdateColumnReq,
) -> @contract.ColumnDto {
  let col = match @repo.find_column_by_id(db, column_id) {
    Some(c) => c
    None => raise @ciallo.HttpError::not_found("分栏不存在")
  }
  ignore(
    require_project_access(
      db,
      col.project_id,
      user_id,
      @domain.ProjectAction::ManageColumnsAndTags,
    ),
  )
  let next_name = match req.name {
    Some(n) => {
      let t = n.trim().to_owned()
      if t.is_empty() {
        raise @ciallo.HttpError::unprocessable([
          {
            path: "/name",
            message: "分栏名称不能为空",
            expected: "non-empty string",
          },
        ])
      }
      t
    }
    None => col.name
  }
  let next_color = match req.color {
    Some(c) if !c.trim().is_empty() => c.trim().to_owned()
    _ => col.color
  }
  let next_wip : Int32? = match req.wip_limit {
    None => col.wip_limit
    Some(@schema.Nullable::Null) => None
    Some(@schema.Nullable::Value(w)) => {
      if w <= 0 {
        raise @ciallo.HttpError::unprocessable([
          {
            path: "/wip_limit",
            message: "WIP 上限必须大于 0",
            expected: "> 0",
          },
        ])
      }
      Some(w)
    }
  }
  let next_pos = match req.position {
    Some(p) if !p.is_empty() => p
    _ => col.position
  }
  @repo.update_column(
    db,
    column_id~,
    name=next_name,
    color=next_color,
    wip_limit=next_wip,
    position=next_pos,
    now_ms=@repo.now_ms(clock),
  )
  {
    id: col.id,
    project_id: col.project_id,
    name: next_name,
    color: next_color,
    position: next_pos,
    wip_limit: match next_wip {
      Some(w) => @schema.Nullable::Value(w)
      None => @schema.Nullable::Null
    },
    is_done_column: col.is_done_column,
  }
}

///|
pub async fn create_tag(
  db : @orm_query.Db,
  clock : &@ciallo.Clock,
  user_id : String,
  project_id : String,
  req : @contract.CreateTagReq,
) -> @contract.TagDto {
  ignore(
    require_project_access(
      db,
      project_id,
      user_id,
      @domain.ProjectAction::ManageColumnsAndTags,
    ),
  )
  let name = req.name.trim().to_owned()
  if name.is_empty() {
    raise @ciallo.HttpError::unprocessable([
      {
        path: "/name",
        message: "标签名称不能为空",
        expected: "non-empty string",
      },
    ])
  }
  let color = if req.color.trim().is_empty() {
    "#10B981"
  } else {
    req.color.trim().to_owned()
  }
  let tag_id = @repo.next_ulid(clock)
  @repo.insert_tag(
    db,
    id=tag_id,
    project_id~,
    name~,
    color~,
    now_ms=@repo.now_ms(clock),
  )
  { id: tag_id, project_id, name, color, }
}

///|
pub async fn update_tag(
  db : @orm_query.Db,
  user_id : String,
  tag_id : String,
  req : @contract.UpdateTagReq,
) -> @contract.TagDto {
  let tag = match @repo.find_tag_by_id(db, tag_id) {
    Some(t) => t
    None => raise @ciallo.HttpError::not_found("标签不存在")
  }
  ignore(
    require_project_access(
      db,
      tag.project_id,
      user_id,
      @domain.ProjectAction::ManageColumnsAndTags,
    ),
  )
  let next_name = match req.name {
    Some(n) => {
      let t = n.trim().to_owned()
      if t.is_empty() {
        raise @ciallo.HttpError::unprocessable([
          {
            path: "/name",
            message: "标签名称不能为空",
            expected: "non-empty string",
          },
        ])
      }
      t
    }
    None => tag.name
  }
  let next_color = match req.color {
    Some(c) if !c.trim().is_empty() => c.trim().to_owned()
    _ => tag.color
  }
  @repo.update_tag(db, tag_id~, name=next_name, color=next_color)
  { ..tag, name: next_name, color: next_color, }
}

///|
pub async fn delete_tag(
  db : @orm_query.Db,
  user_id : String,
  tag_id : String,
) -> Unit {
  let tag = match @repo.find_tag_by_id(db, tag_id) {
    Some(t) => t
    None => raise @ciallo.HttpError::not_found("标签不存在")
  }
  ignore(
    require_project_access(
      db,
      tag.project_id,
      user_id,
      @domain.ProjectAction::ManageColumnsAndTags,
    ),
  )
  @repo.delete_tag(db, tag_id)
}
