///|
#export_name("start_js_server")
pub fn start_js_server(
  ssr_entry : @ssr.JsFetchHandler,
  host : String,
  port : Int32,
  db_path : String,
  blob_dir : String,
  assets_dir : String,
  session_secret : String,
  csrf_secret : String,
  secure_cookies : Bool,
) -> @js_async.Promise[@ciallo_js.JsHttpServer] {
  @js_async.Promise::from_async(() => {
    if db_path != ":memory:" {
      js_fs_mkdir_parent(db_path).wait()
    }
    let sqlite_cfg = if db_path == ":memory:" {
      @driver_sqlite.SqliteConfig::in_memory()
    } else {
      @driver_sqlite.SqliteConfig::SqliteConfig(
        path=db_path,
        wal_mode=true,
        foreign_keys=true,
        busy_timeout_ms=5000,
        reader_pool_size=2,
      )
    }
    let sqlite = @driver_sqlite.SqliteDriver::open(sqlite_cfg)
    let _ = @migrate.apply_migrations(
      sqlite as &@driver.SqlDriver,
      @repo.flowboard_migrations(),
    )
    let db = @orm_query.Db::Db(sqlite as &@driver.SqlDriver)
    ignore(@app.run_maintenance_tick(db))

    let blobs = JsFsBlobStore::JsFsBlobStore(root_dir=blob_dir)
      as &@ports.BlobStore
    let assets = @static.FsAssetSource::FsAssetSource(root=assets_dir)
      as &@static.AssetSource
    let engine = @ssr.JsNativeModuleEngine::from_esm_handler(ssr_entry)

    let s_bytes = if session_secret.is_empty() {
      b"flowboard-js-session-secret-32by"
    } else {
      @utf8.encode(session_secret)
    }
    let c_bytes = if csrf_secret.is_empty() {
      b"flowboard-js-csrf-secret-key-32b"
    } else {
      @utf8.encode(csrf_secret)
    }

    let app = @app.build_app(
      config=@app.AppConfig::AppConfig(
        runtime_name="js-sqlite",
        session_secret=s_bytes,
        csrf_secret=c_bytes,
        secure_cookies~,
        blob_store=blobs,
        expose_docs=!secure_cookies,
      ),
      db~,
      db_on_close=() => sqlite.close(),
      ssr_engine=engine,
      assets~,
    ) catch {
      err => abort("start_js_server build_app failed: \{@debug.to_string(err)}")
    }

    @ciallo_js.serve(app, host~, port~, on_listen=bound_port => {
      println("FlowBoard JS+SQLite listening on http://\{host}:\{bound_port}")
    })
  })
}
