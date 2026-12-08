///|
fn mount_sync_search_blob_routes(
  sub : @ciallo.App,
) -> Unit raise @ciallo.AppBuildError {
  ignore(
    sub.post_typed(
      "/projects/:project_id/sync",
      (ctx, req : @contract.SyncProjectReq) => {
        let actor = ctx.require(@ports.actor_key)
        let db = ctx.require(@orm_plugin.db_key)
        let hub = ctx.require(@ports.realtime_hub_key)
        let project_id = require_param(ctx, "project_id")
        @service.sync_project(
          db,
          hub,
          ctx.clock(),
          actor.user_id,
          project_id,
          req,
        )
      },
      options=@ciallo.RouteOptions::RouteOptions(
        operation_id="syncProject",
        summary="Heartbeat presence lease (30s TTL) and pull incremental board updates + active edit locks",
        tags=["realtime"],
      ),
    ),
  )

  ignore(
    sub.post_typed(
      "/tasks/:task_id/edit-lock/acquire",
      (ctx, req : @contract.EditLockLeaseReq) => {
        let actor = ctx.require(@ports.actor_key)
        let db = ctx.require(@orm_plugin.db_key)
        let hub = ctx.require(@ports.realtime_hub_key)
        let task_id = require_param(ctx, "task_id")
        @service.acquire_edit_lock(
          db,
          hub,
          ctx.clock(),
          actor.user_id,
          task_id,
          req.lease_token,
        )
      },
      options=@ciallo.RouteOptions::RouteOptions(
        operation_id="acquireEditLock",
        summary="Acquire description edit lock (45s TTL) or return 423 EDIT_LOCK_HELD",
        tags=["realtime"],
      ),
    ),
  )

  ignore(
    sub.post_typed(
      "/tasks/:task_id/edit-lock/renew",
      (ctx, req : @contract.EditLockLeaseReq) => {
        let actor = ctx.require(@ports.actor_key)
        let db = ctx.require(@orm_plugin.db_key)
        let hub = ctx.require(@ports.realtime_hub_key)
        let task_id = require_param(ctx, "task_id")
        @service.renew_edit_lock(
          db,
          hub,
          ctx.clock(),
          actor.user_id,
          task_id,
          req.lease_token,
        )
      },
      options=@ciallo.RouteOptions::RouteOptions(
        operation_id="renewEditLock",
        summary="Renew active description edit lock (recommended every 15s)",
        tags=["realtime"],
      ),
    ),
  )

  ignore(
    sub.post_typed(
      "/tasks/:task_id/edit-lock/release",
      status=204,
      (ctx, req : @contract.EditLockLeaseReq) => {
        let actor = ctx.require(@ports.actor_key)
        let db = ctx.require(@orm_plugin.db_key)
        let hub = ctx.require(@ports.realtime_hub_key)
        let task_id = require_param(ctx, "task_id")
        @service.release_edit_lock(
          db,
          hub,
          actor.user_id,
          task_id,
          req.lease_token,
        )
        @schema.NoContent::{ }
      },
      options=@ciallo.RouteOptions::RouteOptions(
        operation_id="releaseEditLock",
        summary="Release description edit lock on blur or save",
        tags=["realtime"],
      ),
    ),
  )

  ignore(
    sub.get_typed(
      "/search",
      ctx => {
        let actor = ctx.require(@ports.actor_key)
        let db = ctx.require(@orm_plugin.db_key)
        let q : @contract.SearchQuery = ctx.query_as()
        @service.search_tasks(db, actor.user_id, q)
      },
      options=@ciallo.RouteOptions::RouteOptions(
        operation_id="searchTasks",
        summary="Global FTS5 instant search scoped strictly to user's visible projects",
        tags=["search"],
      ).with_query((None : @contract.SearchQuery?)),
    ),
  )

  ignore(
    sub.post(
      "/tasks/:task_id/attachments",
      ctx => {
        let actor = ctx.require(@ports.actor_key)
        let db = ctx.require(@orm_plugin.db_key)
        let blobs = ctx.require(@ports.blob_store_key)
        let task_id = require_param(ctx, "task_id")
        let req = ctx.request()
        let ct = match req.headers.get("content-type") {
          Some(v) => v
          None =>
            raise @ciallo.HttpError::bad_request(
              "缺少 multipart/form-data Content-Type 头",
            )
        }
        let reader = @http.MultipartReader::from_body(
          ct[:],
          req.body,
          limits=@http.MultipartLimits::MultipartLimits(
            max_parts=8,
            max_part_bytes=10_485_760L,
          ),
        ) catch {
          _ =>
            raise @ciallo.HttpError::bad_request(
              "无效的 multipart/form-data 上传请求",
            )
        }
        let mut uploaded_name = ""
        let mut uploaded_ct = "application/octet-stream"
        let mut uploaded_bytes : Bytes? = None
        while true {
          let part = match
            (reader.next_part() catch {
              _ =>
                raise @ciallo.HttpError::custom(
                  status=413,
                  code="ATTACHMENT_TOO_LARGE",
                  message="附件上传解析失败或超出 10 MB 限制",
                )
            }) {
            Some(p) => p
            None => break
          }
          if uploaded_bytes is None &&
            (part.name == "file" || part.filename is Some(_)) {
            uploaded_name = match part.safe_filename {
              Some(sf) => sf
              None =>
                match part.filename {
                  Some(raw_f) => @http.sanitize_filename(raw_f[:])
                  None => "attachment.bin"
                }
            }
            uploaded_ct = part.content_type
            let data = part.read_all_bytes(max_bytes=10_485_760L) catch {
              _ =>
                raise @ciallo.HttpError::custom(
                  status=413,
                  code="ATTACHMENT_TOO_LARGE",
                  message="单个附件不能超过 10 MB",
                )
            }
            uploaded_bytes = Some(data)
          } else {
            part.drain() catch {
              _ => ()
            }
          }
        }
        let data = match uploaded_bytes {
          Some(b) => b
          None =>
            raise @ciallo.HttpError::bad_request("未找到 file 文件分片")
        }
        let dto = @service.upload_attachment(
          db,
          blobs,
          ctx.clock(),
          actor.user_id,
          task_id,
          file_name=uploaded_name,
          content_type=uploaded_ct,
          data~,
        )
        let hdrs = @http.Headers::Headers()
        hdrs.set("content-type", "application/json; charset=utf-8")
        @http.Response::Response(
          status=201,
          headers=hdrs,
          body=@http.Body::Bytes(@utf8.encode(ToJson::to_json(dto).stringify())),
        )
      },
      options=@ciallo.RouteOptions::RouteOptions(
        operation_id="uploadAttachment",
        summary="Upload a file attachment (<=10MB, strict MIME allowlist)",
        tags=["attachments"],
      ),
    ),
  )

  ignore(
    sub.get(
      "/attachments/:attachment_id/download",
      ctx => {
        let actor = ctx.require(@ports.actor_key)
        let db = ctx.require(@orm_plugin.db_key)
        let blobs = ctx.require(@ports.blob_store_key)
        let attachment_id = require_param(ctx, "attachment_id")
        let (dto, data) = @service.download_attachment(
          db,
          blobs,
          actor.user_id,
          attachment_id,
        )
        let safe_name = @http.sanitize_filename(dto.file_name[:])
        let hdrs = @http.Headers::Headers()
        hdrs.set("content-type", dto.content_type)
        hdrs.set("x-content-type-options", "nosniff")
        hdrs.set("content-disposition", "attachment; filename=\"\{safe_name}\"")
        @http.Response::Response(
          status=200,
          headers=hdrs,
          body=@http.Body::Bytes(data),
        )
      },
      options=@ciallo.RouteOptions::RouteOptions(
        operation_id="downloadAttachment",
        summary="Download attachment bytes with X-Content-Type-Options: nosniff",
        tags=["attachments"],
      ),
    ),
  )

  ignore(
    sub.delete_typed(
      "/attachments/:attachment_id",
      status=204,
      ctx => {
        let actor = ctx.require(@ports.actor_key)
        let db = ctx.require(@orm_plugin.db_key)
        let blobs = ctx.require(@ports.blob_store_key)
        let attachment_id = require_param(ctx, "attachment_id")
        @service.delete_attachment(db, blobs, actor.user_id, attachment_id)
        @schema.NoContent::{ }
      },
      options=@ciallo.RouteOptions::RouteOptions(
        operation_id="deleteAttachment",
        summary="Delete an attachment from database and BlobStore",
        tags=["attachments"],
      ),
    ),
  )
}
