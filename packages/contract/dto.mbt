///|
#ciallo.schema
#derive(@debug.Debug, Eq, ToJson, FromJson)
pub(all) struct HealthResp {
  ok : Bool
  service : String
  runtime : String
  version : String
}

///|
#ciallo.schema
#derive(@debug.Debug, Eq, ToJson, FromJson)
pub(all) struct CsrfTokenResp {
  csrf_token : String
}

///|
#ciallo.schema
#derive(@debug.Debug, Eq, ToJson, FromJson)
pub(all) struct UserProfileDto {
  id : String
  email : String
  display_name : String
  avatar_color : String
  timezone : String
}

///|
#ciallo.schema
#derive(@debug.Debug, Eq, ToJson, FromJson)
pub(all) struct UserBriefDto {
  id : String
  display_name : String
  avatar_color : String
}

///|
#ciallo.schema
#derive(@debug.Debug, Eq, ToJson, FromJson)
pub(all) struct RegisterReq {
  /// #ciallo.string(min_len=3, max_len=160)
  email : String
  /// #ciallo.string(min_len=6, max_len=128)
  password : String
  /// #ciallo.string(min_len=1, max_len=80)
  display_name : String
  timezone : String?
}

///|
#ciallo.schema
#derive(@debug.Debug, Eq, ToJson, FromJson)
pub(all) struct LoginReq {
  /// #ciallo.string(min_len=3, max_len=160)
  email : String
  /// #ciallo.string(min_len=1, max_len=128)
  password : String
}

///|
#ciallo.schema
#derive(@debug.Debug, Eq, ToJson, FromJson)
pub(all) struct UpdateProfileReq {
  display_name : String?
  avatar_color : String?
  timezone : String?
}

///|
#ciallo.schema
#derive(@debug.Debug, Eq, ToJson, FromJson)
pub(all) struct ProjectSidebarItemDto {
  id : String
  kind : String
  name : String
  color : String
  default_view : String
  role : String
  is_starred : Bool
  is_pinned : Bool
  sidebar_position : String
  open_task_count : Int32
}

///|
#ciallo.schema
#derive(@debug.Debug, Eq, ToJson, FromJson)
pub(all) struct BootstrapCountsDto {
  inbox : Int32
  today : Int32
  upcoming : Int32
  created_by_me : Int32
  unread_notifications : Int32
}

///|
#ciallo.schema
#derive(@debug.Debug, Eq, ToJson, FromJson)
pub(all) struct BootstrapResp {
  user : UserProfileDto
  csrf_token : String
  counts : BootstrapCountsDto
  inbox_project_id : String
  private_lists : Array[ProjectSidebarItemDto]
  shared_projects : Array[ProjectSidebarItemDto]
}

///|
#ciallo.schema
#derive(@debug.Debug, Eq, ToJson, FromJson)
pub(all) struct TagDto {
  id : String
  project_id : String
  name : String
  color : String
}

///|
#ciallo.schema
#derive(@debug.Debug, Eq, ToJson, FromJson)
pub(all) struct ColumnDto {
  id : String
  project_id : String
  name : String
  color : String
  position : String
  wip_limit : @schema.Nullable[Int32]
  is_done_column : Bool
}

///|
#ciallo.schema
#derive(@debug.Debug, Eq, ToJson, FromJson)
pub(all) struct ProjectSummaryDto {
  id : String
  kind : String
  name : String
  color : String
  announcement : String
  default_view : String
  viewer_can_comment : Bool
  owner_id : String
  role : String
}

///|
#ciallo.schema
#derive(@debug.Debug, Eq, ToJson, FromJson)
pub(all) struct TaskCardDto {
  id : String
  project_id : String
  project_name : String
  project_kind : String
  project_color : String
  column_id : String
  column_name : String
  title : String
  has_description : Bool
  priority : Int32
  due_at_ms : @schema.Nullable[Int64]
  planned_today_date : @schema.Nullable[String]
  completed_at_ms : @schema.Nullable[Int64]
  position : String
  version : Int32
  subtask_done : Int32
  subtask_total : Int32
  comment_count : Int32
  assignees : Array[UserBriefDto]
  tags : Array[TagDto]
}

///|
#ciallo.schema
#derive(@debug.Debug, Eq, ToJson, FromJson)
pub(all) struct ProjectMemberDto {
  user_id : String
  email : String
  display_name : String
  avatar_color : String
  role : String
  joined_at_ms : Int64
}

///|
#ciallo.schema
#derive(@debug.Debug, Eq, ToJson, FromJson)
pub(all) struct InboxViewResp {
  project : ProjectSummaryDto
  columns : Array[ColumnDto]
  tasks : Array[TaskCardDto]
}

///|
#ciallo.schema
#derive(@debug.Debug, Eq, ToJson, FromJson)
pub(all) struct TodayViewResp {
  date : String
  overdue_tasks : Array[TaskCardDto]
  today_due_tasks : Array[TaskCardDto]
  planned_today_tasks : Array[TaskCardDto]
}

///|
#ciallo.schema
#derive(@debug.Debug, Eq, ToJson, FromJson)
pub(all) struct UpcomingGroupDto {
  date : String
  label : String
  tasks : Array[TaskCardDto]
}

///|
#ciallo.schema
#derive(@debug.Debug, Eq, ToJson, FromJson)
pub(all) struct UpcomingViewResp {
  from_date : String
  days : Int32
  groups : Array[UpcomingGroupDto]
  later_tasks : Array[TaskCardDto]
}

///|
#ciallo.schema
#derive(@debug.Debug, Eq, ToJson, FromJson)
pub(all) struct CreatedByMeResp {
  tasks : Array[TaskCardDto]
}

///|
#ciallo.schema
#derive(@debug.Debug, Eq, ToJson, FromJson)
pub(all) struct CreateProjectReq {
  kind : String
  /// #ciallo.string(min_len=1, max_len=80)
  name : String
  color : String?
  announcement : String?
  default_view : String?
  template_key : String?
}

///|
#ciallo.schema
#derive(@debug.Debug, Eq, ToJson, FromJson)
pub(all) struct ProjectBoardResp {
  project : ProjectSummaryDto
  columns : Array[ColumnDto]
  tasks : Array[TaskCardDto]
  members : Array[ProjectMemberDto]
  tags : Array[TagDto]
  older_done_count : Int32
}

///|
#ciallo.schema
#derive(@debug.Debug, Eq, ToJson, FromJson)
pub(all) struct TodayQuery {
  date : String?
}

///|
#ciallo.schema
#derive(@debug.Debug, Eq, ToJson, FromJson)
pub(all) struct UpcomingQuery {
  from_date : String?
  /// #ciallo.int(min=1, max=30)
  days : Int32?
}

///|
#ciallo.schema
#derive(@debug.Debug, Eq, ToJson, FromJson)
pub(all) struct CreatedByMeQuery {
  project_id : String?
  include_completed : Bool?
}

///|
#ciallo.schema
#derive(@debug.Debug, Eq, ToJson, FromJson)
pub(all) struct ProjectTemplateDto {
  key : String
  name : String
  description : String
  default_view : String
  columns : Array[String]
}

///|
#ciallo.schema
#derive(@debug.Debug, Eq, ToJson, FromJson)
pub(all) struct TemplateListResp {
  templates : Array[ProjectTemplateDto]
}

///|
#ciallo.schema
#derive(@debug.Debug, Eq, ToJson, FromJson)
pub(all) struct UpdateProjectReq {
  name : String?
  color : String?
  announcement : String?
  default_view : String?
  viewer_can_comment : Bool?
}

///|
#ciallo.schema
#derive(@debug.Debug, Eq, ToJson, FromJson)
pub(all) struct UpdateProjectPreferencesReq {
  is_starred : Bool?
  is_pinned : Bool?
  sidebar_position : String?
}

///|
#ciallo.schema
#derive(@debug.Debug, Eq, ToJson, FromJson)
pub(all) struct TransferOwnershipReq {
  new_owner_user_id : String
}

///|
#ciallo.schema
#derive(@debug.Debug, Eq, ToJson, FromJson)
pub(all) struct DeletedProjectResp {
  project_id : String
  deleted_at_ms : Int64
}

///|
#ciallo.schema
#derive(@debug.Debug, Eq, ToJson, FromJson)
pub(all) struct CreateColumnReq {
  /// #ciallo.string(min_len=1, max_len=60)
  name : String
  color : String?
  wip_limit : Int32?
  after_column_id : String?
}

///|
#ciallo.schema
#derive(@debug.Debug, Eq, ToJson, FromJson)
pub(all) struct UpdateColumnReq {
  name : String?
  color : String?
  wip_limit : @schema.Nullable[Int32]?
  position : String?
}

///|
#ciallo.schema
#derive(@debug.Debug, Eq, ToJson, FromJson)
pub(all) struct CreateTagReq {
  /// #ciallo.string(min_len=1, max_len=40)
  name : String
  color : String
}

///|
#ciallo.schema
#derive(@debug.Debug, Eq, ToJson, FromJson)
pub(all) struct UpdateTagReq {
  name : String?
  color : String?
}

///|
#ciallo.schema
#derive(@debug.Debug, Eq, ToJson, FromJson)
pub(all) struct BoardQuery {
  only_mine : Bool?
  only_overdue : Bool?
  assignee_id : String?
  priority : Int32?
  tag_id : String?
  hide_completed : Bool?
  sort : String?
}

///|
#ciallo.schema
#derive(@debug.Debug, Eq, ToJson, FromJson)
pub(all) struct CreateTaskReq {
  /// #ciallo.string(min_len=1, max_len=300)
  title : String
  column_id : String?
  /// #ciallo.int(min=1, max=4)
  priority : Int32?
  due_at_ms : Int64?
  remind_at_ms : Int64?
  planned_today_date : String?
  description_md : String?
  assignee_ids : Array[String]?
  tag_ids : Array[String]?
  insert_at : String?
}

///|
#ciallo.schema
#derive(@debug.Debug, Eq, ToJson, FromJson)
pub(all) struct UpdateTaskReq {
  version : Int32
  title : String?
  description_md : String?
  lease_token : String?
  /// #ciallo.int(min=1, max=4)
  priority : Int32?
  due_at_ms : @schema.Nullable[Int64]?
  remind_at_ms : @schema.Nullable[Int64]?
  planned_today_date : @schema.Nullable[String]?
  assignee_ids : Array[String]?
  primary_assignee_id : @schema.Nullable[String]?
  tag_ids : Array[String]?
}

///|
#ciallo.schema
#derive(@debug.Debug, Eq, ToJson, FromJson)
pub(all) struct ToggleCompleteReq {
  completed : Bool
  version : Int32
}

///|
#ciallo.schema
#derive(@debug.Debug, Eq, ToJson, FromJson)
pub(all) struct MoveTaskReq {
  target_project_id : String?
  target_column_id : String
  before_task_id : String?
  after_task_id : String?
  version : Int32
}

///|
#ciallo.schema
#derive(@debug.Debug, Eq, ToJson, FromJson)
pub(all) struct ArchiveTaskReq {
  archived : Bool
}

///|
#ciallo.schema
#derive(@debug.Debug, Eq, ToJson, FromJson)
pub(all) struct SubtaskDto {
  id : String
  task_id : String
  title : String
  is_done : Bool
  position : String
}

///|
#ciallo.schema
#derive(@debug.Debug, Eq, ToJson, FromJson)
pub(all) struct CreateSubtaskReq {
  /// #ciallo.string(min_len=1, max_len=300)
  title : String
}

///|
#ciallo.schema
#derive(@debug.Debug, Eq, ToJson, FromJson)
pub(all) struct UpdateSubtaskReq {
  title : String?
  is_done : Bool?
  position : String?
}

///|
#ciallo.schema
#derive(@debug.Debug, Eq, ToJson, FromJson)
pub(all) struct AttachmentDto {
  id : String
  project_id : String
  task_id : String
  comment_id : @schema.Nullable[String]
  uploader_id : String
  file_name : String
  content_type : String
  size_bytes : Int64
  created_at_ms : Int64
}

///|
#ciallo.schema
#derive(@debug.Debug, Eq, ToJson, FromJson)
pub(all) struct CommentDto {
  id : String
  task_id : String
  author_id : String
  author_name : String
  author_avatar_color : String
  body_md : String
  mentioned_user_ids : Array[String]
  created_at_ms : Int64
}

///|
#ciallo.schema
#derive(@debug.Debug, Eq, ToJson, FromJson)
pub(all) struct CreateCommentReq {
  /// #ciallo.string(min_len=1, max_len=5000)
  body_md : String
  mentioned_user_ids : Array[String]?
  attachment_ids : Array[String]?
}

///|
#ciallo.schema
#derive(@debug.Debug, Eq, ToJson, FromJson)
pub(all) struct ActivityLogDto {
  id : String
  project_id : String
  task_id : @schema.Nullable[String]
  actor_id : String
  actor_name : String
  action : String
  payload_json : String
  created_at_ms : Int64
}

///|
#ciallo.schema
#derive(@debug.Debug, Eq, ToJson, FromJson)
pub(all) struct EditLockDto {
  task_id : String
  field_name : String
  holder_user_id : String
  holder_name : String
  lease_token : String
  expires_at_ms : Int64
}

///|
#ciallo.schema
#derive(@debug.Debug, Eq, ToJson, FromJson)
pub(all) struct TaskDetailResp {
  task : TaskCardDto
  description_md : String
  subtasks : Array[SubtaskDto]
  attachments : Array[AttachmentDto]
  comments : Array[CommentDto]
  activities : Array[ActivityLogDto]
  edit_lock : @schema.Nullable[EditLockDto]
}

///|
#ciallo.schema
#derive(@debug.Debug, Eq, ToJson, FromJson)
pub(all) struct DeletedTaskResp {
  task_id : String
  deleted_at_ms : Int64
}

///|
#ciallo.schema
#derive(@debug.Debug, Eq, ToJson, FromJson)
pub(all) struct ArchivedDoneQuery {
  cursor : String?
  /// #ciallo.int(min=1, max=100)
  limit : Int32?
}

///|
#ciallo.schema
#derive(@debug.Debug, Eq, ToJson, FromJson)
pub(all) struct InviteDto {
  id : String
  project_id : String
  kind : String
  target_email : @schema.Nullable[String]
  token : String
  preset_role : String
  requires_approval : Bool
  expires_at_ms : Int64
  created_at_ms : Int64
}

///|
#ciallo.schema
#derive(@debug.Debug, Eq, ToJson, FromJson)
pub(all) struct CreateInviteReq {
  kind : String
  target_email : String?
  preset_role : String
  requires_approval : Bool
  /// #ciallo.int(min=1, max=720)
  expires_in_hours : Int32?
}

///|
#ciallo.schema
#derive(@debug.Debug, Eq, ToJson, FromJson)
pub(all) struct JoinRequestDto {
  id : String
  project_id : String
  user_id : String
  email : String
  display_name : String
  status : String
  created_at_ms : Int64
}

///|
#ciallo.schema
#derive(@debug.Debug, Eq, ToJson, FromJson)
pub(all) struct ProjectMembersResp {
  members : Array[ProjectMemberDto]
  invites : Array[InviteDto]
  join_requests : Array[JoinRequestDto]
}

///|
#ciallo.schema
#derive(@debug.Debug, Eq, ToJson, FromJson)
pub(all) struct InvitePreviewResp {
  project_id : String
  project_name : String
  project_color : String
  preset_role : String
  requires_approval : Bool
  expired : Bool
}

///|
#ciallo.schema
#derive(@debug.Debug, Eq, ToJson, FromJson)
pub(all) struct AcceptInviteResp {
  status : String
  project_id : String
}

///|
#ciallo.schema
#derive(@debug.Debug, Eq, ToJson, FromJson)
pub(all) struct ReviewJoinRequestReq {
  approve : Bool
}

///|
#ciallo.schema
#derive(@debug.Debug, Eq, ToJson, FromJson)
pub(all) struct UpdateMemberRoleReq {
  role : String
}

///|
#ciallo.schema
#derive(@debug.Debug, Eq, ToJson, FromJson)
pub(all) struct RemoveMemberReq {
  handover_mode : String?
  reassign_to_user_id : String?
}

///|
#ciallo.schema
#derive(@debug.Debug, Eq, ToJson, FromJson)
pub(all) struct DeleteColumnQuery {
  migrate_to_column_id : String?
}

///|
#ciallo.schema
#derive(@debug.Debug, Eq, ToJson, FromJson)
pub(all) struct NotificationDto {
  id : String
  project_id : @schema.Nullable[String]
  task_id : @schema.Nullable[String]
  actor_name : @schema.Nullable[String]
  kind : String
  title : String
  body : String
  read_at_ms : @schema.Nullable[Int64]
  created_at_ms : Int64
}

///|
#ciallo.schema
#derive(@debug.Debug, Eq, ToJson, FromJson)
pub(all) struct NotificationsResp {
  items : Array[NotificationDto]
  unread_count : Int32
}

///|
#ciallo.schema
#derive(@debug.Debug, Eq, ToJson, FromJson)
pub(all) struct MarkNotificationsReadReq {
  notification_ids : Array[String]?
  mark_all : Bool?
}

///|
#ciallo.schema
#derive(@debug.Debug, Eq, ToJson, FromJson)
pub(all) struct TrashTaskItemDto {
  id : String
  title : String
  deleted_at_ms : Int64
  deleted_by_id : @schema.Nullable[String]
  deleted_by_name : @schema.Nullable[String]
}

///|
#ciallo.schema
#derive(@debug.Debug, Eq, ToJson, FromJson)
pub(all) struct TrashProjectItemDto {
  id : String
  name : String
  color : String
  deleted_at_ms : Int64
}

///|
#ciallo.schema
#derive(@debug.Debug, Eq, ToJson, FromJson)
pub(all) struct TrashListResp {
  tasks : Array[TrashTaskItemDto]
  deleted_projects : Array[TrashProjectItemDto]
}

///|
#ciallo.schema
#derive(@debug.Debug, Eq, ToJson, FromJson)
pub(all) struct TrashQuery {
  deleted_by : String?
}

///|
#ciallo.schema
#derive(@debug.Debug, Eq, ToJson, FromJson)
pub(all) struct SyncProjectReq {
  active_task_id : String?
  since_updated_at_ms : Int64?
}

///|
#ciallo.schema
#derive(@debug.Debug, Eq, ToJson, FromJson)
pub(all) struct PresenceMemberDto {
  user_id : String
  display_name : String
  avatar_color : String
  active_task_id : @schema.Nullable[String]
  expires_at_ms : Int64
}

///|
#ciallo.schema
#derive(@debug.Debug, Eq, ToJson, FromJson)
pub(all) struct SyncProjectResp {
  server_time_ms : Int64
  online_members : Array[PresenceMemberDto]
  changed_tasks : Array[TaskCardDto]
  deleted_task_ids : Array[String]
  active_locks : Array[EditLockDto]
}

///|
#ciallo.schema
#derive(@debug.Debug, Eq, ToJson, FromJson)
pub(all) struct EditLockLeaseReq {
  /// #ciallo.string(min_len=1, max_len=128)
  lease_token : String
}

///|
#ciallo.schema
#derive(@debug.Debug, Eq, ToJson, FromJson)
pub(all) struct EditLockRenewResp {
  renewed : Bool
  expires_at_ms : Int64
}

///|
#ciallo.schema
#derive(@debug.Debug, Eq, ToJson, FromJson)
pub(all) struct SearchQuery {
  q : String
  project_id : String?
  assignee_id : String?
  /// #ciallo.int(min=1, max=100)
  limit : Int32?
}

///|
#ciallo.schema
#derive(@debug.Debug, Eq, ToJson, FromJson)
pub(all) struct SearchResp {
  items : Array[TaskCardDto]
}

///|
#ciallo.schema
#derive(@debug.Debug, Eq, ToJson, FromJson)
pub(all) struct BatchTasksReq {
  task_ids : Array[String]
  op : String
  assignee_id : String?
  shift_days : Int32?
  target_column_id : String?
  tag_ids : Array[String]?
  archived : Bool?
}

///|
#ciallo.schema
#derive(@debug.Debug, Eq, ToJson, FromJson)
pub(all) struct BatchTasksResp {
  updated_count : Int32
}
