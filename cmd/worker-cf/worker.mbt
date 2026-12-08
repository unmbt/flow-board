///|
#export_name("create_fetch")
pub fn create_cf_fetch(
  ssr_entry : @ssr.JsFetchHandler,
  secure_cookies : Bool,
  session_secret : String,
  csrf_secret : String,
) -> (@ciallo_js.JsRequest, @ciallo_js.JsEnv, @ciallo_js.JsExecutionContext) -> @js_async.Promise[
  @ciallo_js.JsResponse,
] {
  let engine = @ssr.JsNativeModuleEngine::from_esm_handler(ssr_entry)
  let s_bytes = if session_secret.is_empty() {
    b"flowboard-cf-session-secret-32by"
  } else {
    @utf8.encode(session_secret)
  }
  let c_bytes = if csrf_secret.is_empty() {
    b"flowboard-cf-csrf-secret-key-32b"
  } else {
    @utf8.encode(csrf_secret)
  }
  let app = @app.build_app(
    config=@app.AppConfig::AppConfig(
      runtime_name="cloudflare-d1",
      session_secret=s_bytes,
      csrf_secret=c_bytes,
      secure_cookies~,
      trust_proxy=true,
      enable_compress=false,
      expose_docs=!secure_cookies,
    ),
    ssr_engine=engine,
  ) catch {
    err => abort("create_cf_fetch build_app failed: \{@debug.to_string(err)}")
  }
  @ciallo_js.to_fetch_handler(app, env_mapper=map_cf_env, trust_proxy=true)
}

///|
#export_name("create_scheduled")
pub fn create_cf_scheduled() -> (
  @ciallo_js.JsScheduledController,
  @ciallo_js.JsEnv,
  @ciallo_js.JsExecutionContext,
) -> @js_async.Promise[Unit] {
  @ciallo_js.to_scheduled_handler(
    (_trigger, env, _exec_ctx) => {
      ignore(env.get_var("FLOWBOARD_ENV"))
      match env.get_binding(@orm_plugin.db_key) {
        Some(db) => ignore(@app.run_maintenance_tick(db))
        None => ()
      }
    },
    env_mapper=map_cf_env,
  )
}
