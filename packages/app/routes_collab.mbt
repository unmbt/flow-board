///|
fn mount_public_collab_routes(
  api : @ciallo.App,
) -> Unit raise @ciallo.AppBuildError {
  ignore(
    api.get_typed(
      "/invites/:token/preview",
      ctx => {
        let db = ctx.require(@orm_plugin.db_key)
        let token = require_param(ctx, "token")
        @service.preview_invite(db, ctx.clock(), token)
      },
      options=@ciallo.RouteOptions::RouteOptions(
        operation_id="previewInvite",
        summary="Publicly preview invite project name, role, and expiry",
        tags=["invites"],
      ),
    ),
  )
}

///|
fn mount_collab_routes(sub : @ciallo.App) -> Unit raise @ciallo.AppBuildError {
  ignore(
    sub.get_typed(
      "/projects/:project_id/members",
      ctx => {
        let actor = ctx.require(@ports.actor_key)
        let db = ctx.require(@orm_plugin.db_key)
        let project_id = require_param(ctx, "project_id")
        @service.list_project_members_and_invites(
          db,
          ctx.clock(),
          actor.user_id,
          project_id,
        )
      },
      options=@ciallo.RouteOptions::RouteOptions(
        operation_id="listProjectMembers",
        summary="List project members, active invites, and pending join requests",
        tags=["collab"],
      ),
    ),
  )

  ignore(
    sub.post_typed(
      "/projects/:project_id/invites",
      status=201,
      (ctx, req : @contract.CreateInviteReq) => {
        let actor = ctx.require(@ports.actor_key)
        let db = ctx.require(@orm_plugin.db_key)
        let project_id = require_param(ctx, "project_id")
        @service.create_invite(db, ctx.clock(), actor.user_id, project_id, req)
      },
      options=@ciallo.RouteOptions::RouteOptions(
        operation_id="createInvite",
        summary="Create an email or shareable link invite",
        tags=["invites"],
      ),
    ),
  )

  ignore(
    sub.delete_typed(
      "/projects/:project_id/invites/:invite_id",
      status=204,
      ctx => {
        let actor = ctx.require(@ports.actor_key)
        let db = ctx.require(@orm_plugin.db_key)
        let project_id = require_param(ctx, "project_id")
        let invite_id = require_param(ctx, "invite_id")
        @service.revoke_invite(
          db,
          ctx.clock(),
          actor.user_id,
          project_id,
          invite_id,
        )
        @schema.NoContent::{ }
      },
      options=@ciallo.RouteOptions::RouteOptions(
        operation_id="revokeInvite",
        summary="Revoke an active project invite",
        tags=["invites"],
      ),
    ),
  )

  ignore(
    sub.post_typed(
      "/invites/:token/accept",
      (ctx, _body : @schema.NoContent) => {
        let actor = ctx.require(@ports.actor_key)
        let db = ctx.require(@orm_plugin.db_key)
        let token = require_param(ctx, "token")
        @service.accept_invite(
          db,
          ctx.clock(),
          actor.user_id,
          actor.email,
          token,
        )
      },
      options=@ciallo.RouteOptions::RouteOptions(
        operation_id="acceptInvite",
        summary="Accept a project invite (joins or enters pending approval queue)",
        tags=["invites"],
      ),
    ),
  )

  ignore(
    sub.post_typed(
      "/projects/:project_id/join-requests/:request_id/review",
      status=204,
      (ctx, req : @contract.ReviewJoinRequestReq) => {
        let actor = ctx.require(@ports.actor_key)
        let db = ctx.require(@orm_plugin.db_key)
        let project_id = require_param(ctx, "project_id")
        let request_id = require_param(ctx, "request_id")
        @service.review_join_request(
          db,
          ctx.clock(),
          actor.user_id,
          project_id,
          request_id,
          req.approve,
        )
        @schema.NoContent::{ }
      },
      options=@ciallo.RouteOptions::RouteOptions(
        operation_id="reviewJoinRequest",
        summary="Approve or reject a pending join request",
        tags=["invites"],
      ),
    ),
  )

  ignore(
    sub.patch_typed(
      "/projects/:project_id/members/:user_id",
      status=204,
      (ctx, req : @contract.UpdateMemberRoleReq) => {
        let actor = ctx.require(@ports.actor_key)
        let db = ctx.require(@orm_plugin.db_key)
        let project_id = require_param(ctx, "project_id")
        let target_uid = require_param(ctx, "user_id")
        @service.update_member_role(
          db,
          ctx.clock(),
          actor.user_id,
          project_id,
          target_uid,
          req,
        )
        @schema.NoContent::{ }
      },
      options=@ciallo.RouteOptions::RouteOptions(
        operation_id="updateMemberRole",
        summary="Update a project member's role (Admin cannot change Owner)",
        tags=["collab"],
      ),
    ),
  )

  ignore(
    sub.delete_typed(
      "/projects/:project_id/members/:user_id",
      status=204,
      ctx => {
        let actor = ctx.require(@ports.actor_key)
        let db = ctx.require(@orm_plugin.db_key)
        let project_id = require_param(ctx, "project_id")
        let target_uid = require_param(ctx, "user_id")
        let body_text = ctx.request().body.read_all_text()
        let req : @contract.RemoveMemberReq = if body_text.trim().is_empty() {
          {
            handover_mode: ctx.query("handover_mode"),
            reassign_to_user_id: ctx.query("reassign_to_user_id"),
          }
        } else {
          let json = @json.parse(body_text[:]) catch {
            _ =>
              raise @ciallo.HttpError::bad_request("无效的 JSON 请求体")
          }
          @json.from_json(json) catch {
            _ =>
              raise @ciallo.HttpError::bad_request(
                "RemoveMemberReq 字段格式无效",
              )
          }
        }
        @service.remove_member(
          db,
          ctx.clock(),
          actor.user_id,
          project_id,
          target_uid,
          req,
        )
        @schema.NoContent::{ }
      },
      options=@ciallo.RouteOptions::RouteOptions(
        operation_id="removeMember",
        summary="Remove member or leave project with active-task handover guard (409 MEMBER_HAS_ACTIVE_TASKS)",
        tags=["collab"],
      ),
    ),
  )

  ignore(
    sub.delete_typed(
      "/projects/:project_id/columns/:column_id",
      status=204,
      ctx => {
        let actor = ctx.require(@ports.actor_key)
        let db = ctx.require(@orm_plugin.db_key)
        let project_id = require_param(ctx, "project_id")
        let column_id = require_param(ctx, "column_id")
        let q : @contract.DeleteColumnQuery = ctx.query_as()
        @service.delete_column_with_guard(
          db,
          ctx.clock(),
          actor.user_id,
          project_id,
          column_id,
          q.migrate_to_column_id,
        )
        @schema.NoContent::{ }
      },
      options=@ciallo.RouteOptions::RouteOptions(
        operation_id="deleteColumn",
        summary="Delete column with non-empty guard (409 COLUMN_NOT_EMPTY) or atomic task migration",
        tags=["columns"],
      ).with_query((None : @contract.DeleteColumnQuery?)),
    ),
  )

  ignore(
    sub.get_typed(
      "/projects/:project_id/trash",
      ctx => {
        let actor = ctx.require(@ports.actor_key)
        let db = ctx.require(@orm_plugin.db_key)
        let project_id = require_param(ctx, "project_id")
        let q : @contract.TrashQuery = ctx.query_as()
        @service.list_trash(db, actor.user_id, project_id, q.deleted_by)
      },
      options=@ciallo.RouteOptions::RouteOptions(
        operation_id="listTrash",
        summary="List 30-day soft-deleted tasks in project and soft-deleted projects owned by user",
        tags=["trash"],
      ).with_query((None : @contract.TrashQuery?)),
    ),
  )

  ignore(
    sub.post_typed(
      "/projects/:project_id/restore",
      (ctx, _body : @schema.NoContent) => {
        let actor = ctx.require(@ports.actor_key)
        let db = ctx.require(@orm_plugin.db_key)
        let project_id = require_param(ctx, "project_id")
        @service.restore_project(db, ctx.clock(), actor.user_id, project_id)
      },
      options=@ciallo.RouteOptions::RouteOptions(
        operation_id="restoreProject",
        summary="Restore a soft-deleted project from the 30-day trash",
        tags=["trash"],
      ),
    ),
  )

  ignore(
    sub.get_typed(
      "/notifications",
      ctx => {
        let actor = ctx.require(@ports.actor_key)
        let db = ctx.require(@orm_plugin.db_key)
        @service.list_notifications(db, actor.user_id)
      },
      options=@ciallo.RouteOptions::RouteOptions(
        operation_id="listNotifications",
        summary="List low-noise user notifications and unread count",
        tags=["notifications"],
      ),
    ),
  )

  ignore(
    sub.post_typed(
      "/notifications/read",
      status=204,
      (ctx, req : @contract.MarkNotificationsReadReq) => {
        let actor = ctx.require(@ports.actor_key)
        let db = ctx.require(@orm_plugin.db_key)
        @service.mark_notifications_read(db, ctx.clock(), actor.user_id, req)
        @schema.NoContent::{ }
      },
      options=@ciallo.RouteOptions::RouteOptions(
        operation_id="markNotificationsRead",
        summary="Mark specific notifications or all notifications as read",
        tags=["notifications"],
      ),
    ),
  )
}

///|
pub async fn run_maintenance_tick(
  db : @orm_query.Db,
  clock~ : &@ciallo.Clock = @ciallo.SystemClock::SystemClock(),
) -> (Int32, Int32, Int32) {
  @service.run_maintenance_tick(db, clock)
}
