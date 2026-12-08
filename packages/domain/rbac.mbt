///|
/// Exhaustive RBAC evaluation matching FlowBoard PRD §5.1 (4 roles x 7 capabilities).
#non_exhaustive
#derive(Eq, @debug.Debug)
pub(all) enum ProjectAction {
  ViewBoard
  Comment
  EditTasks
  DeleteTask(is_creator~ : Bool)
  ClearArchivedDone
  ManageColumnsAndTags
  InviteAndManageMembers(target_role~ : MemberRole?)
  ManageProjectSettings
}

///|
pub fn can_perform(
  role : MemberRole,
  action : ProjectAction,
  viewer_can_comment~ : Bool = true,
) -> Bool {
  match action {
    ViewBoard => true
    Comment =>
      match role {
        Owner | Admin | Member => true
        Viewer => viewer_can_comment
      }
    EditTasks =>
      match role {
        Owner | Admin | Member => true
        Viewer => false
      }
    DeleteTask(is_creator~) =>
      match role {
        Owner | Admin => true
        Member => is_creator
        Viewer => false
      }
    ClearArchivedDone =>
      match role {
        Owner | Admin => true
        Member | Viewer => false
      }
    ManageColumnsAndTags =>
      match role {
        Owner | Admin => true
        Member | Viewer => false
      }
    InviteAndManageMembers(target_role~) =>
      match role {
        Owner => true
        Admin =>
          match target_role {
            Some(Owner) => false
            _ => true
          }
        Member | Viewer => false
      }
    ManageProjectSettings =>
      match role {
        Owner => true
        Admin | Member | Viewer => false
      }
  }
}

///|
pub fn can_assign_role(actor_role : MemberRole, new_role : MemberRole) -> Bool {
  match actor_role {
    Owner => new_role != MemberRole::Owner
    Admin =>
      new_role == MemberRole::Admin ||
      new_role == MemberRole::Member ||
      new_role == MemberRole::Viewer
    Member | Viewer => false
  }
}
