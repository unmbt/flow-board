///|
#derive(Eq, @debug.Debug)
pub(all) struct AuthActor {
  user_id : String
  email : String
  display_name : String
}

///|
pub let actor_key : @runtime.ContextKey[AuthActor] = @runtime.ContextKey::new(
  "flowboard.actor",
  missing_status=401,
  missing_detail="Authentication required",
)

///|
#non_exhaustive
#derive(Eq, @debug.Debug)
pub(all) suberror BlobError {
  InvalidKey(String)
  TooLarge(Int64)
  UnsupportedMime(String)
  StorageFailure(String)
}

///|
pub(all) struct BlobObject {
  content_type : String
  data : Bytes
}

///|
pub(open) trait BlobStore {
  async fn put(Self, key~ : String, content_type~ : String, data~ : Bytes) -> Unit raise BlobError
  async fn get(Self, key~ : String) -> BlobObject? raise BlobError
  async fn delete(Self, key~ : String) -> Unit raise BlobError
}

///|
pub let blob_store_key : @runtime.ContextKey[&BlobStore] = @runtime.ContextKey::new(
  "flowboard.blob_store",
  missing_status=503,
  missing_detail="当前部署未启用附件存储（未配置 R2/BlobStore）",
)

///|
pub struct MemoryBlobStore {
  priv items : Map[String, BlobObject]
}

///|
pub fn MemoryBlobStore::MemoryBlobStore() -> MemoryBlobStore {
  { items: Map([]), }
}

///|
pub impl BlobStore for MemoryBlobStore with fn put(
  self,
  key~ : String,
  content_type~ : String,
  data~ : Bytes,
) -> Unit raise BlobError {
  if key.is_empty() || key.contains("..") {
    raise BlobError::InvalidKey(key)
  }
  self.items[key] = { content_type, data, }
}

///|
pub impl BlobStore for MemoryBlobStore with fn get(self, key~ : String) -> BlobObject? raise BlobError {
  if key.is_empty() || key.contains("..") {
    raise BlobError::InvalidKey(key)
  }
  self.items.get(key)
}

///|
pub impl BlobStore for MemoryBlobStore with fn delete(self, key~ : String) -> Unit raise BlobError {
  self.items.remove(key)
}

///|
#derive(Eq, @debug.Debug)
pub(all) struct PresenceMember {
  user_id : String
  display_name : String
  avatar_color : String
  active_task_id : String?
  expires_at_ms : Int64
}

///|
#derive(Eq, @debug.Debug)
pub(all) struct EditLockInfo {
  task_id : String
  field_name : String
  holder_user_id : String
  holder_name : String
  lease_token : String
  expires_at_ms : Int64
}

///|
#non_exhaustive
#derive(Eq, @debug.Debug)
pub(all) enum EditLockOutcome {
  Acquired(EditLockInfo)
  HeldByOther(EditLockInfo)
}

///|
pub(open) trait RealtimeHub {
  async fn heartbeat(
    Self,
    project_id~ : String,
    user_id~ : String,
    active_task_id~ : String?,
    now_ms~ : Int64,
  ) -> Array[PresenceMember]
  async fn acquire_edit_lock(
    Self,
    task_id~ : String,
    field_name~ : String,
    user_id~ : String,
    lease_token~ : String,
    now_ms~ : Int64,
  ) -> EditLockOutcome
  async fn renew_edit_lock(
    Self,
    task_id~ : String,
    field_name~ : String,
    user_id~ : String,
    lease_token~ : String,
    now_ms~ : Int64,
  ) -> Bool
  async fn release_edit_lock(
    Self,
    task_id~ : String,
    field_name~ : String,
    user_id~ : String,
    lease_token~ : String,
  ) -> Unit
  async fn get_edit_lock(
    Self,
    task_id~ : String,
    field_name~ : String,
    now_ms~ : Int64,
  ) -> EditLockInfo?
}

///|
pub let realtime_hub_key : @runtime.ContextKey[&RealtimeHub] = @runtime.ContextKey::new(
  "flowboard.realtime_hub",
  missing_status=500,
  missing_detail="RealtimeHub provider is not configured",
)
