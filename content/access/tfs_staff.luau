-- The staff body actions an owner grants by word (`docs/staff/actions.md` in
-- the engine): `tfs_staff.kill` runs `lib/staff_actions/body_kill.luau`,
-- `tfs_staff.gib` runs `lib/staff_actions/body_gib.luau`, and
-- `tfs_staff.restore` runs `lib/staff_actions/body_restore.luau`. A holder
-- whose derive failed is refused (`stale = "deny"`).
return {
    id = "tfs_staff",
    permissions = { "kill", "gib", "restore" },
    stale = "deny",
}
