///|
fn mount_task_routes(sub : @ciallo.App) -> Unit raise @ciallo.AppBuildError {
  ignore(
    sub.post_typed(
      "/projects/:project_id/tasks",
      status=201,
      (ctx, req : @contract.CreateTaskReq) => {
        let actor = ctx.require(@ports.actor_key)
        let db = ctx.require(@orm_plugin.db_key)
        let project_id = require_param(ctx, "project_id")
        @service.create_task(db, ctx.clock(), actor.user_id, project_id, req)
      },
      options=@ciallo.RouteOptions::RouteOptions(
        operation_id="createTask",
        summary="Create a task in a project (title-only 1s quick add supported)",
        tags=["tasks"],
      ),
    ),
  )

  ignore(
    sub.get_typed(
      "/projects/:project_id/archived-done",
      ctx => {
        let actor = ctx.require(@ports.actor_key)
        let db = ctx.require(@orm_plugin.db_key)
        let project_id = require_param(ctx, "project_id")
        let q : @contract.ArchivedDoneQuery = ctx.query_as()
        @service.list_archived_done_tasks(
          db,
          ctx.clock(),
          actor.user_id,
          project_id,
          q.cursor,
          q.limit,
        )
      },
      options=@ciallo.RouteOptions::RouteOptions(
        operation_id="listArchivedDoneTasks",
        summary="List completed tasks older than 7 days (collapsed by default)",
        tags=["tasks"],
      ).with_query((None : @contract.ArchivedDoneQuery?)),
    ),
  )

  ignore(
    sub.get_typed(
      "/tasks/:task_id",
      ctx => {
        let actor = ctx.require(@ports.actor_key)
        let db = ctx.require(@orm_plugin.db_key)
        let task_id = require_param(ctx, "task_id")
        @service.get_task_detail(db, ctx.clock(), actor.user_id, task_id)
      },
      options=@ciallo.RouteOptions::RouteOptions(
        operation_id="getTaskDetail",
        summary="Get full task detail for the right-hand non-blocking drawer",
        tags=["tasks"],
      ),
    ),
  )

  ignore(
    sub.patch_typed(
      "/tasks/:task_id",
      (ctx, req : @contract.UpdateTaskReq) => {
        let actor = ctx.require(@ports.actor_key)
        let db = ctx.require(@orm_plugin.db_key)
        let task_id = require_param(ctx, "task_id")
        @service.update_task(db, ctx.clock(), actor.user_id, task_id, req)
      },
      options=@ciallo.RouteOptions::RouteOptions(
        operation_id="updateTask",
        summary="Update task fields with optimistic version lock and edit-lock guard",
        tags=["tasks"],
      ),
    ),
  )

  ignore(
    sub.post_typed(
      "/tasks/:task_id/toggle-complete",
      (ctx, req : @contract.ToggleCompleteReq) => {
        let actor = ctx.require(@ports.actor_key)
        let db = ctx.require(@orm_plugin.db_key)
        let task_id = require_param(ctx, "task_id")
        @service.toggle_complete_task(
          db,
          ctx.clock(),
          actor.user_id,
          task_id,
          req,
        )
      },
      options=@ciallo.RouteOptions::RouteOptions(
        operation_id="toggleTaskComplete",
        summary="Toggle completion with bidirectional Done-column synchronization",
        tags=["tasks"],
      ),
    ),
  )

  ignore(
    sub.post_typed(
      "/tasks/:task_id/move",
      (ctx, req : @contract.MoveTaskReq) => {
        let actor = ctx.require(@ports.actor_key)
        let db = ctx.require(@orm_plugin.db_key)
        let task_id = require_param(ctx, "task_id")
        @service.move_task(db, ctx.clock(), actor.user_id, task_id, req)
      },
      options=@ciallo.RouteOptions::RouteOptions(
        operation_id="moveTask",
        summary="Move task within/across columns or across spaces",
        tags=["tasks"],
      ),
    ),
  )

  ignore(
    sub.post_typed(
      "/tasks/:task_id/archive",
      status=204,
      (ctx, req : @contract.ArchiveTaskReq) => {
        let actor = ctx.require(@ports.actor_key)
        let db = ctx.require(@orm_plugin.db_key)
        let task_id = require_param(ctx, "task_id")
        @service.archive_task(
          db,
          ctx.clock(),
          actor.user_id,
          task_id,
          req.archived,
        )
        @schema.NoContent::{ }
      },
      options=@ciallo.RouteOptions::RouteOptions(
        operation_id="archiveTask",
        summary="Archive or unarchive a task",
        tags=["tasks"],
      ),
    ),
  )

  ignore(
    sub.delete_typed(
      "/tasks/:task_id",
      ctx => {
        let actor = ctx.require(@ports.actor_key)
        let db = ctx.require(@orm_plugin.db_key)
        let task_id = require_param(ctx, "task_id")
        @service.soft_delete_task(db, ctx.clock(), actor.user_id, task_id)
      },
      options=@ciallo.RouteOptions::RouteOptions(
        operation_id="deleteTask",
        summary="Soft-delete task into 30-day trash (5s undo supported)",
        tags=["tasks"],
      ),
    ),
  )

  ignore(
    sub.post_typed(
      "/tasks/:task_id/restore",
      (ctx, _body : @schema.NoContent) => {
        let actor = ctx.require(@ports.actor_key)
        let db = ctx.require(@orm_plugin.db_key)
        let task_id = require_param(ctx, "task_id")
        @service.restore_task(db, ctx.clock(), actor.user_id, task_id)
      },
      options=@ciallo.RouteOptions::RouteOptions(
        operation_id="restoreTask",
        summary="Restore soft-deleted task in place",
        tags=["tasks"],
      ),
    ),
  )

  ignore(
    sub.post_typed(
      "/tasks/:task_id/subtasks",
      status=201,
      (ctx, req : @contract.CreateSubtaskReq) => {
        let actor = ctx.require(@ports.actor_key)
        let db = ctx.require(@orm_plugin.db_key)
        let task_id = require_param(ctx, "task_id")
        @service.create_subtask(db, ctx.clock(), actor.user_id, task_id, req)
      },
      options=@ciallo.RouteOptions::RouteOptions(
        operation_id="createSubtask",
        summary="Add a subtask checklist item",
        tags=["subtasks"],
      ),
    ),
  )

  ignore(
    sub.patch_typed(
      "/subtasks/:subtask_id",
      (ctx, req : @contract.UpdateSubtaskReq) => {
        let actor = ctx.require(@ports.actor_key)
        let db = ctx.require(@orm_plugin.db_key)
        let subtask_id = require_param(ctx, "subtask_id")
        @service.update_subtask(db, ctx.clock(), actor.user_id, subtask_id, req)
      },
      options=@ciallo.RouteOptions::RouteOptions(
        operation_id="updateSubtask",
        summary="Update or toggle a subtask",
        tags=["subtasks"],
      ),
    ),
  )

  ignore(
    sub.delete_typed(
      "/subtasks/:subtask_id",
      status=204,
      ctx => {
        let actor = ctx.require(@ports.actor_key)
        let db = ctx.require(@orm_plugin.db_key)
        let subtask_id = require_param(ctx, "subtask_id")
        @service.delete_subtask(db, actor.user_id, subtask_id)
        @schema.NoContent::{ }
      },
      options=@ciallo.RouteOptions::RouteOptions(
        operation_id="deleteSubtask",
        summary="Delete a subtask",
        tags=["subtasks"],
      ),
    ),
  )

  ignore(
    sub.post_typed(
      "/tasks/:task_id/comments",
      status=201,
      (ctx, req : @contract.CreateCommentReq) => {
        let actor = ctx.require(@ports.actor_key)
        let db = ctx.require(@orm_plugin.db_key)
        let task_id = require_param(ctx, "task_id")
        @service.create_comment(db, ctx.clock(), actor.user_id, task_id, req)
      },
      options=@ciallo.RouteOptions::RouteOptions(
        operation_id="createComment",
        summary="Post a comment with @mentions and immutable activity log",
        tags=["comments"],
      ),
    ),
  )

  ignore(
    sub.post_typed(
      "/tasks/batch",
      (ctx, req : @contract.BatchTasksReq) => {
        let actor = ctx.require(@ports.actor_key)
        let db = ctx.require(@orm_plugin.db_key)
        @service.batch_update_tasks(db, ctx.clock(), actor.user_id, req)
      },
      options=@ciallo.RouteOptions::RouteOptions(
        operation_id="batchTasks",
        summary="Batch update up to N tasks (D1-safe <=80 param chunking + per-project RBAC)",
        tags=["tasks"],
      ),
    ),
  )
}
