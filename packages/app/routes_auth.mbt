///|
fn issue_csrf_for_ctx(
  ctx : @ciallo.Context,
  csrf_secret : Bytes,
  csrf_cookie : String,
  secure_cookies : Bool,
  force_rotate~ : Bool = false,
) -> String {
  let sid = match ctx.get(@security.session_key) {
    Some(sess) => sess.peek_id().unwrap_or("")
    None => ""
  }
  if !force_rotate {
    match ctx.cookie(csrf_cookie) {
      Some(existing) if !existing.is_empty() &&
        @security.verify_signed_csrf_token(
          existing[:],
          secret=csrf_secret[:],
          session_id=sid,
        ) => return existing
      _ => ()
    }
  }
  let nonce = @repo.next_ulid(ctx.clock())
  let token = @security.issue_csrf_token(
    secret=csrf_secret[:],
    nonce~,
    session_id=sid,
  )
  let cookie = @security.issue_csrf_cookie(
    secret=csrf_secret[:],
    nonce~,
    session_id=sid,
    cookie_name=csrf_cookie,
    secure=secure_cookies,
    same_site=@http.SameSite::Lax,
  )
  ctx.set_cookie(cookie)
  token
}

///|
fn set_session_user(
  sess : @security.Session,
  user : @contract.UserProfileDto,
) -> Unit {
  sess.set_string("uid", user.id)
  sess.set_string("email", user.email)
  sess.set_string("name", user.display_name)
  ignore(sess.regenerate())
}

///|
fn mount_auth_routes(
  api : @ciallo.App,
  csrf_secret : Bytes,
  csrf_cookie : String,
  secure_cookies : Bool,
) -> Unit raise @ciallo.AppBuildError {
  ignore(
    api.get_typed(
      "/auth/csrf",
      ctx => {
        ctx.set_header("cache-control", "no-store")
        let token = issue_csrf_for_ctx(
          ctx, csrf_secret, csrf_cookie, secure_cookies,
        )
        @contract.CsrfTokenResp::{ csrf_token: token, }
      },
      options=@ciallo.RouteOptions::RouteOptions(
        operation_id="getCsrfToken",
        summary="Issue a signed CSRF cookie and return the matching token",
        tags=["auth"],
      ),
    ),
  )

  ignore(
    api.post_typed(
      "/auth/register",
      status=201,
      (ctx, req : @contract.RegisterReq) => {
        ctx.set_header("cache-control", "no-store")
        let db = ctx.require(@orm_plugin.db_key)
        let user = @service.register_user(db, ctx.clock(), req)
        let sess = ctx.require(@security.session_key)
        set_session_user(sess, user)
        ignore(
          issue_csrf_for_ctx(
            ctx,
            csrf_secret,
            csrf_cookie,
            secure_cookies,
            force_rotate=true,
          ),
        )
        user
      },
      options=@ciallo.RouteOptions::RouteOptions(
        operation_id="registerUser",
        summary="Register a new user and initialize Inbox + 4 onboarding cards",
        tags=["auth"],
      ),
    ),
  )

  ignore(
    api.post_typed(
      "/auth/login",
      (ctx, req : @contract.LoginReq) => {
        ctx.set_header("cache-control", "no-store")
        let db = ctx.require(@orm_plugin.db_key)
        let user = @service.login_user(db, req)
        let sess = ctx.require(@security.session_key)
        set_session_user(sess, user)
        ignore(
          issue_csrf_for_ctx(
            ctx,
            csrf_secret,
            csrf_cookie,
            secure_cookies,
            force_rotate=true,
          ),
        )
        user
      },
      options=@ciallo.RouteOptions::RouteOptions(
        operation_id="loginUser",
        summary="Authenticate user and rotate encrypted session cookie",
        tags=["auth"],
      ),
    ),
  )

  ignore(
    api.post_typed(
      "/auth/logout",
      status=204,
      (ctx, _body : @schema.NoContent) => {
        ctx.set_header("cache-control", "no-store")
        match ctx.get(@security.session_key) {
          Some(sess) => sess.destroy()
          None => ()
        }
        @schema.NoContent::{ }
      },
      options=@ciallo.RouteOptions::RouteOptions(
        operation_id="logoutUser",
        summary="Destroy encrypted session cookie",
        tags=["auth"],
      ),
    ),
  )

  ignore(
    api.get_typed(
      "/bootstrap",
      ctx => {
        ctx.set_header("cache-control", "no-store")
        let actor = ctx.require(@ports.actor_key)
        let db = ctx.require(@orm_plugin.db_key)
        let csrf_token = issue_csrf_for_ctx(
          ctx, csrf_secret, csrf_cookie, secure_cookies,
        )
        @service.get_bootstrap(db, ctx.clock(), actor.user_id, csrf_token)
      },
      options=@ciallo.RouteOptions::RouteOptions(
        operation_id="getBootstrap",
        summary="Fetch authenticated workspace bootstrap data (user, counts, sidebar)",
        tags=["auth"],
      ),
    ),
  )

  ignore(
    api.patch_typed(
      "/me",
      (ctx, req : @contract.UpdateProfileReq) => {
        ctx.set_header("cache-control", "no-store")
        let actor = ctx.require(@ports.actor_key)
        let db = ctx.require(@orm_plugin.db_key)
        let updated = @service.update_profile(
          db,
          ctx.clock(),
          actor.user_id,
          req,
        )
        match ctx.get(@security.session_key) {
          Some(sess) => sess.set_string("name", updated.display_name)
          None => ()
        }
        updated
      },
      options=@ciallo.RouteOptions::RouteOptions(
        operation_id="updateProfile",
        summary="Update current user display name, avatar color, and timezone",
        tags=["auth"],
      ),
    ),
  )
}
