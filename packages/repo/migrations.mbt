///|
pub fn migration_0001_sql() -> String {
  let sql =
    #|CREATE TABLE users (
    #|  id TEXT PRIMARY KEY,
    #|  email TEXT NOT NULL UNIQUE,
    #|  password_hash TEXT NOT NULL,
    #|  display_name TEXT NOT NULL,
    #|  avatar_color TEXT NOT NULL DEFAULT '#3B82F6',
    #|  avatar_blob_key TEXT,
    #|  timezone TEXT NOT NULL DEFAULT 'Asia/Shanghai',
    #|  created_at INTEGER NOT NULL,
    #|  updated_at INTEGER NOT NULL
    #|);
    #|
    #|CREATE TABLE projects (
    #|  id TEXT PRIMARY KEY,
    #|  kind TEXT NOT NULL CHECK (kind IN ('inbox', 'private', 'shared')),
    #|  name TEXT NOT NULL,
    #|  color TEXT NOT NULL DEFAULT '#6366F1',
    #|  announcement TEXT NOT NULL DEFAULT '',
    #|  default_view TEXT NOT NULL DEFAULT 'board' CHECK (default_view IN ('list', 'board')),
    #|  viewer_can_comment INTEGER NOT NULL DEFAULT 1,
    #|  owner_id TEXT NOT NULL REFERENCES users(id),
    #|  archived_at INTEGER,
    #|  deleted_at INTEGER,
    #|  deleted_by TEXT REFERENCES users(id),
    #|  created_at INTEGER NOT NULL,
    #|  updated_at INTEGER NOT NULL
    #|);
    #|CREATE INDEX idx_projects_owner_kind ON projects(owner_id, kind) WHERE deleted_at IS NULL;
    #|CREATE INDEX idx_projects_deleted ON projects(deleted_at) WHERE deleted_at IS NOT NULL;
    #|
    #|CREATE TABLE project_members (
    #|  project_id TEXT NOT NULL REFERENCES projects(id) ON DELETE CASCADE,
    #|  user_id TEXT NOT NULL REFERENCES users(id) ON DELETE CASCADE,
    #|  role TEXT NOT NULL CHECK (role IN ('owner', 'admin', 'member', 'viewer')),
    #|  is_starred INTEGER NOT NULL DEFAULT 0,
    #|  is_pinned INTEGER NOT NULL DEFAULT 0,
    #|  sidebar_position TEXT NOT NULL DEFAULT 'n',
    #|  joined_at INTEGER NOT NULL,
    #|  PRIMARY KEY (project_id, user_id)
    #|);
    #|CREATE INDEX idx_project_members_user ON project_members(user_id, is_pinned DESC, sidebar_position ASC);
    #|
    #|CREATE TABLE columns (
    #|  id TEXT PRIMARY KEY,
    #|  project_id TEXT NOT NULL REFERENCES projects(id) ON DELETE CASCADE,
    #|  name TEXT NOT NULL,
    #|  color TEXT NOT NULL DEFAULT '#94A3B8',
    #|  position TEXT NOT NULL,
    #|  wip_limit INTEGER,
    #|  is_done_column INTEGER NOT NULL DEFAULT 0,
    #|  created_at INTEGER NOT NULL,
    #|  updated_at INTEGER NOT NULL
    #|);
    #|CREATE INDEX idx_columns_project_pos ON columns(project_id, position ASC);
    #|
    #|CREATE TABLE tasks (
    #|  id TEXT PRIMARY KEY,
    #|  project_id TEXT NOT NULL REFERENCES projects(id) ON DELETE CASCADE,
    #|  column_id TEXT NOT NULL REFERENCES columns(id),
    #|  prev_column_id TEXT,
    #|  title TEXT NOT NULL,
    #|  description_md TEXT NOT NULL DEFAULT '',
    #|  priority INTEGER NOT NULL DEFAULT 3 CHECK (priority BETWEEN 1 AND 4),
    #|  due_at INTEGER,
    #|  remind_at INTEGER,
    #|  remind_sent_at INTEGER,
    #|  planned_today_date TEXT,
    #|  completed_at INTEGER,
    #|  position TEXT NOT NULL,
    #|  creator_id TEXT NOT NULL REFERENCES users(id),
    #|  version INTEGER NOT NULL DEFAULT 1,
    #|  archived_at INTEGER,
    #|  deleted_at INTEGER,
    #|  deleted_by TEXT REFERENCES users(id),
    #|  created_at INTEGER NOT NULL,
    #|  updated_at INTEGER NOT NULL
    #|);
    #|CREATE INDEX idx_tasks_board ON tasks(project_id, column_id, position ASC)
    #|  WHERE deleted_at IS NULL AND archived_at IS NULL;
    #|CREATE INDEX idx_tasks_due ON tasks(due_at)
    #|  WHERE deleted_at IS NULL AND archived_at IS NULL AND completed_at IS NULL;
    #|CREATE INDEX idx_tasks_planned_today ON tasks(planned_today_date)
    #|  WHERE deleted_at IS NULL AND archived_at IS NULL AND completed_at IS NULL AND planned_today_date IS NOT NULL;
    #|CREATE INDEX idx_tasks_creator ON tasks(creator_id, created_at DESC) WHERE deleted_at IS NULL;
    #|CREATE INDEX idx_tasks_trash ON tasks(project_id, deleted_at DESC) WHERE deleted_at IS NOT NULL;
    #|
    #|CREATE TABLE task_assignees (
    #|  task_id TEXT NOT NULL REFERENCES tasks(id) ON DELETE CASCADE,
    #|  user_id TEXT NOT NULL REFERENCES users(id) ON DELETE CASCADE,
    #|  is_primary INTEGER NOT NULL DEFAULT 0,
    #|  assigned_at INTEGER NOT NULL,
    #|  PRIMARY KEY (task_id, user_id)
    #|);
    #|CREATE INDEX idx_task_assignees_user ON task_assignees(user_id, task_id);
    #|
    #|CREATE TABLE subtasks (
    #|  id TEXT PRIMARY KEY,
    #|  task_id TEXT NOT NULL REFERENCES tasks(id) ON DELETE CASCADE,
    #|  title TEXT NOT NULL,
    #|  is_done INTEGER NOT NULL DEFAULT 0,
    #|  position TEXT NOT NULL,
    #|  created_at INTEGER NOT NULL,
    #|  updated_at INTEGER NOT NULL
    #|);
    #|CREATE INDEX idx_subtasks_task_pos ON subtasks(task_id, position ASC);
    #|
    #|CREATE TABLE tags (
    #|  id TEXT PRIMARY KEY,
    #|  project_id TEXT NOT NULL REFERENCES projects(id) ON DELETE CASCADE,
    #|  name TEXT NOT NULL,
    #|  color TEXT NOT NULL DEFAULT '#10B981',
    #|  created_at INTEGER NOT NULL,
    #|  UNIQUE (project_id, name)
    #|);
    #|
    #|CREATE TABLE task_tags (
    #|  task_id TEXT NOT NULL REFERENCES tasks(id) ON DELETE CASCADE,
    #|  tag_id TEXT NOT NULL REFERENCES tags(id) ON DELETE CASCADE,
    #|  PRIMARY KEY (task_id, tag_id)
    #|);
    #|CREATE INDEX idx_task_tags_tag ON task_tags(tag_id, task_id);
  sql
}

///|
pub fn migration_0002_sql() -> String {
  let sql =
    #|CREATE TABLE attachments (
    #|  id TEXT PRIMARY KEY,
    #|  project_id TEXT NOT NULL REFERENCES projects(id) ON DELETE CASCADE,
    #|  task_id TEXT NOT NULL REFERENCES tasks(id) ON DELETE CASCADE,
    #|  comment_id TEXT,
    #|  uploader_id TEXT NOT NULL REFERENCES users(id),
    #|  file_name TEXT NOT NULL,
    #|  content_type TEXT NOT NULL,
    #|  size_bytes INTEGER NOT NULL,
    #|  storage_key TEXT NOT NULL UNIQUE,
    #|  created_at INTEGER NOT NULL
    #|);
    #|CREATE INDEX idx_attachments_task ON attachments(task_id, created_at ASC);
    #|
    #|CREATE TABLE comments (
    #|  id TEXT PRIMARY KEY,
    #|  task_id TEXT NOT NULL REFERENCES tasks(id) ON DELETE CASCADE,
    #|  author_id TEXT NOT NULL REFERENCES users(id),
    #|  body_md TEXT NOT NULL,
    #|  mentions_json TEXT NOT NULL DEFAULT '[]',
    #|  created_at INTEGER NOT NULL,
    #|  updated_at INTEGER NOT NULL
    #|);
    #|CREATE INDEX idx_comments_task ON comments(task_id, created_at ASC);
    #|
    #|CREATE TABLE activity_logs (
    #|  id TEXT PRIMARY KEY,
    #|  project_id TEXT NOT NULL REFERENCES projects(id) ON DELETE CASCADE,
    #|  task_id TEXT REFERENCES tasks(id) ON DELETE CASCADE,
    #|  actor_id TEXT NOT NULL REFERENCES users(id),
    #|  action TEXT NOT NULL,
    #|  payload_json TEXT NOT NULL DEFAULT '{}',
    #|  created_at INTEGER NOT NULL
    #|);
    #|CREATE INDEX idx_activity_task ON activity_logs(task_id, created_at ASC);
    #|CREATE INDEX idx_activity_project ON activity_logs(project_id, created_at DESC);
    #|
    #|CREATE TABLE project_invites (
    #|  id TEXT PRIMARY KEY,
    #|  project_id TEXT NOT NULL REFERENCES projects(id) ON DELETE CASCADE,
    #|  inviter_id TEXT NOT NULL REFERENCES users(id),
    #|  kind TEXT NOT NULL CHECK (kind IN ('email', 'link')),
    #|  target_email TEXT,
    #|  token TEXT NOT NULL UNIQUE,
    #|  preset_role TEXT NOT NULL CHECK (preset_role IN ('admin', 'member', 'viewer')),
    #|  requires_approval INTEGER NOT NULL DEFAULT 0,
    #|  expires_at INTEGER NOT NULL,
    #|  revoked_at INTEGER,
    #|  created_at INTEGER NOT NULL
    #|);
    #|CREATE INDEX idx_invites_project ON project_invites(project_id) WHERE revoked_at IS NULL;
    #|
    #|CREATE TABLE project_join_requests (
    #|  id TEXT PRIMARY KEY,
    #|  project_id TEXT NOT NULL REFERENCES projects(id) ON DELETE CASCADE,
    #|  invite_id TEXT NOT NULL REFERENCES project_invites(id) ON DELETE CASCADE,
    #|  user_id TEXT NOT NULL REFERENCES users(id) ON DELETE CASCADE,
    #|  status TEXT NOT NULL CHECK (status IN ('pending', 'approved', 'rejected')),
    #|  reviewed_by TEXT REFERENCES users(id),
    #|  created_at INTEGER NOT NULL,
    #|  reviewed_at INTEGER,
    #|  UNIQUE (project_id, user_id, status)
    #|);
    #|
    #|CREATE TABLE notifications (
    #|  id TEXT PRIMARY KEY,
    #|  user_id TEXT NOT NULL REFERENCES users(id) ON DELETE CASCADE,
    #|  project_id TEXT REFERENCES projects(id) ON DELETE CASCADE,
    #|  task_id TEXT REFERENCES tasks(id) ON DELETE CASCADE,
    #|  actor_id TEXT REFERENCES users(id),
    #|  kind TEXT NOT NULL CHECK (kind IN ('assigned', 'mentioned', 'due_soon', 'reopened')),
    #|  title TEXT NOT NULL,
    #|  body TEXT NOT NULL DEFAULT '',
    #|  read_at INTEGER,
    #|  created_at INTEGER NOT NULL
    #|);
    #|CREATE INDEX idx_notifications_user_unread ON notifications(user_id, read_at, created_at DESC);
    #|
    #|CREATE VIRTUAL TABLE task_search_fts USING fts5(
    #|  task_id UNINDEXED,
    #|  project_id UNINDEXED,
    #|  title,
    #|  description_text,
    #|  subtasks_text,
    #|  comments_text,
    #|  tokenize = 'unicode61'
    #|);
  sql
}

///|
pub fn migration_0003_sql() -> String {
  let sql =
    #|CREATE TABLE presence_leases (
    #|  project_id TEXT NOT NULL REFERENCES projects(id) ON DELETE CASCADE,
    #|  user_id TEXT NOT NULL REFERENCES users(id) ON DELETE CASCADE,
    #|  active_task_id TEXT,
    #|  expires_at INTEGER NOT NULL,
    #|  updated_at INTEGER NOT NULL,
    #|  PRIMARY KEY (project_id, user_id)
    #|);
    #|CREATE INDEX idx_presence_project_exp ON presence_leases(project_id, expires_at);
    #|
    #|CREATE TABLE edit_locks (
    #|  task_id TEXT NOT NULL REFERENCES tasks(id) ON DELETE CASCADE,
    #|  field_name TEXT NOT NULL DEFAULT 'description',
    #|  holder_user_id TEXT NOT NULL REFERENCES users(id) ON DELETE CASCADE,
    #|  lease_token TEXT NOT NULL,
    #|  expires_at INTEGER NOT NULL,
    #|  updated_at INTEGER NOT NULL,
    #|  PRIMARY KEY (task_id, field_name)
    #|);
    #|CREATE INDEX idx_edit_locks_exp ON edit_locks(expires_at);
  sql
}

///|
pub fn flowboard_migrations() -> Array[@migrate.MigrationFile] {
  [
    {
      version: "0001",
      name: "init_core",
      up_sql: migration_0001_sql(),
      down_sql: None,
    },
    {
      version: "0002",
      name: "init_collab_and_fts",
      up_sql: migration_0002_sql(),
      down_sql: None,
    },
    {
      version: "0003",
      name: "init_leases",
      up_sql: migration_0003_sql(),
      down_sql: None,
    },
  ]
}
