///|
fn mount_project_routes(sub : @ciallo.App) -> Unit raise @ciallo.AppBuildError {
  ignore(
    sub.get_typed(
      "/templates",
      _ctx => @contract.TemplateListResp::{
        templates: @service.list_project_templates(),
      },
      options=@ciallo.RouteOptions::RouteOptions(
        operation_id="listTemplates",
        summary="List built-in project templates",
        tags=["projects"],
      ),
    ),
  )

  ignore(
    sub.post_typed(
      "/projects",
      status=201,
      (ctx, req : @contract.CreateProjectReq) => {
        let actor = ctx.require(@ports.actor_key)
        let db = ctx.require(@orm_plugin.db_key)
        @service.create_project(db, ctx.clock(), actor.user_id, req)
      },
      options=@ciallo.RouteOptions::RouteOptions(
        operation_id="createProject",
        summary="Create a private list or shared project (optionally from a template)",
        tags=["projects"],
      ),
    ),
  )

  ignore(
    sub.get_typed(
      "/projects/:project_id/board",
      ctx => {
        let actor = ctx.require(@ports.actor_key)
        let db = ctx.require(@orm_plugin.db_key)
        let project_id = require_param(ctx, "project_id")
        let q : @contract.BoardQuery = ctx.query_as()
        @service.get_project_board(
          db,
          ctx.clock(),
          actor.user_id,
          project_id,
          q,
        )
      },
      options=@ciallo.RouteOptions::RouteOptions(
        operation_id="getProjectBoard",
        summary="Get project board columns, filtered/sorted tasks, members, and tags",
        tags=["projects"],
      ).with_query((None : @contract.BoardQuery?)),
    ),
  )

  ignore(
    sub.patch_typed(
      "/projects/:project_id",
      (ctx, req : @contract.UpdateProjectReq) => {
        let actor = ctx.require(@ports.actor_key)
        let db = ctx.require(@orm_plugin.db_key)
        let project_id = require_param(ctx, "project_id")
        @service.update_project(db, ctx.clock(), actor.user_id, project_id, req)
      },
      options=@ciallo.RouteOptions::RouteOptions(
        operation_id="updateProject",
        summary="Update shared project metadata (Owner only)",
        tags=["projects"],
      ),
    ),
  )

  ignore(
    sub.patch_typed(
      "/projects/:project_id/preferences",
      status=204,
      (ctx, req : @contract.UpdateProjectPreferencesReq) => {
        let actor = ctx.require(@ports.actor_key)
        let db = ctx.require(@orm_plugin.db_key)
        let project_id = require_param(ctx, "project_id")
        @service.update_project_preferences(db, actor.user_id, project_id, req)
        @schema.NoContent::{ }
      },
      options=@ciallo.RouteOptions::RouteOptions(
        operation_id="updateProjectPreferences",
        summary="Update current user's star, pin, and sidebar sort position for a project",
        tags=["projects"],
      ),
    ),
  )

  ignore(
    sub.post_typed(
      "/projects/:project_id/transfer-ownership",
      status=204,
      (ctx, req : @contract.TransferOwnershipReq) => {
        let actor = ctx.require(@ports.actor_key)
        let db = ctx.require(@orm_plugin.db_key)
        let project_id = require_param(ctx, "project_id")
        @service.transfer_project_ownership(
          db,
          ctx.clock(),
          actor.user_id,
          project_id,
          req,
        )
        @schema.NoContent::{ }
      },
      options=@ciallo.RouteOptions::RouteOptions(
        operation_id="transferOwnership",
        summary="Transfer project ownership to another member (Owner only)",
        tags=["projects"],
      ),
    ),
  )

  ignore(
    sub.delete_typed(
      "/projects/:project_id",
      ctx => {
        let actor = ctx.require(@ports.actor_key)
        let db = ctx.require(@orm_plugin.db_key)
        let project_id = require_param(ctx, "project_id")
        @service.soft_delete_project(db, ctx.clock(), actor.user_id, project_id)
      },
      options=@ciallo.RouteOptions::RouteOptions(
        operation_id="deleteProject",
        summary="Soft-delete a project into the 30-day trash (Owner only)",
        tags=["projects"],
      ),
    ),
  )

  ignore(
    sub.post_typed(
      "/projects/:project_id/columns",
      status=201,
      (ctx, req : @contract.CreateColumnReq) => {
        let actor = ctx.require(@ports.actor_key)
        let db = ctx.require(@orm_plugin.db_key)
        let project_id = require_param(ctx, "project_id")
        @service.create_column(db, ctx.clock(), actor.user_id, project_id, req)
      },
      options=@ciallo.RouteOptions::RouteOptions(
        operation_id="createColumn",
        summary="Create a custom workflow column",
        tags=["columns"],
      ),
    ),
  )

  ignore(
    sub.patch_typed(
      "/columns/:column_id",
      (ctx, req : @contract.UpdateColumnReq) => {
        let actor = ctx.require(@ports.actor_key)
        let db = ctx.require(@orm_plugin.db_key)
        let column_id = require_param(ctx, "column_id")
        @service.update_column(db, ctx.clock(), actor.user_id, column_id, req)
      },
      options=@ciallo.RouteOptions::RouteOptions(
        operation_id="updateColumn",
        summary="Update column name, color, WIP limit (nullable), or position",
        tags=["columns"],
      ),
    ),
  )

  ignore(
    sub.post_typed(
      "/projects/:project_id/tags",
      status=201,
      (ctx, req : @contract.CreateTagReq) => {
        let actor = ctx.require(@ports.actor_key)
        let db = ctx.require(@orm_plugin.db_key)
        let project_id = require_param(ctx, "project_id")
        @service.create_tag(db, ctx.clock(), actor.user_id, project_id, req)
      },
      options=@ciallo.RouteOptions::RouteOptions(
        operation_id="createTag",
        summary="Create a colored project tag",
        tags=["tags"],
      ),
    ),
  )

  ignore(
    sub.patch_typed(
      "/tags/:tag_id",
      (ctx, req : @contract.UpdateTagReq) => {
        let actor = ctx.require(@ports.actor_key)
        let db = ctx.require(@orm_plugin.db_key)
        let tag_id = require_param(ctx, "tag_id")
        @service.update_tag(db, actor.user_id, tag_id, req)
      },
      options=@ciallo.RouteOptions::RouteOptions(
        operation_id="updateTag",
        summary="Rename or recolor a project tag",
        tags=["tags"],
      ),
    ),
  )

  ignore(
    sub.delete_typed(
      "/tags/:tag_id",
      status=204,
      ctx => {
        let actor = ctx.require(@ports.actor_key)
        let db = ctx.require(@orm_plugin.db_key)
        let tag_id = require_param(ctx, "tag_id")
        @service.delete_tag(db, actor.user_id, tag_id)
        @schema.NoContent::{ }
      },
      options=@ciallo.RouteOptions::RouteOptions(
        operation_id="deleteTag",
        summary="Delete a project tag",
        tags=["tags"],
      ),
    ),
  )
}
