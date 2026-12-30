# Staff tools

Open BWOINK for **Live station**, **Cases** and the tools your grants allow.
Account profiles open from identity cards showing an avatar, username and server role.
Character name, Mind, body, job and antagonist state remain distinct.

[Configured owners](OPERATORS.md#first-launch) can open another player's
account profile and choose **Grant control** or **Revoke control**. The
stored `control` grant (`engine.staff.control`) permits inspection, world
edits, case work, participant controls and server settings. A separate
`observe` grant allows read-only inspection and survives revocation of
`control`. Enter staff mode to use the live controls. A world hold blocks
participant actions and settings requests.

Live station is the current game world with an independent staff camera.
The inspector offers input Freeze, temporary Drive and Delete alongside
this pack's own body actions (`content/access/tfs_staff.luau`): Restore
(`content/lib/staff_actions/body_restore.luau`, `tfs_staff.restore`), Kill
(`content/lib/staff_actions/body_kill.luau`, `tfs_staff.kill`) and Gib
(`content/lib/staff_actions/body_gib.luau`, `tfs_staff.gib`, backed by
`content/lib/body_ops.luau`). Each pack action button shows only to a
profile granted its word, and the panel shows the action's done, declined or
refused answer. Property editors show supported writable
state and distinguish derived readouts. Spawn preparation, Move and Duplicate
use authoritative live operations rather than local editor undo.

Create case and Attach to case are available from any typed inspected subject.
Creation anchors the exact subject's recorded history and discovers handlers
as context. Participants' unrelated histories enter evidence only when their
account or Mind is explicitly attached. Cases show unified history, notes,
warnings and account-specific outcomes. Recording an outcome alone leaves
access unchanged.

Staff contact uses the original `sound/effects/adminhelp.ogg` from the reference
checkout through the `bwoink` sound key. Incoming message delivery triggers the
sound once; opening history and repainting do not. Its source SHA-256 is
`f83e661f5dddfb5e2035ffa27c54d0110c1aab9a25dc9ba23e2c0bd859350e33`.

Open conversations refresh after committed player replies and delivery
receipts. The newest 16 messages appear first, with older history available
through pagination. Refresh messages rereads history without resending text.

Every round keeps one durable log of every row the engine announces:
`content/ledger.luau` declares the `audit` stream (`scope = "round"`, the
`all` group), so each round's segment is the whole audit and replay record
of that round, genesis included. Nothing else is declared durable. The
engine's `docs/ledger/streams.md` owns the roster, segment and retention
contracts.

The engine's `docs/STAFF.md` owns authority, control and audit contracts.
This pack owns workspace composition, labels and content-specific behavior.

Inspect staff fixture captures at 1024×768, 1366×768 and 1600×1000 using the
engine's UI lab. A connected station capture checks that the canvas remains
readable and staff operations affect real entities. See [UI workflow](UI.md).

## Participant access

1. In **Cases**, open a case for review. To start one, select a connected
   profile and session in **Participant access** and use **Create case**.
   This also works for a participant waiting for a Mind. Use **Browse all cases**
   and **Next cases** to reach an older or offline case. The open case stays
   pinned as you page. The filter applies to the current page.
2. In the open case, select the connection or an offline profile from the
   case. Search by name, profile key or session ID. Paging preserves the
   exact selection. Check full IDs when labels look alike. Only a listed
   session can be removed. A profile missing from a partial session list
   might still be connected.
   For removal or refusal, give a visible public reason of up to 160
   characters. The player sees this reason. Use **Private case note**
   and **Save note** in the case inspector for private details.
3. Choose an action below. Review the profile, case, effect and any session
   or duration. Select **Confirm decision** and wait for the receipt. If
   the session changed, select it again and review the new target.

| Action | Effect |
| --- | --- |
| **Remove** | Disconnect the reviewed session. The player can reconnect if the current join rules allow it. |
| **Timed refusal** or **Refuse until lifted** | Replace that profile's refusal and disconnect current and pending sessions. Timed refusals take a positive whole number of minutes. Refusals survive a restart. |
| **Lift refusal** | Clear the stored refusal. This succeeds even if it has already expired. The [join rules](OPERATORS.md#join-and-shift-settings) still apply. |

**A refusal blocks one profile.** The same person can create another.
For a known group, enable the allowlist. The server checks owner immunity
on every removal and refusal, including when the desk has no role for the
profile. Verify enforcement with a second, ordinary profile on the
authenticated server. A development HTTP pair makes everyone an owner.
After removal, reconnect with the same profile. After refusal, expect
the public reason and no automatic retries. Lift the refusal to restore
eligibility.

If a receipt is late, use **Check case history** before acting again.
Each history list keeps the latest 1,000 distinct records loaded. Use
**All records** to reload the beginning of a case and follow further pages.
If another view takes the reply slot, **Stop waiting** releases the local
wait. The server may already have completed the action. Look up the result
before trying again.
**Access decisions** shows the event for a successful action or the error
for a failure. Pending and unknown results remain unconfirmed. The timeline
records past decisions, so a later expiry or lift can change who can join.

## Server settings

Open **Server settings** in active BWOINK. Search by key or description
on the current page and page through further matches. Choose a setting,
edit **New value** and select **Set value**, or select **Reset override**.
Enter the allowlist as a JSON array of profile keys.
Review the change and **Confirm**. Wait for the receipt before changing
tools. **Refresh** reads the winning value. **Pending** marks a change
that takes effect next round.

By default a new value lasts until restart and a reset removes that
temporary override. Select **Update the saved override** to save across
restarts or to clear both overrides on reset. See [operator settings](OPERATORS.md#join-and-shift-settings)
for defaults and precedence.

## Observing

Staff whose account holds `engine.staff.control` get an observe panel
in both modes (`content/lib/observation/observe.luau`). Leaving spawns an `observer`
body (`content/bodies/observer.luau`) on their tile and moves their own
Mind into it; returning moves it back and removes the observer. Name, job and
memory stay with the Mind throughout (the engine's
`docs/control/seat.md`). The body left behind stands where it was.

The observer's `drift` lens sees concealed bodies through walls, while its
`concealed` fact keeps ordinary player lenses from receiving the observer's
row. A revoked observer with no living body to return to stops on the
`retired` lens; the observer remains concealed. Human corpses use the
`departed` lens, which hears plane speech while preserving Mind memory. The
mod requests `wide_view` for these lenses, and the default modlist approves
it; staff still need `engine.staff.control` to use the observe panel.

The observer plans use the `spectator` crossing to move through walls, leave
occupancy and targetable acts empty, and set `mass = false`. Their
`acts = false` setting disables doors, pickup, pull and machine screens. The
participant observe panel still handles the return trip. Living observation
uses the `room_observation` lens for ordinary sight and hearing without
writing to Mind memory.

For an event, the pack can show a concealed observer to chosen players by
using `sim.body.set_facts` to give only their bodies a granted lens that sees
concealed bodies; restoring each plan lens withdraws those views. Clearing the
observer's `concealed` fact with `sim.body.set_facts` shows it to every player
in range; restoring that fact withdraws those views. The gate exercises both
reversible routes in copied spec packs through [the selected-viewer spec](../tests/fixtures/observer-lens/selected_viewer.luau)
and [the concealment spec](../tests/fixtures/observer-lens/clear_concealed.luau).
This stage does not support showing selected concealed bodies to only selected
viewers; per-group visibility requires concealment classes.

- A disconnect changes nothing: a staff member who reconnects while
  observing is still the observer and is offered the way back.
- A left body that is gone, dead or ridden by someone else cannot be
  returned to: the observer stays and the panel says so.
- Only a live, animate body can be left: a corpse, or the engine's
  reconnect viewpoint over one, spawns nothing.
- The way back needs no grant. A revoked grant takes effect within two
  seconds, the modes' sweep period: any press of the panel, any reconnect
  while observing, or the sweep sends the observer home, and the panel
  closes there. With no living body to go home to, the sweep stops the
  observer instead (a dead body, the panel closed): the player is then
  any dead player of the mode, under its respawn policy, and the sweep
  removes the stopped observer once nobody rides it.
- A grant made mid-round shows the panel at the next connect.
- Specs: `tests/rounds/observe_free_build_test.luau`,
  `tests/rounds/observe_station_test.luau`,
  `tests/rounds/observe_refusals_test.luau`,
  `tests/rounds/observer_settings_test.luau`.
