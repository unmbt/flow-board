///|
pub struct AppConfig {
  runtime_name : String
  session_secret : Bytes
  csrf_secret : Bytes
  secure_cookies : Bool
  trust_proxy : Bool
  enable_compress : Bool
  clock : &@ciallo.Clock
  blob_store : &@ports.BlobStore?
  realtime_hub : &@ports.RealtimeHub?
  expose_docs : Bool
}

///|
pub fn AppConfig::AppConfig(
  runtime_name~ : String = "native-sqlite",
  session_secret~ : Bytes = b"flowboard-dev-session-secret-32b",
  csrf_secret~ : Bytes = b"flowboard-dev-csrf-secret-key-32",
  secure_cookies~ : Bool = false,
  trust_proxy~ : Bool = false,
  enable_compress~ : Bool = true,
  clock~ : &@ciallo.Clock = @ciallo.SystemClock::SystemClock(),
  blob_store? : &@ports.BlobStore,
  realtime_hub? : &@ports.RealtimeHub,
  expose_docs~ : Bool = true,
) -> AppConfig {
  {
    runtime_name,
    session_secret,
    csrf_secret,
    secure_cookies,
    trust_proxy,
    enable_compress,
    clock,
    blob_store,
    realtime_hub,
    expose_docs,
  }
}

///|
pub fn api_info() -> @ciallo.OpenApiInfo {
  @ciallo.OpenApiInfo::OpenApiInfo(
    title="FlowBoard API",
    version="0.1.0",
    description="Lightweight multi-user todo and shared Kanban workspace on unmbt/ciallo",
  )
}

///|
fn session_cookie_name(secure_cookies : Bool) -> String {
  if secure_cookies {
    "__Host-fb_session"
  } else {
    "fb_session"
  }
}

///|
fn csrf_cookie_name(secure_cookies : Bool) -> String {
  if secure_cookies {
    "__Host-fb_csrf"
  } else {
    "fb_csrf"
  }
}

///|
pub fn build_api_subapp(
  runtime_name~ : String = "native-sqlite",
  csrf_secret~ : Bytes = b"flowboard-dev-csrf-secret-key-32",
  csrf_cookie~ : String = "fb_csrf",
  secure_cookies~ : Bool = false,
  clock~ : &@ciallo.Clock = @ciallo.SystemClock::SystemClock(),
) -> @ciallo.App raise @ciallo.AppBuildError {
  let api = @ciallo.App::App(clock~)
  ignore(
    api.get_typed(
      "/health",
      _ctx => @service.build_health(runtime_name),
      options=@ciallo.RouteOptions::RouteOptions(
        operation_id="getHealth",
        summary="Service health check for SSR loopback and monitoring",
        tags=["system"],
      ),
    ),
  )
  mount_auth_routes(api, csrf_secret, csrf_cookie, secure_cookies)
  mount_focus_and_project_routes(api)
  api
}

///|
/// Builds the cross-target (`-all+native+js`, zero `#cfg`) FlowBoard application.
/// Follows the ADR-017 lexical mount order:
/// global cross-cutting bundles FIRST -> DB/error hooks -> /api/v1 -> SsrBundle LAST.
fn normalize_32_bytes(raw : Bytes) -> Bytes {
  if raw.length() == 32 {
    raw
  } else {
    @crypto.sha256(raw[:])
  }
}

///|
pub fn build_app(
  config~ : AppConfig = AppConfig::AppConfig(),
  db? : @orm_query.Db,
  db_on_close? : async () -> Unit,
  ssr_engine~ : &@ssr.SsrEngine,
  assets? : &@static.AssetSource,
  kv~ : &@ciallo.KvStore = @ciallo.MemoryKv::MemoryKv(),
  extra_health_checks~ : Array[&@ciallo.HealthCheck] = [],
) -> @ciallo.App raise @ciallo.AppBuildError {
  let s_cookie = session_cookie_name(config.secure_cookies)
  let c_cookie = csrf_cookie_name(config.secure_cookies)

  let session_opts = @security.SessionOptions::SessionOptions(
    keys=[@config.Secret::Secret(normalize_32_bytes(config.session_secret))],
    cookie_name=s_cookie,
    cookie_options=@http.CookieOptions::CookieOptions(
      path="/",
      http_only=true,
      secure=config.secure_cookies,
      same_site=@http.SameSite::Lax,
    ),
    clock=config.clock,
  )

  let csrf_opts = @security.CsrfOptions::CsrfOptions(
    cookie_name=c_cookie,
    header_name="x-csrf-token",
    secret=config.csrf_secret,
    session_cookie_name=s_cookie,
    bind_session=true,
    trust_proxy=config.trust_proxy,
    use_fetch_metadata=true,
  )

  let helmet_opts = @security.HelmetOptions::HelmetOptions(
    frame_options="DENY",
    referrer_policy="strict-origin-when-cross-origin",
  )

  let actuator_opts = @actuator.ActuatorOptions::ActuatorOptions(
    extra_checks=extra_health_checks,
  )

  let mut app = @ciallo.App::App(clock=config.clock).use_bundle(
    @actuator.ActuatorBundle::ActuatorBundle(options=actuator_opts),
  )
  if config.enable_compress {
    app = app.use_bundle(@compress.CompressBundle::CompressBundle())
  }
  app = app
    .use_bundle(@security.HelmetBundle::HelmetBundle(options=helmet_opts))
    .use_bundle(@security.SessionBundle::SessionBundle(options=session_opts))
    .use_bundle(@security.CsrfBundle::CsrfBundle(options=csrf_opts))

  match config.blob_store {
    Some(bs) => app = app.provide(@ports.blob_store_key, bs)
    None => ()
  }
  match config.realtime_hub {
    Some(hub) => app = app.provide(@ports.realtime_hub_key, hub)
    None => ()
  }
  match db {
    Some(d) =>
      app = app.use_bundle(
        @orm_plugin.bundle(d, name="flowboard-db", on_close?=db_on_close),
      )
    None =>
      app = app.on_error(
        scope=@ciallo.Scope::Global,
        @orm_plugin.data_error_mapper,
      )
  }

  // Enrich per-request Db context (Native singleton or CF per-request Env binding)
  // and hydrate optional actor_key from encrypted session.
  app = app.on_before_handle(scope=@ciallo.Scope::Global, ctx => {
    let maybe_actor : @ports.AuthActor? = match ctx.get(@security.session_key) {
      Some(sess) =>
        match
          (
            sess.get_string("uid"),
            sess.get_string("email"),
            sess.get_string("name"),
          ) {
          (Some(uid), Some(email), Some(name)) => {
            let actor : @ports.AuthActor = {
              user_id: uid,
              email,
              display_name: name,
            }
            ctx.set(@ports.actor_key, actor)
            Some(actor)
          }
          _ => None
        }
      None => None
    }
    let resolved_db : @orm_query.Db? = match ctx.get(@orm_plugin.db_key) {
      Some(d) => Some(d)
      None => ctx.get_state(@orm_plugin.db_key)
    }
    match resolved_db {
      Some(base_db) => {
        let base_ctx = base_db.default_context()
        let actor_id : String? = match maybe_actor {
          Some(a) => Some(a.user_id)
          None => base_ctx.actor_id
        }
        let req_db = base_db.with_context({
          ..base_ctx,
          traceparent: Some(ctx.trace_ctx().to_traceparent()),
          route: Some(ctx.route_pattern().unwrap_or("<unmatched>")),
          actor_id,
        })
        ctx.set(@orm_plugin.db_key, req_db)
        if ctx.get(@ports.realtime_hub_key) is None {
          ctx.set(
            @ports.realtime_hub_key,
            @repo.SqlLeaseRealtimeHub::new(req_db) as &@ports.RealtimeHub,
          )
        }
      }
      None => ()
    }
    let resolved_blobs : &@ports.BlobStore? = match
      ctx.get(@ports.blob_store_key) {
      Some(b) => Some(b)
      None =>
        match config.blob_store {
          Some(b) => Some(b)
          None => ctx.get_state(@ports.blob_store_key)
        }
    }
    match resolved_blobs {
      Some(b) => ctx.set(@ports.blob_store_key, b)
      None => ()
    }
    None
  })

  let api = build_api_subapp(
    runtime_name=config.runtime_name,
    csrf_secret=config.csrf_secret,
    csrf_cookie=c_cookie,
    secure_cookies=config.secure_cookies,
    clock=config.clock,
  )
  app = app.mount("/api/v1", api)
  let openapi_json = app.openapi_document(api_info()).to_json().stringify()

  if config.expose_docs {
    let docs_html = @ciallo.scalar_html(
      title="FlowBoard API Docs",
      spec_url="/openapi.json",
    )
    ignore(
      app.get(
        "/openapi.json",
        _ctx => {
          let headers = @http.Headers::Headers()
          headers.set("content-type", "application/json; charset=utf-8")
          @http.Response::Response(
            status=200,
            headers~,
            body=@http.Body::Bytes(@utf8.encode(openapi_json)),
          )
        },
        options=@ciallo.RouteOptions::RouteOptions(hide_from_openapi=true),
      ),
    )
    ignore(
      app.get(
        "/docs",
        _ctx => {
          let headers = @http.Headers::Headers()
          headers.set("content-type", "text/html; charset=utf-8")
          @http.Response::Response(
            status=200,
            headers~,
            body=@http.Body::Bytes(@utf8.encode(docs_html)),
          )
        },
        options=@ciallo.RouteOptions::RouteOptions(hide_from_openapi=true),
      ),
    )
  }

  // SsrBundle MUST be mounted LAST so App::fallback snapshots all security & session hooks.
  app.use_bundle(
    @ssr.SsrBundle::SsrBundle(
      engine=ssr_engine,
      assets?,
      kv~,
      options=@ssr.SsrOptions::SsrOptions(
        api_prefixes=["/api", "/healthz", "/readyz", "/metrics"],
        route_rules=[
          @ssr.SsrRouteRule::dynamic("/"),
          @ssr.SsrRouteRule::dynamic("/login"),
          @ssr.SsrRouteRule::dynamic("/register"),
          @ssr.SsrRouteRule::dynamic("/invite/*"),
          @ssr.SsrRouteRule::dynamic("/app/*"),
        ],
      ),
    ),
  )
}
