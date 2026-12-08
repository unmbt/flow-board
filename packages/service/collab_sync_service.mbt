///|
pub async fn sync_project(
  db : @orm_query.Db,
  hub : &@ports.RealtimeHub,
  clock : &@ciallo.Clock,
  user_id : String,
  project_id : String,
  req : @contract.SyncProjectReq,
) -> @contract.SyncProjectResp {
  ignore(
    require_project_access(
      db,
      project_id,
      user_id,
      @domain.ProjectAction::ViewBoard,
    ),
  )
  let now = @repo.now_ms(clock)
  let online = hub.heartbeat(
    project_id~,
    user_id~,
    active_task_id=req.active_task_id,
    now_ms=now,
  )
  let online_members : Array[@contract.PresenceMemberDto] = []
  for m in online {
    online_members.push({
      user_id: m.user_id,
      display_name: m.display_name,
      avatar_color: m.avatar_color,
      active_task_id: match m.active_task_id {
        Some(tid) => @schema.Nullable::Value(tid)
        None => @schema.Nullable::Null
      },
      expires_at_ms: m.expires_at_ms,
    })
  }
  let since = req.since_updated_at_ms.unwrap_or(0L)
  let changed_tasks = if since > 0L {
    @repo.list_changed_tasks_since(db, project_id, since)
  } else {
    []
  }
  let deleted_task_ids = if since > 0L {
    @repo.list_deleted_task_ids_since(db, project_id, since)
  } else {
    []
  }
  let active_locks = @repo.list_project_active_locks(db, project_id, now)
  {
    server_time_ms: now,
    online_members,
    changed_tasks,
    deleted_task_ids,
    active_locks,
  }
}

///|
pub async fn acquire_edit_lock(
  db : @orm_query.Db,
  hub : &@ports.RealtimeHub,
  clock : &@ciallo.Clock,
  user_id : String,
  task_id : String,
  lease_token : String,
) -> @contract.EditLockDto {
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
  let tok = lease_token.trim().to_owned()
  if tok.is_empty() {
    raise @ciallo.HttpError::unprocessable([
      {
        path: "/lease_token",
        message: "lease_token 不能为空",
        expected: "non-empty string",
      },
    ])
  }
  match
    hub.acquire_edit_lock(
      task_id~,
      field_name="description",
      user_id~,
      lease_token=tok,
      now_ms=now,
    ) {
    @ports.EditLockOutcome::Acquired(info) =>
      {
        task_id: info.task_id,
        field_name: info.field_name,
        holder_user_id: info.holder_user_id,
        holder_name: info.holder_name,
        lease_token: info.lease_token,
        expires_at_ms: info.expires_at_ms,
      }
    @ports.EditLockOutcome::HeldByOther(holder) => {
      let ext : Map[String, Json] = Map([])
      ext["holder_user_id"] = Json::string(holder.holder_user_id)
      ext["holder_name"] = Json::string(holder.holder_name)
      ext["expires_at_ms"] = Json::string(holder.expires_at_ms.to_string())
      raise @ciallo.HttpError::custom(
        status=423,
        code="EDIT_LOCK_HELD",
        message="\{holder.holder_name} 正在编辑此描述…",
        extensions=ext,
      )
    }
    @ports.EditLockOutcome::.. =>
      raise @ciallo.HttpError::internal("未知的编辑锁状态")
  }
}

///|
pub async fn renew_edit_lock(
  db : @orm_query.Db,
  hub : &@ports.RealtimeHub,
  clock : &@ciallo.Clock,
  user_id : String,
  task_id : String,
  lease_token : String,
) -> @contract.EditLockRenewResp {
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
  let renewed = hub.renew_edit_lock(
    task_id~,
    field_name="description",
    user_id~,
    lease_token~,
    now_ms=now,
  )
  { renewed, expires_at_ms: now + 45_000L, }
}

///|
pub async fn release_edit_lock(
  db : @orm_query.Db,
  hub : &@ports.RealtimeHub,
  user_id : String,
  task_id : String,
  lease_token : String,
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
  hub.release_edit_lock(
    task_id~,
    field_name="description",
    user_id~,
    lease_token~,
  )
}

///|
pub async fn search_tasks(
  db : @orm_query.Db,
  user_id : String,
  q : @contract.SearchQuery,
) -> @contract.SearchResp {
  let items = @repo.fts_search_user_tasks(
    db,
    user_id~,
    query=q.q,
    project_id=q.project_id,
    assignee_id=q.assignee_id,
    limit=q.limit.unwrap_or(30),
  )
  { items, }
}

///|
fn normalize_mime_type(raw : String) -> String {
  let base = match raw.find(";") {
    Some(idx) => raw[:idx].to_owned()
    None => raw
  }
  base.trim().to_lower().to_owned()
}

///|
fn is_allowed_attachment_mime(mime : String) -> Bool {
  match mime {
    "image/png"
    | "image/jpeg"
    | "image/webp"
    | "image/gif"
    | "application/pdf"
    | "text/plain"
    | "text/markdown"
    | "application/zip"
    | "application/x-zip-compressed"
    | "application/vnd.openxmlformats-officedocument.wordprocessingml.document"
    | "application/vnd.openxmlformats-officedocument.spreadsheetml.sheet"
    | "application/vnd.openxmlformats-officedocument.presentationml.presentation" =>
      true
    _ => false
  }
}

///|
pub async fn upload_attachment(
  db : @orm_query.Db,
  blobs : &@ports.BlobStore,
  clock : &@ciallo.Clock,
  user_id : String,
  task_id : String,
  file_name~ : String,
  content_type~ : String,
  data~ : Bytes,
) -> @contract.AttachmentDto {
  let raw = match @repo.find_task_raw(db, task_id) {
    Some(t) => t
    None => raise @ciallo.HttpError::not_found("任务不存在")
  }
  let (proj, role) = require_project_access(
    db,
    raw.project_id,
    user_id,
    @domain.ProjectAction::ViewBoard,
  )
  let can_edit_or_comment = @domain.can_perform(
      role,
      @domain.ProjectAction::EditTasks,
    ) ||
    @domain.can_perform(
      role,
      @domain.ProjectAction::Comment,
      viewer_can_comment=proj.viewer_can_comment,
    )
  if !can_edit_or_comment {
    raise @ciallo.HttpError::forbidden("当前角色无权上传附件")
  }

  let size = data.length().to_int64()
  if size <= 0L {
    raise @ciallo.HttpError::bad_request("附件内容不能为空")
  }
  if size > 10_485_760L {
    raise @ciallo.HttpError::custom(
      status=413,
      code="ATTACHMENT_TOO_LARGE",
      message="单个附件大小不能超过 10 MB",
    )
  }
  let mime = normalize_mime_type(content_type)
  if !is_allowed_attachment_mime(mime) {
    raise @ciallo.HttpError::custom(
      status=415,
      code="UNSUPPORTED_ATTACHMENT_MIME",
      message="不支持的文件类型：\{mime}",
    )
  }
  let clean_name = if file_name.trim().is_empty() {
    "attachment.bin"
  } else {
    file_name.trim().to_owned()
  }
  let att_id = @repo.next_ulid(clock)
  let now = @repo.now_ms(clock)
  let storage_key = "attachments/\{raw.project_id}/\{task_id}/\{att_id}_\{clean_name}"

  blobs.put(key=storage_key, content_type=mime, data~) catch {
    @ports.BlobError::TooLarge(_) =>
      raise @ciallo.HttpError::custom(
        status=413,
        code="ATTACHMENT_TOO_LARGE",
        message="附件超出大小限制",
      )
    @ports.BlobError::UnsupportedMime(m) =>
      raise @ciallo.HttpError::custom(
        status=415,
        code="UNSUPPORTED_ATTACHMENT_MIME",
        message="不支持的文件类型：\{m}",
      )
    err =>
      raise @ciallo.HttpError::internal(
        "附件存储失败: \{@debug.to_string(err)}",
      )
  }

  @repo.insert_attachment(
    db,
    id=att_id,
    project_id=raw.project_id,
    task_id~,
    uploader_id=user_id,
    file_name=clean_name,
    content_type=mime,
    size_bytes=size,
    storage_key~,
    now_ms=now,
  ) catch {
    err => {
      blobs.delete(key=storage_key) catch {
        _ => ()
      }
      raise @ciallo.HttpError::internal(
        "附件元数据写入失败: \{@debug.to_string(err)}",
      )
    }
  }

  {
    id: att_id,
    project_id: raw.project_id,
    task_id,
    comment_id: @schema.Nullable::Null,
    uploader_id: user_id,
    file_name: clean_name,
    content_type: mime,
    size_bytes: size,
    created_at_ms: now,
  }
}

///|
pub async fn download_attachment(
  db : @orm_query.Db,
  blobs : &@ports.BlobStore,
  user_id : String,
  attachment_id : String,
) -> (@contract.AttachmentDto, Bytes) {
  let rec = match @repo.find_attachment_by_id(db, attachment_id) {
    Some(r) => r
    None => raise @ciallo.HttpError::not_found("附件不存在")
  }
  ignore(
    require_project_access(
      db,
      rec.dto.project_id,
      user_id,
      @domain.ProjectAction::ViewBoard,
    ),
  )
  let obj = match
    (blobs.get(key=rec.storage_key) catch {
      err =>
        raise @ciallo.HttpError::internal(
          "附件读取失败: \{@debug.to_string(err)}",
        )
    }) {
    Some(o) => o
    None => raise @ciallo.HttpError::not_found("附件文件内容已丢失")
  }
  (rec.dto, obj.data)
}

///|
pub async fn delete_attachment(
  db : @orm_query.Db,
  blobs : &@ports.BlobStore,
  user_id : String,
  attachment_id : String,
) -> Unit {
  let rec = match @repo.find_attachment_by_id(db, attachment_id) {
    Some(r) => r
    None => raise @ciallo.HttpError::not_found("附件不存在")
  }
  ignore(
    require_project_access(
      db,
      rec.dto.project_id,
      user_id,
      @domain.ProjectAction::DeleteTask(
        is_creator=rec.dto.uploader_id == user_id,
      ),
    ),
  )
  @repo.delete_attachment_row(db, attachment_id)
  blobs.delete(key=rec.storage_key) catch {
    _ => ()
  }
}
