///|
#external
pub type JsR2Bucket

///|
#external
priv type JsR2GetResult

///|
extern "js" fn js_r2_put(
  bucket : JsR2Bucket,
  key : String,
  content_type : String,
  data : Bytes,
) -> @js_async.Promise[Unit] =
  #| async (bucket, key, contentType, data) => {
  #|   await bucket.put(key, data, { httpMetadata: { contentType } });
  #| }

///|
extern "js" fn js_r2_get(
  bucket : JsR2Bucket,
  key : String,
) -> @js_async.Promise[JsR2GetResult] =
  #| async (bucket, key) => {
  #|   const obj = await bucket.get(key);
  #|   if (!obj) return { found: false, contentType: "", data: new Uint8Array(0) };
  #|   const buf = await obj.arrayBuffer();
  #|   return {
  #|     found: true,
  #|     contentType: obj.httpMetadata?.contentType || "application/octet-stream",
  #|     data: new Uint8Array(buf),
  #|   };
  #| }

///|
extern "js" fn js_r2_get_found(res : JsR2GetResult) -> Bool =
  #| (res) => Boolean(res && res.found)

///|
extern "js" fn js_r2_get_content_type(res : JsR2GetResult) -> String =
  #| (res) => String(res?.contentType || "application/octet-stream")

///|
extern "js" fn js_r2_get_data(res : JsR2GetResult) -> Bytes =
  #| (res) => res?.data instanceof Uint8Array ? res.data : new Uint8Array(0)

///|
extern "js" fn js_r2_delete(
  bucket : JsR2Bucket,
  key : String,
) -> @js_async.Promise[Unit] =
  #| async (bucket, key) => {
  #|   await bucket.delete(key);
  #| }

///|
pub struct R2BlobStore {
  bucket : JsR2Bucket
}

///|
pub fn R2BlobStore::R2BlobStore(bucket : JsR2Bucket) -> R2BlobStore {
  { bucket, }
}

///|
pub impl @ports.BlobStore for R2BlobStore with fn put(
  self,
  key~ : String,
  content_type~ : String,
  data~ : Bytes,
) -> Unit raise @ports.BlobError {
  if key.is_empty() || key.contains("..") {
    raise @ports.BlobError::InvalidKey(key)
  }
  js_r2_put(self.bucket, key, content_type, data).wait() catch {
    err => raise @ports.BlobError::StorageFailure("\{err}")
  }
}

///|
pub impl @ports.BlobStore for R2BlobStore with fn get(self, key~ : String) -> @ports.BlobObject? raise @ports.BlobError {
  if key.is_empty() || key.contains("..") {
    raise @ports.BlobError::InvalidKey(key)
  }
  let res = js_r2_get(self.bucket, key).wait() catch {
    err => raise @ports.BlobError::StorageFailure("\{err}")
  }
  if !js_r2_get_found(res) {
    return None
  }
  Some({ content_type: js_r2_get_content_type(res), data: js_r2_get_data(res), })
}

///|
pub impl @ports.BlobStore for R2BlobStore with fn delete(self, key~ : String) -> Unit raise @ports.BlobError {
  if key.is_empty() || key.contains("..") {
    raise @ports.BlobError::InvalidKey(key)
  }
  js_r2_delete(self.bucket, key).wait() catch {
    err => raise @ports.BlobError::StorageFailure("\{err}")
  }
}
