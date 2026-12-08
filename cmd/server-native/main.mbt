///|
fn assert_e2e(cond : Bool, msg : String) -> Unit {
  if !cond {
    abort("FLOWBOARD NATIVE E2E FAILED: \{msg}")
  }
}

///|
fn build_qjs_engine(
  pool_size~ : Int32 = 4,
  min_idle~ : Int32 = 1,
) -> @ssr_qjs.QjsSsrEngine {
  @ssr_qjs.QjsSsrEngine::from_embedded(
    bundle=embedded_qjs_bundle(),
    options=@ssr_qjs.QjsPoolOptions::QjsPoolOptions(
      pool_size~,
      min_idle~,
      max_cpu_slice_ms=1000,
      max_render_wall_ms=10000,
      max_memory_bytes=134_217_728L,
    ),
  )
}

///|
fn parent_dir(path : String) -> String? {
  let norm = path.replace_all(old="\\", new="/")
  match norm.rev_find("/") {
    Some(idx) if idx > 0 => Some(norm[:idx].to_owned())
    _ => None
  }
}

///|
async fn run_e2e() -> Unit {
  let engine = build_qjs_engine(pool_size=2, min_idle=1)
  engine.on_start()
  defer (@async.protect_from_cancel(() => engine.on_stop()) catch { _ => () })

  let sqlite = @driver_sqlite.SqliteDriver::open_memory()
  defer (@async.protect_from_cancel(() => sqlite.close()) catch { _ => () })
  let _ = @migrate.apply_migrations(
    sqlite as &@driver.SqlDriver,
    @repo.flowboard_migrations(),
  )
  let db = @orm_query.Db::Db(sqlite as &@driver.SqlDriver)
  let app = @app.build_app(
    config=@app.AppConfig::AppConfig(
      runtime_name="native-sqlite-e2e",
      blob_store=@ports.MemoryBlobStore::MemoryBlobStore() as &@ports.BlobStore,
    ),
    db~,
    ssr_engine=engine,
    assets=embedded_public_assets(),
  )

  let health_resp = app.fetch(
    @http.Request::Request(meth=@http.Method::Get, url="/api/v1/health"),
  )
  assert_e2e(health_resp.status == 200, "expected 200 on /api/v1/health")
  let health_text = health_resp.body.read_all_text()
  assert_e2e(
    health_text.contains("native-sqlite-e2e"),
    "expected runtime in /api/v1/health",
  )

  let home_resp = app.fetch(
    @http.Request::Request(meth=@http.Method::Get, url="/"),
  )
  assert_e2e(home_resp.status == 200, "expected 200 on / SSR")
  let home_html = home_resp.body.read_all_text()
  assert_e2e(
    home_html.contains("data-app=\"flow-board\""),
    "expected data-app=flow-board in SSR HTML",
  )
  assert_e2e(
    home_html.contains("data-runtime=\"native-sqlite-e2e\""),
    "expected loopback runtime in SSR HTML",
  )
  assert_e2e(
    home_html.contains("FlowBoard"),
    "expected FlowBoard title in SSR HTML",
  )

  println("FLOWBOARD_NATIVE_P0_OK html_bytes=\{home_html.length()}")
}

///|
async fn main {
  @async.pause()
  let args = @env.args()
  let mut is_e2e = false
  let mut port : Int32 = 8080
  let mut db_path = "./data/flowboard.db"
  let mut blob_dir = "./data/blobs"
  let mut dev_proxy = ""

  let mut i = 1
  while i < args.length() {
    if args[i] == "--e2e" {
      is_e2e = true
    } else if args[i] == "--port" && i + 1 < args.length() {
      port = @string.parse_int(args[i + 1]) catch { _ => 8080 }
      i = i + 1
    } else if args[i] == "--db" && i + 1 < args.length() {
      db_path = args[i + 1]
      i = i + 1
    } else if args[i] == "--blobs" && i + 1 < args.length() {
      blob_dir = args[i + 1]
      i = i + 1
    } else if args[i] == "--dev-proxy" && i + 1 < args.length() {
      dev_proxy = args[i + 1]
      i = i + 1
    }
    i = i + 1
  }

  if is_e2e {
    run_e2e() catch {
      err => abort("FLOWBOARD NATIVE E2E Error: \{err}")
    }
    return
  }

  if db_path != ":memory:" {
    match parent_dir(db_path) {
      Some(dir) =>
        @fs.mkdir(dir, permission=0o755, recursive=true, allow_existing=true) catch {
          _ => ()
        }
      None => ()
    }
  }

  let sqlite_cfg = if db_path == ":memory:" {
    @driver_sqlite.SqliteConfig::in_memory()
  } else {
    @driver_sqlite.SqliteConfig::SqliteConfig(
      path=db_path,
      wal_mode=true,
      foreign_keys=true,
      busy_timeout_ms=5000,
      reader_pool_size=4,
    )
  }
  let sqlite = @driver_sqlite.SqliteDriver::open(sqlite_cfg)
  let _ = @migrate.apply_migrations(
    sqlite as &@driver.SqlDriver,
    @repo.flowboard_migrations(),
  )
  let db = @orm_query.Db::Db(sqlite as &@driver.SqlDriver)
  ignore(@app.run_maintenance_tick(db))
  let blobs = FsBlobStore::FsBlobStore(root_dir=blob_dir) as &@ports.BlobStore

  let app = if dev_proxy.is_empty() {
    let engine = build_qjs_engine()
    let built = try! @app.build_app(
      config=@app.AppConfig::AppConfig(
        runtime_name="native-sqlite",
        blob_store=blobs,
      ),
      db~,
      db_on_close=() => sqlite.close(),
      ssr_engine=engine,
      assets=embedded_public_assets(),
    )
    ignore(try! built.register_lifecycle(engine))
    built
  } else {
    let proxy = @ssr.DevProxyEngine::DevProxyEngine(
      upstream_origin=dev_proxy,
      client=@ciallo_native.native_http_client(),
    )
    try! @app.build_app(
      config=@app.AppConfig::AppConfig(
        runtime_name="native-sqlite-dev",
        blob_store=blobs,
      ),
      db~,
      db_on_close=() => sqlite.close(),
      ssr_engine=proxy,
    )
  }

  @ciallo_native.serve(
    app,
    options=@ciallo_native.NativeServerOptions::NativeServerOptions(port~),
    on_listen=bound_port => {
      println(
        "FlowBoard Native+SQLite listening on http://127.0.0.1:\{bound_port}",
      )
    },
  )
}
