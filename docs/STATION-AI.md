# Station AI

Rank **Station AI** in Space Station preparation or take the open slot
on the late-join board. The job has one seat. You remain in a fixed,
damageable core while remotely driving a Cyborg. A person or a signed
model player can occupy that seat. The Laws tab gives the player three
directives. They guide behavior without enforcing it in code.

## First shift

Open `tests/maps/relay_workshop.ron` in a normal Space Station round.
The workshop contains a connected core, a camera, an access point with an android
shell, a working light and a broken one.

1. Find the faulty light under **Alerts**. Select its row for the socket
   condition and location. Read the deck number as well as the coordinates.
2. Use **Deploy** on the available Cyborg. The main scene and hands now
   belong to the shell. Minimize the console to clear space. On a larger
   station, check **Nearest repair** beside each available shell.
   **Deploy** shows the shell ID. When distances differ, **closest to a
   repair** marks the shortest distance, including ties, along the longer
   axis on this deck. Watch for obstacles. The pilot sees the ID, repair,
   distance and supplies. The suggestion follows the device until recovery,
   device loss, a deck change or recall. Redeploy to get another suggestion.
3. Pick up the light replacer on the floor with an empty hand. Stand beside
   the faulty fixture and use the held tool on it. Click a visible end
   of the fitting. The gap in a broken tube can select the floor. A charged
   replacer or a spare tube works on broken, burned out and empty sockets.
4. Check that the alert disappears. Under **Network**, select the fixture
   to confirm its condition and try its switch. **Recall** returns the
   controls to your core. The shell and its equipment stay where you left them.

The core wears a **Common radio pack**. Prefix speech with `;` to call
crew on Common. Reception depends on ordinary radio range and relays.
While driving, speech comes from the shell. Recall before reporting from
the core.

Fit a Common encryption key in a silent transceiver. It replaces a
blank key even with both sockets full. The blank drops on the tile.
Check the dashboard for a working channel before relying on the radio.

Select a fax to see its stocks. With an empty hand, Alt-click a loaded
paper bin to take the whole bin. A regular click takes a sheet for the
document drive. Use the bin or a toner cartridge on the fax to restock
it. With both stocks empty, replenish both.

For lights, radios and faxes, the pilot hint checks both hands. Switch to
the hand holding the supply before using it. A parked shell only shows the job.

**Nearest repair** considers socket, radio and fax faults anywhere on
the connected deck, including later alert pages.
It updates when a device changes or a shell returns. A recalled shell
keeps its equipment. Redeploy the same ID to resume a job. If the deck has no
repair calls, the shell remains available for manual patrols. Check
**Alerts** separately for air and power warnings.

## Console and authority

Every second **Network** lists online devices in the core's tree, including
locked ones. A firelock appears once, under its lowest reachable card address.
Select a row for the route, readings and operations. Each command rechecks
the device and card. A card on another tree grants no control or route.

**Cyborg coverage.** Cyan rails point to the nearest online hub on your deck
and tree. Dashed lines show other hubs in reach. Only visible hubs get lines.
With no alternative, the rails turn yellow and pulse every 1.4 seconds over
the last five tiles. Static grows from 10% to 50% of pixels, refreshing at
12 Hz. Reduced motion holds both effects steady. Leaving coverage returns
you to the core. A foreign hub cannot restore **Deploy**.

* **Alerts** lists new failures and hazards first. Page through them
  when several occur at once. A dangerous air sample beside a door
  calls for checking both sides before opening it.
  **Alert cleared** shows the last fault beside the current reading from
  the same device at the same address. The notice survives recall and
  lasts up to 45 seconds. Losing the connection removes the notice.
  Back at the core, use **Report on Common** once to read the displayed
  repair notice over your radio. The button disappears after use.
  Check missing devices in person. A power loss can disconnect them.
* **Cameras** lists live advertised feeds. A watch is a separate picture
  with its own field of view. It carries no sound, chat, inspection or
  context-menu access. **Stop watching** releases the feed.
* Switch lights, inspect sensors and operate connected restricted airlocks
  and windoors under the [door policy](scripting/controllers.md). Motors
  need power. Release the bolts before opening or closing. Check the live
  reading after a request. Crew keep their own access.
* Raise or reset a manual air alarm or select an available mode. A reset
  leaves sensor hazards in force. Locks, thresholds and programs stay local.
  Remote pipe controls use the alarm's allowed fields and live limits.
* Select a scrubber to see its service area and the names of its filters.
  Set the area or add and remove substances by name. At 16 selections,
  remove one before adding another.
* On an [area power and network box](power/area-boxes.md), check supply
  and battery readings before using the main breaker. **Open** cuts
  power. **Close** enables delivery if power is available. A trip
  requires local attention. Opening the breaker can disconnect your own
  network, take devices offline and leave the crew without life support.
* On a linked airlock button, **Request button press** asks the installed
  controller to handle a press. The controller uses the core's own
  engineering access and its usual interlocks. Check the door state after
  a request. A busy, unprogrammed or isolated controller may do nothing.
* Select a turbine core for a fresh `turbine.control` reading. Check
  shaft speed, output, integrity and temperature before switching or
  stepping intake (5 percentage points within limits). A disconnected
  assembly has no controls; a fast rotor can refuse a stop. Wait for the
  fresh reading ([turbine controls](power/steam-turbine.md)).
* Select a linked `research_server_rack` to adjust occupied bay AI shares
  over `research.rack`. Each order rechecks same-tree membership and a
  live hosted AI; the rack window always displays true share and changer
  MAC. With no AI on the rack's network, 100% routes to station points.
* **Research** displays the AI's Mind-carried unlock tree and `AI Points`
  balance (`lunatic/tfs:research.ai`), which follow the Mind across body
  changes. The Research Director may open the RD inspector on a linked
  `research_console` to see unlocks on the normal AI tree only (zero
  balances or affordable marks).
* Hardware without remote controls stays local; use a shell under its
  ordinary reach, access and movement rules.

The operator stays on the original core box (`access_point` or `apn`).
Losing the operator, shell, either box, card or route ends control.
The core and shell keep separate inventories and views.

## Commission a map

To offer **Station AI** in the lobby, on the late-join board or in **Playtest**,
mark one core tile with a positive-weight [`player_spawn`](MAP-MARKERS.md)
for `jobs = "ai"`. That tile needs exactly one `access_point` or `apn` fitted
with a `network_card`. Even a lone box needs this marker. General and fallback
spawns cannot seat the core.

For a Cyborg, connect the core box and a second fitted box to a powered
`network_router`. Power both boxes and place one unoccupied `android_shell`
on the second box's own tile at round start. It stays paired to that box as it
moves. Both boxes can serve ordinary devices. A separate router isolates its
devices. See the workshop and the engine's `docs/devices/mapping.md` for links.
For a damaged light, put `"broken"`, `"burned"` or `"empty"` before its properties.

## Local play

Follow [README](../README.md) for the debug binaries, stamped browser
bundle and pack assets in `target/web`. Set `LUNATIC_ENGINE` to an
absolute path if the engine is outside the sibling checkout.

```sh
node tools/station-ai.mjs --map tests/maps/relay_workshop.ron
```

Open the printed loopback URL. To play alongside Opal, build the engine's
`lunatic-llm` binary and add `--qwen4` to the command. Choose another job.
The OpenAI-compatible server at `http://127.0.0.1:8084/v1` must support
required tool calls. See the engine's `docs/model-player.md` for SSH
forwarding and profile admission. Use `--turns` to set the request budget.

With `--qwen4`, try `--network-order "Check the light at (6,3). Switch it off, verify and restore it."`
in the workshop. Supply one nonblank line of up to 512 UTF-8 bytes.
Until the first Cyborg deployment, Opal can use all connected device
commands and sees the core's visible UI text, including other panels
and the camera toolbar. It receives no camera images. The order cannot
limit Opal to one device. The server rechecks each command.
Deployment ends the order and restores the default repair instructions
and controls. Recall cannot restart the order. Chat cannot grant access.

The launcher renders `tools/station-ai.txt` at temperature 0.2. By default
Opal sees the console, scene, hands and incoming speech, with device
commands disabled. Only the pilot receives the physical action list.
The brief prioritizes safe repairs within eight tiles per axis on the
same deck. Opal should recall on recovery, use **Report on Common** and
combine **Deadly air detected** locations in a separate warning. Check
reports against live readings. The model can make mistakes.

Opal can prepare, browse, deploy for a repair and report a cleared alert.
Only humans can take a Cyborg on an idle patrol.
While piloting, Opal can press only **Recall**. Movement, examination and
ordinary hand tools require one `ai/pilot/repair` notice in the control tree.
Until the active hand is ready (`ai/pilot/apply`), `approach_or_interact`
offers visible movable targets only. The harness checks again before use
and each step. A hand swap requires a fresh observation before use.
Opal picks its own target and has no staff access.

For a visible target ID, `approach_or_interact` walks up to four steps or
uses the active hand within one tile per axis. For a paper bin, walk with
`approach`, then send `use_item` with `alt_primary`, the bin ID and its tile.
This tool needs `ai/pilot/lift_bin` (missing paper, active hand free, no
usable refill held). Choose a loaded bin. The harness offers adjacent
items with a disclosed `pick_up` action and rechecks it before sending.

After Ready, requests resume on assignment, 1.25 seconds apart.
Two identical UI refusals pause presses for one decision. A successful
`say` pauses that tool for one decision in the same view. After a lone
wait in a body, the client checks locally for up to 15 seconds. Changes
in chat, readings, scene or controls wake it without polling the model.

## Design references

Local `tgstation` reference (`assets/tg-revision`): AI core & shell
handoff (`code/modules/mob/living/silicon/ai/ai.dm:12-64,998-1069`,
`code/_onclick/ai.dm:9-50,84-87`, `robot/robot.dm:888-952`), AI radio
(`ai_say.dm:25-42`), and silicon alarm/breaker access
(`_air_alarm.dm:365-372`, `apc_main.dm:477-501`). Here the Mind stays in
the core (carrying its unlock tree) and uses live device-link routing.
