///|
#non_exhaustive
#derive(Eq, @debug.Debug)
pub(all) enum ProjectKind {
  Inbox
  Private
  Shared
}

///|
pub fn ProjectKind::as_str(self : ProjectKind) -> String {
  match self {
    Inbox => "inbox"
    Private => "private"
    Shared => "shared"
  }
}

///|
pub fn ProjectKind::parse(raw : StringView) -> ProjectKind? {
  match raw {
    "inbox" => Some(Inbox)
    "private" => Some(Private)
    "shared" => Some(Shared)
    _ => None
  }
}

///|
#non_exhaustive
#derive(Eq, @debug.Debug)
pub(all) enum MemberRole {
  Owner
  Admin
  Member
  Viewer
}

///|
pub fn MemberRole::as_str(self : MemberRole) -> String {
  match self {
    Owner => "owner"
    Admin => "admin"
    Member => "member"
    Viewer => "viewer"
  }
}

///|
pub fn MemberRole::parse(raw : StringView) -> MemberRole? {
  match raw {
    "owner" => Some(Owner)
    "admin" => Some(Admin)
    "member" => Some(Member)
    "viewer" => Some(Viewer)
    _ => None
  }
}

///|
#non_exhaustive
#derive(Eq, @debug.Debug)
pub(all) enum ViewMode {
  List
  Board
}

///|
pub fn ViewMode::as_str(self : ViewMode) -> String {
  match self {
    List => "list"
    Board => "board"
  }
}

///|
pub fn ViewMode::parse(raw : StringView) -> ViewMode? {
  match raw {
    "list" => Some(List)
    "board" => Some(Board)
    _ => None
  }
}
