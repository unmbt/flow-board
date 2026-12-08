///|
#external
priv type JsFsGetBox

///|
extern "js" fn js_fs_mkdir_parent(path : String) -> @js_async.Promise[Unit] =
  #| async (filePath) => {
  #|   const fsp = await import("node:fs/promises");
  #|   const path = await import("node:path");
  #|   const parent = path.dirname(filePath);
  #|   if (parent && parent !== ".") {
  #|     await fsp.mkdir(parent, { recursive: true });
  #|   }
  #| }

///|
extern "js" fn js_fs_put(
  root_dir : String,
  key : String,
  content_type : String,
  data : Bytes,
) -> @js_async.Promise[Unit] =
  #| async (rootDir, key, contentType, data) => {
  #|   const fsp = await import("node:fs/promises");
  #|   const path = await import("node:path");
  #|   const full = path.resolve(rootDir, key);
  #|   const base = path.resolve(rootDir);
  #|   if (full !== base && !full.startsWith(base + path.sep)) {
  #|     throw new Error("blob path escapes rootDir");
  #|   }
  #|   await fsp.mkdir(path.dirname(full), { recursive: true });
  #|   await fsp.writeFile(full, data);
  #|   await fsp.writeFile(full + ".ct", contentType, "utf8");
  #| }

///|
extern "js" fn js_fs_get(
  root_dir : String,
  key : String,
) -> @js_async.Promise[JsFsGetBox] =
  #| async (rootDir, key) => {
  #|   const fsp = await import("node:fs/promises");
  #|   const path = await import("node:path");
  #|   const full = path.resolve(rootDir, key);
  #|   const base = path.resolve(rootDir);
  #|   if (full !== base && !full.startsWith(base + path.sep)) {
  #|     throw new Error("blob path escapes rootDir");
  #|   }
  #|   try {
  #|     const data = await fsp.readFile(full);
  #|     let contentType = "application/octet-stream";
  #|     try {
  #|       const ct = (await fsp.readFile(full + ".ct", "utf8")).trim();
  #|       if (ct) contentType = ct;
  #|     } catch (_) {}
  #|     return { found: true, contentType, data: new Uint8Array(data.buffer, data.byteOffset, data.byteLength) };
  #|   } catch (e) {
  #|     if (e && e.code === "ENOENT") {
  #|       return { found: false, contentType: "", data: new Uint8Array(0) };
  #|     }
  #|     throw e;
  #|   }
  #| }

///|
extern "js" fn js_fs_get_found(box : JsFsGetBox) -> Bool =
  #| (b) => Boolean(b && b.found)

///|
extern "js" fn js_fs_get_ct(box : JsFsGetBox) -> String =
  #| (b) => String(b?.contentType || "application/octet-stream")

///|
extern "js" fn js_fs_get_data(box : JsFsGetBox) -> Bytes =
  #| (b) => b?.data instanceof Uint8Array ? b.data : new Uint8Array(0)

///|
extern "js" fn js_fs_delete(
  root_dir : String,
  key : String,
) -> @js_async.Promise[Unit] =
  #| async (rootDir, key) => {
  #|   const fsp = await import("node:fs/promises");
  #|   const path = await import("node:path");
  #|   const full = path.resolve(rootDir, key);
  #|   const base = path.resolve(rootDir);
  #|   if (full !== base && !full.startsWith(base + path.sep)) {
  #|     return;
  #|   }
  #|   await fsp.rm(full, { force: true });
  #|   await fsp.rm(full + ".ct", { force: true });
  #| }

///|
fn validate_blob_key(key : String) -> Unit raise @ports.BlobError {
  if key.is_empty() ||
    key.contains("..") ||
    key.contains("\\") ||
    key.contains(":") ||
    key.has_prefix("/") {
    raise @ports.BlobError::InvalidKey(key)
  }
}

///|
pub struct JsFsBlobStore {
  root_dir : String
}

///|
pub fn JsFsBlobStore::JsFsBlobStore(root_dir~ : String) -> JsFsBlobStore {
  { root_dir, }
}

///|
pub impl @ports.BlobStore for JsFsBlobStore with fn put(
  self,
  key~ : String,
  content_type~ : String,
  data~ : Bytes,
) -> Unit raise @ports.BlobError {
  validate_blob_key(key)
  js_fs_put(self.root_dir, key, content_type, data).wait() catch {
    err => raise @ports.BlobError::StorageFailure("js_fs_put failed: \{err}")
  }
}

///|
pub impl @ports.BlobStore for JsFsBlobStore with fn get(self, key~ : String) -> @ports.BlobObject? raise @ports.BlobError {
  validate_blob_key(key)
  let res = js_fs_get(self.root_dir, key).wait() catch {
    err => raise @ports.BlobError::StorageFailure("js_fs_get failed: \{err}")
  }
  if !js_fs_get_found(res) {
    None
  } else {
    Some({ content_type: js_fs_get_ct(res), data: js_fs_get_data(res), })
  }
}

///|
pub impl @ports.BlobStore for JsFsBlobStore with fn delete(self, key~ : String) -> Unit raise @ports.BlobError {
  validate_blob_key(key)
  js_fs_delete(self.root_dir, key).wait() catch {
    err => raise @ports.BlobError::StorageFailure("js_fs_delete failed: \{err}")
  }
}
