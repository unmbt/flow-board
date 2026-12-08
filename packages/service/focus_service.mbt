///|
pub async fn get_inbox_view(
  db : @orm_query.Db,
  user_id : String,
) -> @contract.InboxViewResp {
  let inbox_id = match @repo.find_user_inbox_id(db, user_id) {
    Some(id) => id
    None => raise @ciallo.HttpError::not_found("收集箱不存在")
  }
  let (project, _role) = match
    @repo.get_project_with_role(db, inbox_id, user_id) {
    Some(pair) => pair
    None => raise @ciallo.HttpError::forbidden("无权访问收集箱")
  }
  let columns = @repo.list_project_columns(db, inbox_id)
  let tasks = @repo.list_tasks_for_project(db, inbox_id, include_completed=true)
  { project, columns, tasks, }
}

///|
pub async fn get_today_view(
  db : @orm_query.Db,
  clock : &@ciallo.Clock,
  user_id : String,
  date_opt : String?,
) -> @contract.TodayViewResp {
  let user = match @repo.find_user_by_id(db, user_id) {
    Some(u) => u
    None => raise @ciallo.HttpError::unauthorized("用户不存在")
  }
  let tz_off = timezone_offset_minutes(user.timezone)
  let target_ymd = match date_opt {
    Some(raw) if !raw.trim().is_empty() => {
      let s = raw.trim().to_owned()
      if parse_ymd(s) is None {
        raise @ciallo.HttpError::unprocessable([
          {
            path: "/date",
            message: "日期格式需为 YYYY-MM-DD",
            expected: "YYYY-MM-DD",
          },
        ])
      }
      s
    }
    _ => ms_to_ymd(@repo.now_ms(clock), tz_offset_mins=tz_off)
  }
  let (day_start, day_end) = ymd_to_day_bounds_ms(
    target_ymd,
    tz_offset_mins=tz_off,
  ).unwrap_or((0L, 86400000L))
  let candidates = @repo.list_today_candidate_tasks(
    db, user_id, target_ymd, day_end,
  )
  let overdue_tasks : Array[@contract.TaskCardDto] = []
  let today_due_tasks : Array[@contract.TaskCardDto] = []
  let planned_today_tasks : Array[@contract.TaskCardDto] = []
  for t in candidates {
    match t.due_at_ms {
      @schema.Nullable::Value(ms) if ms < day_start => overdue_tasks.push(t)
      @schema.Nullable::Value(ms) if ms < day_end => today_due_tasks.push(t)
      _ => planned_today_tasks.push(t)
    }
  }
  { date: target_ymd, overdue_tasks, today_due_tasks, planned_today_tasks, }
}

///|
pub async fn get_upcoming_view(
  db : @orm_query.Db,
  clock : &@ciallo.Clock,
  user_id : String,
  from_date_opt : String?,
  days_opt : Int32?,
) -> @contract.UpcomingViewResp {
  let user = match @repo.find_user_by_id(db, user_id) {
    Some(u) => u
    None => raise @ciallo.HttpError::unauthorized("用户不存在")
  }
  let tz_off = timezone_offset_minutes(user.timezone)
  let from_ymd = match from_date_opt {
    Some(raw) if !raw.trim().is_empty() => {
      let s = raw.trim().to_owned()
      if parse_ymd(s) is None {
        raise @ciallo.HttpError::unprocessable([
          {
            path: "/from_date",
            message: "日期格式需为 YYYY-MM-DD",
            expected: "YYYY-MM-DD",
          },
        ])
      }
      s
    }
    _ => ms_to_ymd(@repo.now_ms(clock), tz_offset_mins=tz_off)
  }
  let days = match days_opt {
    Some(d) if d >= 1 && d <= 30 => d
    _ => 7
  }
  let (day_start, _) = ymd_to_day_bounds_ms(from_ymd, tz_offset_mins=tz_off).unwrap_or(
    (0L, 86400000L),
  )
  let all_upcoming = @repo.list_upcoming_tasks(db, user_id, day_start)
  let bucket_dates : Array[String] = []
  let buckets : Map[String, Array[@contract.TaskCardDto]] = Map([])
  for offset in 0..<days {
    let d = add_days_ymd(from_ymd, offset).unwrap_or(from_ymd)
    bucket_dates.push(d)
    buckets[d] = []
  }
  let later_tasks : Array[@contract.TaskCardDto] = []
  for t in all_upcoming {
    match t.due_at_ms {
      @schema.Nullable::Value(ms) => {
        let ymd = ms_to_ymd(ms, tz_offset_mins=tz_off)
        match buckets.get(ymd) {
          Some(arr) => arr.push(t)
          None => later_tasks.push(t)
        }
      }
      @schema.Nullable::Null => ()
    }
  }
  let groups : Array[@contract.UpcomingGroupDto] = []
  for idx in 0..<bucket_dates.length() {
    let d = bucket_dates[idx]
    let label = if idx == 0 {
      "今天 · \{d}"
    } else if idx == 1 {
      "明天 · \{d}"
    } else {
      d
    }
    groups.push({ date: d, label, tasks: buckets.get(d).unwrap_or([]), })
  }
  { from_date: from_ymd, days, groups, later_tasks, }
}

///|
pub async fn get_created_by_me_view(
  db : @orm_query.Db,
  user_id : String,
  project_id_opt : String?,
  include_completed~ : Bool = false,
) -> @contract.CreatedByMeResp {
  let tasks = @repo.list_created_by_me_tasks(
    db,
    user_id,
    project_id?=project_id_opt,
    include_completed~,
  )
  { tasks, }
}
