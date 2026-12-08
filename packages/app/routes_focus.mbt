///|
async fn require_auth_guard(ctx : @ciallo.Context) -> @http.Response? {
  @async.pause()
  ctx.set_header("cache-control", "no-store")
  match ctx.get(@ports.actor_key) {
    Some(_) => None
    None =>
      Some(
        @ciallo.HttpError::unauthorized("Authentication required").to_response(
          trace_id=ctx.trace_id(),
          instance=ctx.request().url.path,
        ),
      )
  }
}

///|
fn require_param(
  ctx : @ciallo.Context,
  name : StringView,
) -> String raise @ciallo.HttpError {
  match ctx.param(name) {
    Some(v) if !v.is_empty() => v
    _ => raise @ciallo.HttpError::bad_request("missing path param '\{name}'")
  }
}

///|
fn mount_focus_and_project_routes(
  api : @ciallo.App,
) -> Unit raise @ciallo.AppBuildError {
  mount_public_collab_routes(api)
  ignore(
    api.guard_group(before_handle=[require_auth_guard], sub => {
      ignore(
        sub.get_typed(
          "/views/inbox",
          ctx => {
            let actor = ctx.require(@ports.actor_key)
            let db = ctx.require(@orm_plugin.db_key)
            @service.get_inbox_view(db, actor.user_id)
          },
          options=@ciallo.RouteOptions::RouteOptions(
            operation_id="getInboxView",
            summary="Get user personal Inbox tasks",
            tags=["focus"],
          ),
        ),
      )

      ignore(
        sub.get_typed(
          "/views/today",
          ctx => {
            let actor = ctx.require(@ports.actor_key)
            let db = ctx.require(@orm_plugin.db_key)
            let q : @contract.TodayQuery = ctx.query_as()
            @service.get_today_view(db, ctx.clock(), actor.user_id, q.date)
          },
          options=@ciallo.RouteOptions::RouteOptions(
            operation_id="getTodayView",
            summary="Aggregate overdue, due-today, and planned-today tasks across all visible spaces",
            tags=["focus"],
          ).with_query((None : @contract.TodayQuery?)),
        ),
      )

      ignore(
        sub.get_typed(
          "/views/upcoming",
          ctx => {
            let actor = ctx.require(@ports.actor_key)
            let db = ctx.require(@orm_plugin.db_key)
            let q : @contract.UpcomingQuery = ctx.query_as()
            @service.get_upcoming_view(
              db,
              ctx.clock(),
              actor.user_id,
              q.from_date,
              q.days,
            )
          },
          options=@ciallo.RouteOptions::RouteOptions(
            operation_id="getUpcomingView",
            summary="Get upcoming scheduled tasks grouped by date",
            tags=["focus"],
          ).with_query((None : @contract.UpcomingQuery?)),
        ),
      )

      ignore(
        sub.get_typed(
          "/views/created-by-me",
          ctx => {
            let actor = ctx.require(@ports.actor_key)
            let db = ctx.require(@orm_plugin.db_key)
            let q : @contract.CreatedByMeQuery = ctx.query_as()
            @service.get_created_by_me_view(
              db,
              actor.user_id,
              q.project_id,
              include_completed=q.include_completed.unwrap_or(false),
            )
          },
          options=@ciallo.RouteOptions::RouteOptions(
            operation_id="getCreatedByMeView",
            summary="List tasks created by the current user across visible spaces",
            tags=["focus"],
          ).with_query((None : @contract.CreatedByMeQuery?)),
        ),
      )

      mount_project_routes(sub)
      mount_task_routes(sub)
      mount_collab_routes(sub)
      mount_sync_search_blob_routes(sub)
    }),
  )
}
