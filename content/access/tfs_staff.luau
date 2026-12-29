-- The staff actions an owner grants by word (`docs/staff/actions.md` in
-- the engine): `tfs_staff.kill` runs `lib/staff_actions/body_kill.luau`,
-- `tfs_staff.gib` runs `lib/staff_actions/body_gib.luau`,
-- `tfs_staff.restore` runs `lib/staff_actions/body_restore.luau`,
-- `tfs_staff.possess` runs `lib/staff_actions/body_possess.luau`, and
-- `tfs_staff.weather` runs `lib/staff_actions/weather.luau`. A holder
-- whose derive failed is refused (`stale = "deny"`).
return {
    id = "tfs_staff",
    permissions = { "kill", "gib", "restore", "possess", "weather" },
    stale = "deny",
}
