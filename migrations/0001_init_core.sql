-- 1. 用户表
CREATE TABLE users (
  id TEXT PRIMARY KEY,
  email TEXT NOT NULL UNIQUE,
  password_hash TEXT NOT NULL,
  display_name TEXT NOT NULL,
  avatar_color TEXT NOT NULL DEFAULT '#3B82F6',
  avatar_blob_key TEXT,
  timezone TEXT NOT NULL DEFAULT 'Asia/Shanghai',
  created_at INTEGER NOT NULL,
  updated_at INTEGER NOT NULL
);

-- 2. 项目 / 空间表（统一承载 inbox / private / shared）
CREATE TABLE projects (
  id TEXT PRIMARY KEY,
  kind TEXT NOT NULL CHECK (kind IN ('inbox', 'private', 'shared')),
  name TEXT NOT NULL,
  color TEXT NOT NULL DEFAULT '#6366F1',
  announcement TEXT NOT NULL DEFAULT '',
  default_view TEXT NOT NULL DEFAULT 'board' CHECK (default_view IN ('list', 'board')),
  viewer_can_comment INTEGER NOT NULL DEFAULT 1,
  owner_id TEXT NOT NULL REFERENCES users(id),
  archived_at INTEGER,
  deleted_at INTEGER,
  deleted_by TEXT REFERENCES users(id),
  created_at INTEGER NOT NULL,
  updated_at INTEGER NOT NULL
);
CREATE INDEX idx_projects_owner_kind ON projects(owner_id, kind) WHERE deleted_at IS NULL;
CREATE INDEX idx_projects_deleted ON projects(deleted_at) WHERE deleted_at IS NOT NULL;

-- 3. 项目成员与用户侧边栏偏好（星标/置顶/拖拽排序）
CREATE TABLE project_members (
  project_id TEXT NOT NULL REFERENCES projects(id) ON DELETE CASCADE,
  user_id TEXT NOT NULL REFERENCES users(id) ON DELETE CASCADE,
  role TEXT NOT NULL CHECK (role IN ('owner', 'admin', 'member', 'viewer')),
  is_starred INTEGER NOT NULL DEFAULT 0,
  is_pinned INTEGER NOT NULL DEFAULT 0,
  sidebar_position TEXT NOT NULL DEFAULT 'n',
  joined_at INTEGER NOT NULL,
  PRIMARY KEY (project_id, user_id)
);
CREATE INDEX idx_project_members_user ON project_members(user_id, is_pinned DESC, sidebar_position ASC);

-- 4. 看板工作流分栏
CREATE TABLE columns (
  id TEXT PRIMARY KEY,
  project_id TEXT NOT NULL REFERENCES projects(id) ON DELETE CASCADE,
  name TEXT NOT NULL,
  color TEXT NOT NULL DEFAULT '#94A3B8',
  position TEXT NOT NULL,
  wip_limit INTEGER,
  is_done_column INTEGER NOT NULL DEFAULT 0,
  created_at INTEGER NOT NULL,
  updated_at INTEGER NOT NULL
);
CREATE INDEX idx_columns_project_pos ON columns(project_id, position ASC);

-- 5. 任务主表
CREATE TABLE tasks (
  id TEXT PRIMARY KEY,
  project_id TEXT NOT NULL REFERENCES projects(id) ON DELETE CASCADE,
  column_id TEXT NOT NULL REFERENCES columns(id),
  prev_column_id TEXT,
  title TEXT NOT NULL,
  description_md TEXT NOT NULL DEFAULT '',
  priority INTEGER NOT NULL DEFAULT 3 CHECK (priority BETWEEN 1 AND 4),
  due_at INTEGER,
  remind_at INTEGER,
  remind_sent_at INTEGER,
  planned_today_date TEXT,
  completed_at INTEGER,
  position TEXT NOT NULL,
  creator_id TEXT NOT NULL REFERENCES users(id),
  version INTEGER NOT NULL DEFAULT 1,
  archived_at INTEGER,
  deleted_at INTEGER,
  deleted_by TEXT REFERENCES users(id),
  created_at INTEGER NOT NULL,
  updated_at INTEGER NOT NULL
);
CREATE INDEX idx_tasks_board ON tasks(project_id, column_id, position ASC)
  WHERE deleted_at IS NULL AND archived_at IS NULL;
CREATE INDEX idx_tasks_due ON tasks(due_at)
  WHERE deleted_at IS NULL AND archived_at IS NULL AND completed_at IS NULL;
CREATE INDEX idx_tasks_planned_today ON tasks(planned_today_date)
  WHERE deleted_at IS NULL AND archived_at IS NULL AND completed_at IS NULL AND planned_today_date IS NOT NULL;
CREATE INDEX idx_tasks_creator ON tasks(creator_id, created_at DESC) WHERE deleted_at IS NULL;
CREATE INDEX idx_tasks_trash ON tasks(project_id, deleted_at DESC) WHERE deleted_at IS NOT NULL;

-- 6. 任务负责人（单人主责 + 多人协同）
CREATE TABLE task_assignees (
  task_id TEXT NOT NULL REFERENCES tasks(id) ON DELETE CASCADE,
  user_id TEXT NOT NULL REFERENCES users(id) ON DELETE CASCADE,
  is_primary INTEGER NOT NULL DEFAULT 0,
  assigned_at INTEGER NOT NULL,
  PRIMARY KEY (task_id, user_id)
);
CREATE INDEX idx_task_assignees_user ON task_assignees(user_id, task_id);

-- 7. 子任务检查项
CREATE TABLE subtasks (
  id TEXT PRIMARY KEY,
  task_id TEXT NOT NULL REFERENCES tasks(id) ON DELETE CASCADE,
  title TEXT NOT NULL,
  is_done INTEGER NOT NULL DEFAULT 0,
  position TEXT NOT NULL,
  created_at INTEGER NOT NULL,
  updated_at INTEGER NOT NULL
);
CREATE INDEX idx_subtasks_task_pos ON subtasks(task_id, position ASC);

-- 8. 项目彩色标签库 & 关联表
CREATE TABLE tags (
  id TEXT PRIMARY KEY,
  project_id TEXT NOT NULL REFERENCES projects(id) ON DELETE CASCADE,
  name TEXT NOT NULL,
  color TEXT NOT NULL DEFAULT '#10B981',
  created_at INTEGER NOT NULL,
  UNIQUE (project_id, name)
);

CREATE TABLE task_tags (
  task_id TEXT NOT NULL REFERENCES tasks(id) ON DELETE CASCADE,
  tag_id TEXT NOT NULL REFERENCES tags(id) ON DELETE CASCADE,
  PRIMARY KEY (task_id, tag_id)
);
CREATE INDEX idx_task_tags_tag ON task_tags(tag_id, task_id);
