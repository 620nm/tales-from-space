-- The staff body actions an owner grants by word (`docs/staff/actions.md` in
-- the engine): `tfs_staff.kill` runs `lib/staff_actions/body_kill.luau`.
-- `gib` and `restore` name the actions to come. A holder whose derive
-- failed is refused (`stale = "deny"`).
return {
    id = "tfs_staff",
    permissions = { "kill", "gib", "restore" },
    stale = "deny",
}
