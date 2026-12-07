-- The staff body actions an owner grants by word (`docs/staff/actions.md` in
-- the engine): `tfs_staff.kill` runs `lib/staff_actions/body_kill.luau`.
-- A holder whose derive failed is refused (`stale = "deny"`).
return {
    id = "tfs_staff",
    permissions = { "kill" },
    stale = "deny",
}
