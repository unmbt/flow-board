///|
let salt_gen : Ref[@ciallo_id.UlidGenerator?] = { val: None, }

///|
fn next_salt_bytes(clock : &@ciallo.Clock) -> Bytes {
  let gen = match salt_gen.val {
    Some(g) => g
    None => {
      let g = @ciallo_id.UlidGenerator::UlidGenerator(now_ms=() => {
        clock.now_ms()
      })
      salt_gen.val = Some(g)
      g
    }
  }
  gen.next().as_bytes()
}

///|
fn pbkdf2_hasher() -> @security.Pbkdf2Hasher {
  @security.Pbkdf2Hasher::Pbkdf2Hasher(iterations=10000, dk_len=32)
}

///|
fn pick_avatar_color(email : String) -> String {
  let palette = [
    "#4F46E5", "#2563EB", "#0891B2", "#059669", "#D97706", "#DC2626", "#9333EA",
  ]
  let mut sum = 0
  for ch in email {
    sum = sum + ch.to_int()
  }
  palette[sum % palette.length()]
}

///|
fn normalize_email(raw : String) -> String {
  raw.trim().to_lower().to_owned()
}

///|
pub async fn register_user(
  db : @orm_query.Db,
  clock : &@ciallo.Clock,
  req : @contract.RegisterReq,
) -> @contract.UserProfileDto {
  let email = normalize_email(req.email)
  let name = req.display_name.trim().to_owned()
  if !email.contains("@") || !email.contains(".") {
    raise @ciallo.HttpError::unprocessable([
      {
        path: "/email",
        message: "请输入有效的邮箱地址",
        expected: "valid email",
      },
    ])
  }
  if name.is_empty() {
    raise @ciallo.HttpError::unprocessable([
      {
        path: "/display_name",
        message: "昵称不能为空",
        expected: "non-empty string",
      },
    ])
  }
  if req.password.length() < 6 {
    raise @ciallo.HttpError::unprocessable([
      {
        path: "/password",
        message: "密码长度至少 6 位",
        expected: "min 6 chars",
      },
    ])
  }
  match @repo.find_user_by_email(db, email) {
    Some(_) =>
      raise @ciallo.HttpError::custom(
        status=409,
        code="EMAIL_ALREADY_REGISTERED",
        message="该邮箱已注册",
      )
    None => ()
  }
  let salt = next_salt_bytes(clock)
  let password_hash = pbkdf2_hasher().hash_password(
    req.password[:],
    salt=salt[:],
  )
  let user_id = @repo.next_ulid(clock)
  let inbox_id = @repo.next_ulid(clock)
  let inbox_col_id = @repo.next_ulid(clock)
  let demo_proj_id = @repo.next_ulid(clock)
  let demo_col_ids = [
    @repo.next_ulid(clock),
    @repo.next_ulid(clock),
    @repo.next_ulid(clock),
    @repo.next_ulid(clock),
  ]
  let demo_tag_ids = [@repo.next_ulid(clock), @repo.next_ulid(clock)]
  let demo_task_ids = [
    @repo.next_ulid(clock),
    @repo.next_ulid(clock),
    @repo.next_ulid(clock),
    @repo.next_ulid(clock),
  ]
  let demo_subtask_ids = [@repo.next_ulid(clock), @repo.next_ulid(clock)]
  let avatar_color = pick_avatar_color(email)
  let timezone = match req.timezone {
    Some(tz) if !tz.trim().is_empty() => tz.trim().to_owned()
    _ => "Asia/Shanghai"
  }
  let now = @repo.now_ms(clock)

  @repo.create_onboarding_workspace(
    db,
    user_id~,
    email~,
    password_hash~,
    display_name=name,
    avatar_color~,
    timezone~,
    inbox_id~,
    inbox_col_id~,
    demo_proj_id~,
    demo_col_ids~,
    demo_tag_ids~,
    demo_task_ids~,
    demo_subtask_ids~,
    now_ms=now,
  )

  { id: user_id, email, display_name: name, avatar_color, timezone, }
}

///|
pub async fn login_user(
  db : @orm_query.Db,
  req : @contract.LoginReq,
) -> @contract.UserProfileDto {
  let email = normalize_email(req.email)
  let user = match @repo.find_user_by_email(db, email) {
    Some(u) => u
    None => raise @ciallo.HttpError::unauthorized("邮箱或密码错误")
  }
  let ok = pbkdf2_hasher().verify_password(
    req.password[:],
    user.password_hash[:],
  ) catch {
    _ => false
  }
  if !ok {
    raise @ciallo.HttpError::unauthorized("邮箱或密码错误")
  }
  user.to_profile()
}

///|
pub async fn update_profile(
  db : @orm_query.Db,
  clock : &@ciallo.Clock,
  user_id : String,
  req : @contract.UpdateProfileReq,
) -> @contract.UserProfileDto {
  let user = match @repo.find_user_by_id(db, user_id) {
    Some(u) => u
    None => raise @ciallo.HttpError::not_found("用户不存在")
  }
  let next_name = match req.display_name {
    Some(n) => {
      let trimmed = n.trim().to_owned()
      if trimmed.is_empty() {
        raise @ciallo.HttpError::unprocessable([
          {
            path: "/display_name",
            message: "昵称不能为空",
            expected: "non-empty string",
          },
        ])
      }
      trimmed
    }
    None => user.display_name
  }
  let next_color = match req.avatar_color {
    Some(c) if !c.trim().is_empty() => c.trim().to_owned()
    _ => user.avatar_color
  }
  let next_tz = match req.timezone {
    Some(t) if !t.trim().is_empty() => t.trim().to_owned()
    _ => user.timezone
  }
  let now = @repo.now_ms(clock)
  @repo.update_user_profile(
    db,
    user_id,
    display_name=next_name,
    avatar_color=next_color,
    timezone=next_tz,
    now_ms=now,
  )
  {
    id: user.id,
    email: user.email,
    display_name: next_name,
    avatar_color: next_color,
    timezone: next_tz,
  }
}

///|
pub async fn get_bootstrap(
  db : @orm_query.Db,
  clock : &@ciallo.Clock,
  user_id : String,
  csrf_token : String,
) -> @contract.BootstrapResp {
  let user = match @repo.find_user_by_id(db, user_id) {
    Some(u) => u
    None => raise @ciallo.HttpError::unauthorized("登录态已失效")
  }
  let projects = @repo.list_user_sidebar_projects(db, user_id)
  let mut inbox_id = ""
  let mut inbox_count : Int32 = 0
  let private_lists : Array[@contract.ProjectSidebarItemDto] = []
  let shared_projects : Array[@contract.ProjectSidebarItemDto] = []
  for p in projects {
    if p.kind == "inbox" {
      inbox_id = p.id
      inbox_count = p.open_task_count
    } else if p.kind == "private" {
      private_lists.push(p)
    } else if p.kind == "shared" {
      shared_projects.push(p)
    }
  }

  let tz_off = timezone_offset_minutes(user.timezone)
  let today_ymd = ms_to_ymd(@repo.now_ms(clock), tz_offset_mins=tz_off)
  let (day_start, day_end) = ymd_to_day_bounds_ms(
    today_ymd,
    tz_offset_mins=tz_off,
  ).unwrap_or((0L, 86400000L))
  let today_tasks = @repo.list_today_candidate_tasks(
    db, user_id, today_ymd, day_end,
  )
  let upcoming_tasks = @repo.list_upcoming_tasks(db, user_id, day_start)
  let created_tasks = @repo.list_created_by_me_tasks(
    db,
    user_id,
    include_completed=false,
  )
  let unread_notifications = @repo.count_unread_notifications(db, user_id)

  {
    user: user.to_profile(),
    csrf_token,
    counts: {
      inbox: inbox_count,
      today: today_tasks.length(),
      upcoming: upcoming_tasks.length(),
      created_by_me: created_tasks.length(),
      unread_notifications,
    },
    inbox_project_id: inbox_id,
    private_lists,
    shared_projects,
  }
}
