///|
test "lexorank ordering invariants and dense midpoint insertions" {
  let init = @domain.rank_initial()
  let before = @domain.rank_between(None, Some(init))
  let after = @domain.rank_between(Some(init), None)
  assert_true(@domain.lex_compare(before, init) < 0)
  assert_true(@domain.lex_compare(init, after) < 0)

  // Repeatedly insert between two closely adjacent ranks
  let mut lo = "A"
  let hi = "B"
  for _ in 0..<25 {
    let mid = @domain.rank_between(Some(lo), Some(hi))
    assert_true(@domain.lex_compare(lo, mid) < 0)
    assert_true(@domain.lex_compare(mid, hi) < 0)
    lo = mid
  }

  // Repeatedly prepend before "01"
  let mut head = "01"
  for _ in 0..<10 {
    let prev = @domain.rank_between(None, Some(head))
    assert_true(@domain.lex_compare(prev, head) < 0)
    head = prev
  }

  // Rebalance produces strictly increasing ranks
  let batch = @domain.rebalance_ranks(50)
  assert_eq(batch.length(), 50)
  for i in 1..<batch.length() {
    assert_true(@domain.lex_compare(batch[i - 1], batch[i]) < 0)
  }
}

///|
test "RBAC 4x7 permission matrix enforces PRD §5.1 rules" {
  // Owner can do everything
  assert_true(@domain.can_perform(Owner, ViewBoard))
  assert_true(@domain.can_perform(Owner, Comment, viewer_can_comment=false))
  assert_true(@domain.can_perform(Owner, EditTasks))
  assert_true(@domain.can_perform(Owner, DeleteTask(is_creator=false)))
  assert_true(@domain.can_perform(Owner, ClearArchivedDone))
  assert_true(@domain.can_perform(Owner, ManageColumnsAndTags))
  assert_true(
    @domain.can_perform(Owner, InviteAndManageMembers(target_role=Some(Owner))),
  )
  assert_true(@domain.can_perform(Owner, ManageProjectSettings))

  // Admin cannot modify Owner or manage project ownership/settings
  assert_true(@domain.can_perform(Admin, DeleteTask(is_creator=false)))
  assert_true(@domain.can_perform(Admin, ManageColumnsAndTags))
  assert_true(
    @domain.can_perform(Admin, InviteAndManageMembers(target_role=Some(Member))),
  )
  assert_false(
    @domain.can_perform(Admin, InviteAndManageMembers(target_role=Some(Owner))),
  )
  assert_false(@domain.can_perform(Admin, ManageProjectSettings))

  // Member can edit tasks, comment, delete only own tasks; cannot manage columns or members
  assert_true(@domain.can_perform(Member, EditTasks))
  assert_true(@domain.can_perform(Member, DeleteTask(is_creator=true)))
  assert_false(@domain.can_perform(Member, DeleteTask(is_creator=false)))
  assert_false(@domain.can_perform(Member, ClearArchivedDone))
  assert_false(@domain.can_perform(Member, ManageColumnsAndTags))
  assert_false(
    @domain.can_perform(Member, InviteAndManageMembers(target_role=None)),
  )
  assert_false(@domain.can_perform(Member, ManageProjectSettings))

  // Viewer can browse and optionally comment
  assert_true(@domain.can_perform(Viewer, ViewBoard))
  assert_true(@domain.can_perform(Viewer, Comment, viewer_can_comment=true))
  assert_false(@domain.can_perform(Viewer, Comment, viewer_can_comment=false))
  assert_false(@domain.can_perform(Viewer, EditTasks))
  assert_false(@domain.can_perform(Viewer, DeleteTask(is_creator=true)))
}
