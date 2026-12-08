-- 9. 附件元数据（二进制内容经 BlobStore 存于本地磁盘或 R2）
CREATE TABLE attachments (
  id TEXT PRIMARY KEY,
  project_id TEXT NOT NULL REFERENCES projects(id) ON DELETE CASCADE,
  task_id TEXT NOT NULL REFERENCES tasks(id) ON DELETE CASCADE,
  comment_id TEXT,
  uploader_id TEXT NOT NULL REFERENCES users(id),
  file_name TEXT NOT NULL,
  content_type TEXT NOT NULL,
  size_bytes INTEGER NOT NULL,
  storage_key TEXT NOT NULL UNIQUE,
  created_at INTEGER NOT NULL
);
CREATE INDEX idx_attachments_task ON attachments(task_id, created_at ASC);

-- 10. 评论表
CREATE TABLE comments (
  id TEXT PRIMARY KEY,
  task_id TEXT NOT NULL REFERENCES tasks(id) ON DELETE CASCADE,
  author_id TEXT NOT NULL REFERENCES users(id),
  body_md TEXT NOT NULL,
  mentions_json TEXT NOT NULL DEFAULT '[]',
  created_at INTEGER NOT NULL,
  updated_at INTEGER NOT NULL
);
CREATE INDEX idx_comments_task ON comments(task_id, created_at ASC);

-- 11. 不可篡改状态流转与操作动态
CREATE TABLE activity_logs (
  id TEXT PRIMARY KEY,
  project_id TEXT NOT NULL REFERENCES projects(id) ON DELETE CASCADE,
  task_id TEXT REFERENCES tasks(id) ON DELETE CASCADE,
  actor_id TEXT NOT NULL REFERENCES users(id),
  action TEXT NOT NULL,
  payload_json TEXT NOT NULL DEFAULT '{}',
  created_at INTEGER NOT NULL
);
CREATE INDEX idx_activity_task ON activity_logs(task_id, created_at ASC);
CREATE INDEX idx_activity_project ON activity_logs(project_id, created_at DESC);

-- 12. 成员邀请与审批（支持邮箱定向邀请 & 分享链接）
CREATE TABLE project_invites (
  id TEXT PRIMARY KEY,
  project_id TEXT NOT NULL REFERENCES projects(id) ON DELETE CASCADE,
  inviter_id TEXT NOT NULL REFERENCES users(id),
  kind TEXT NOT NULL CHECK (kind IN ('email', 'link')),
  target_email TEXT,
  token TEXT NOT NULL UNIQUE,
  preset_role TEXT NOT NULL CHECK (preset_role IN ('admin', 'member', 'viewer')),
  requires_approval INTEGER NOT NULL DEFAULT 0,
  expires_at INTEGER NOT NULL,
  revoked_at INTEGER,
  created_at INTEGER NOT NULL
);
CREATE INDEX idx_invites_project ON project_invites(project_id) WHERE revoked_at IS NULL;

CREATE TABLE project_join_requests (
  id TEXT PRIMARY KEY,
  project_id TEXT NOT NULL REFERENCES projects(id) ON DELETE CASCADE,
  invite_id TEXT NOT NULL REFERENCES project_invites(id) ON DELETE CASCADE,
  user_id TEXT NOT NULL REFERENCES users(id) ON DELETE CASCADE,
  status TEXT NOT NULL CHECK (status IN ('pending', 'approved', 'rejected')),
  reviewed_by TEXT REFERENCES users(id),
  created_at INTEGER NOT NULL,
  reviewed_at INTEGER,
  UNIQUE (project_id, user_id, status)
);

-- 13. 低噪音通知收件箱（仅 4 类克制事件）
CREATE TABLE notifications (
  id TEXT PRIMARY KEY,
  user_id TEXT NOT NULL REFERENCES users(id) ON DELETE CASCADE,
  project_id TEXT REFERENCES projects(id) ON DELETE CASCADE,
  task_id TEXT REFERENCES tasks(id) ON DELETE CASCADE,
  actor_id TEXT REFERENCES users(id),
  kind TEXT NOT NULL CHECK (kind IN ('assigned', 'mentioned', 'due_soon', 'reopened')),
  title TEXT NOT NULL,
  body TEXT NOT NULL DEFAULT '',
  read_at INTEGER,
  created_at INTEGER NOT NULL
);
CREATE INDEX idx_notifications_user_unread ON notifications(user_id, read_at, created_at DESC);

-- 14. 全局瞬时搜索 FTS5 索引（由 Service 层在写事务内同步维护）
CREATE VIRTUAL TABLE task_search_fts USING fts5(
  task_id UNINDEXED,
  project_id UNINDEXED,
  title,
  description_text,
  subtasks_text,
  comments_text,
  tokenize = 'unicode61'
);
