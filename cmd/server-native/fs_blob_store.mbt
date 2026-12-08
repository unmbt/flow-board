///|
pub struct FsBlobStore {
  root_dir : String
}

///|
pub fn FsBlobStore::FsBlobStore(root_dir~ : String) -> FsBlobStore {
  { root_dir, }
}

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
fn blob_parent_dir(path : String) -> String? {
  let norm = path.replace_all(old="\\", new="/")
  match norm.rev_find("/") {
    Some(idx) if idx > 0 => Some(norm[:idx].to_owned())
    _ => None
  }
}

///|
fn FsBlobStore::blob_path(self : FsBlobStore, key : String) -> String {
  "\{self.root_dir}/\{key}"
}

///|
fn FsBlobStore::ct_path(self : FsBlobStore, key : String) -> String {
  "\{self.root_dir}/\{key}.ct"
}

///|
pub impl @ports.BlobStore for FsBlobStore with fn put(
  self,
  key~ : String,
  content_type~ : String,
  data~ : Bytes,
) -> Unit raise @ports.BlobError {
  validate_blob_key(key)
  let bpath = self.blob_path(key)
  let mkdir_target = match blob_parent_dir(bpath) {
    Some(p) => p
    None => self.root_dir
  }
  @fs.mkdir(mkdir_target, permission=0o755, recursive=true, allow_existing=true) catch {
    err => raise @ports.BlobError::StorageFailure("mkdir failed: \{err}")
  }
  @fs.write_binary(bpath, data[:]) catch {
    err => raise @ports.BlobError::StorageFailure("write blob failed: \{err}")
  }
  @fs.write_text(self.ct_path(key), content_type[:]) catch {
    err =>
      raise @ports.BlobError::StorageFailure(
        "write content_type failed: \{err}",
      )
  }
}

///|
pub impl @ports.BlobStore for FsBlobStore with fn get(self, key~ : String) -> @ports.BlobObject? raise @ports.BlobError {
  validate_blob_key(key)
  let p = self.blob_path(key)
  let exists = @fs.exists(p) catch { _ => false }
  if !exists {
    return None
  }
  let data = @fs.read_binary(p) catch {
    err => raise @ports.BlobError::StorageFailure("read blob failed: \{err}")
  }
  let ctp = self.ct_path(key)
  let ct_exists = @fs.exists(ctp) catch { _ => false }
  let content_type = if ct_exists {
    let raw = @fs.read_binary(ctp) catch { _ => b"" }
    if raw.is_empty() {
      "application/octet-stream"
    } else {
      @utf8.decode_lossy(raw)
    }
  } else {
    "application/octet-stream"
  }
  Some({ content_type, data, })
}

///|
pub impl @ports.BlobStore for FsBlobStore with fn delete(self, key~ : String) -> Unit raise @ports.BlobError {
  validate_blob_key(key)
  @fs.remove(self.blob_path(key), allow_missing=true) catch {
    err => raise @ports.BlobError::StorageFailure("remove blob failed: \{err}")
  }
  @fs.remove(self.ct_path(key), allow_missing=true) catch {
    _ => ()
  }
}
