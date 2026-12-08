///|
extern "js" fn js_env_has_db(env : @ciallo_js.JsEnv) -> Bool =
  #| (env) => Boolean(env && env.DB)

///|
extern "js" fn js_env_get_db(env : @ciallo_js.JsEnv) -> @driver_d1.D1Database =
  #| (env) => env.DB

///|
extern "js" fn js_env_has_blobs(env : @ciallo_js.JsEnv) -> Bool =
  #| (env) => Boolean(env && env.BLOBS)

///|
extern "js" fn js_env_get_blobs(env : @ciallo_js.JsEnv) -> JsR2Bucket =
  #| (env) => env.BLOBS

///|
extern "js" fn js_env_get_str(env : @ciallo_js.JsEnv, key : String) -> String =
  #| (env, key) => (env && typeof env[key] === "string") ? env[key] : ""

///|
fn map_cf_env(js_env : @ciallo_js.JsEnv) -> @ciallo.Env {
  let mut builder = @ciallo.EnvBuilder::EnvBuilder()
  let fb_env = js_env_get_str(js_env, "FLOWBOARD_ENV")
  if !fb_env.is_empty() {
    builder = builder.set_var("FLOWBOARD_ENV", fb_env)
  }
  if js_env_has_db(js_env) {
    let d1 = @driver_d1.D1Driver::D1Driver(js_env_get_db(js_env))
    let req_db = @orm_query.Db::Db(d1 as &@driver.SqlDriver)
    builder = builder.bind(@orm_plugin.db_key, req_db)
  }
  if js_env_has_blobs(js_env) {
    let r2 = R2BlobStore::R2BlobStore(js_env_get_blobs(js_env))
    builder = builder.bind(@ports.blob_store_key, r2 as &@ports.BlobStore)
  }
  builder.build()
}
