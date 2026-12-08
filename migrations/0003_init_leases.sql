-- 15. 项目在场心跳租约（TTL 30s，前端活跃页每 12s 心跳续租）
CREATE TABLE presence_leases (
  project_id TEXT NOT NULL REFERENCES projects(id) ON DELETE CASCADE,
  user_id TEXT NOT NULL REFERENCES users(id) ON DELETE CASCADE,
  active_task_id TEXT,
  expires_at INTEGER NOT NULL,
  updated_at INTEGER NOT NULL,
  PRIMARY KEY (project_id, user_id)
);
CREATE INDEX idx_presence_project_exp ON presence_leases(project_id, expires_at);

-- 16. 任务描述字段编辑锁（TTL 45s，前端聚焦编辑框抢占、每 15s 续租、失焦立即释放）
CREATE TABLE edit_locks (
  task_id TEXT NOT NULL REFERENCES tasks(id) ON DELETE CASCADE,
  field_name TEXT NOT NULL DEFAULT 'description',
  holder_user_id TEXT NOT NULL REFERENCES users(id) ON DELETE CASCADE,
  lease_token TEXT NOT NULL,
  expires_at INTEGER NOT NULL,
  updated_at INTEGER NOT NULL,
  PRIMARY KEY (task_id, field_name)
);
CREATE INDEX idx_edit_locks_exp ON edit_locks(expires_at);
