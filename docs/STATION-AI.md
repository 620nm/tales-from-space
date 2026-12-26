# Station AI

Rank **Station AI** in Space Station preparation or take the open slot
on the late-join board. The job has one seat. You remain in a fixed,
damageable core while remotely driving a Cyborg. A person or a signed
model player can occupy that seat. The Laws tab gives the player three
directives. They guide behavior without enforcing it in code.

## First shift

Open `tests/maps/relay_workshop.ron` in a normal Space Station round.
The workshop contains a connected core, a camera, a relay with an android
shell, a working light and a broken one.

1. Find the faulty light under **Alerts**. Select its row for the socket
   condition and location. Read the deck number as well as the coordinates.
2. Use **Deploy** on the available Cyborg. The main scene and hands now
   belong to the shell. Minimize the console to clear space. On a larger
   station, check **Nearest repair** beside each available shell.
   Each Deploy button shows the shell ID. When the distances differ,
   **closest to a repair** marks the shortest listed distance, including
   ties. This counts tiles along the longer axis on the same deck.
   Check for obstacles and hazards as you go.
   The pilot sees the shell ID, repair, distance and required supplies.
   You can still pilot the shell freely. The suggestion follows the
   same device as you move. It ends on recovery, loss of the device,
   a change of deck or recall. Deploy again to pick up a new suggestion.
3. Pick up the light replacer on the floor with an empty hand. Stand beside
   the broken fixture and use the held tool on it. A spare tube works on
   an empty socket.
4. Check that the alert disappears. Under **Network**, select the fixture
   to confirm its condition and try its switch. **Recall** returns the
   controls to your core. The shell and its equipment stay where you left them.

The core wears a **Common radio pack**. Prefix speech with `;` to call
crew on Common. Reception depends on ordinary radio range and relays.
While driving, speech comes from the shell. Recall before reporting from
the core.

A silent transceiver with no active channel needs a working radio key.
Use a Common encryption key on the transceiver. Blank keys count
as occupied sockets. The replaced blank drops onto the machine tile. The dashboard reports a
working channel after the swap. An already keyed unit keeps its channels.

A fax can run out of paper or toner. Select it to check its supplies.
With an empty hand, Alt-click a loaded paper bin to pick up the whole
bin. A normal click takes a sheet. Use the bin or a toner cartridge
on the machine. If both stocks are empty, replenish both.

**Nearest repair** considers socket, radio and fax faults anywhere on
the connected deck, including later alert pages.
It updates when a device changes or a shell returns. A recalled shell
keeps its equipment. Redeploy the same ID to resume a job. If the deck has no
repair calls, the shell remains available for manual patrols. Check
**Alerts** separately for air and power warnings.

## Console and authority

The console refreshes each second. **Network** pages through the online
nodes on the uplink's connected device tree. The AI can see locked devices
in its inventory. Select a row for its address, route, readings and
available operations. The server checks the selected device again for
each command. An address grants no access to a separate tree, disconnected
hardware or a replacement at the same address.

* **Alerts** lists new failures and hazards first. Page through them
  when several occur at once. A dangerous air sample beside a door
  calls for checking both sides before opening it.
  **Alert cleared** shows the last fault beside the current reading from
  the same device at the same address. The notice survives recall and
  lasts up to 45 seconds. Losing the connection removes the notice.
  Power loss can take a device off the network. Check missing devices in person.
* **Cameras** lists live advertised feeds. A watch is a separate picture
  with its own field of view. It carries no sound, chat, inspection or
  context-menu access. **Stop watching** releases the feed.
* Switch working lights, inspect sensors and operate supported atmospheric
  controls. The core can operate connected restricted airlocks and windoors
  under the [door policy](scripting/controllers.md). Bolts still hold,
  motors need power and crew keep their own access. Check the live door
  reading after a request.
* The AI can raise or reset a manual air alarm and select an available
  operating mode. The local panel stays locked if it was locked. A reset
  leaves hazards detected by the sensors in force. Thresholds, programs
  and hardware access stay at the alarm. Remote pipe adjustments use
  the same allowed fields and live bounds as the alarm controls.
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
  the shaft speed, output, integrity and temperature before operating
  the switch or changing intake. Each intake button moves the regulator
  by five percentage points within its limits. A disconnected assembly
  has no controls. A fast rotor can refuse a stop. Wait for the new
  reading and check the actual operating state after each order.
  [Turbine controls](power/steam-turbine.md) describes the interlocks.
* Hardware without a remote operation has an inventory entry. Physical
  operations and local-only data stay at the device. Use the shell for
  local work under its ordinary reach, access and movement rules.

Shell input uses the engine's remote-control path. A session must still
occupy the original core on the uplink tile. Both endpoint addresses and
entities must stay online in one tree. A severed link, replaced network
card, incapacitated operator or lost remote body ends control. The core
and shell keep separate inventories and local views.

## Commission a map

Use the [marker rules](MAP-MARKERS.md) for the job and the engine's
`docs/devices/mapping.md` for edges. Start with an installed, powered
`network_router` with a network card. Connect a `station_ai_uplink` and
a `cyborg_relay` as hubs. Both include their own network interface.
Put one unoccupied `android_shell` on the relay tile at round start. Each
relay pairs with one eligible shell there. Moving elsewhere after pairing
does not change that assignment.

Attach access points, area power nodes and their devices to this tree
as appropriate. A separate router isolates its devices. The workshop
illustrates the authored links, electrical supply and placements.
A light structure accepts `"broken"`, `"burned"` or `"empty"` as its
initial state before the placement properties.

## Local play

Use the engine and pack builds described in [README](../README.md).
Build the engine's `lunatic-llm` binary as well for model play. The
launcher uses prebuilt debug binaries, a stamped browser bundle and
the pack's current web assets under `target/web`. The launcher finds a
sibling engine checkout. For a different checkout, set `LUNATIC_ENGINE`
to its absolute path.

```sh
node tools/station-ai.mjs --map tests/maps/relay_workshop.ron
```

Open the printed loopback URL. To play alongside a model, provide an
OpenAI-compatible Qwen4 server on loopback and use the model flag.

```sh
node tools/station-ai.mjs --map tests/maps/relay_workshop.ron --qwen4
```

The default endpoint is `http://127.0.0.1:8084/v1`. See the engine's
`docs/model-player.md` for SSH forwarding, profile admission and budgets.
The launcher requests a temperature of 0.2 for this player and supplies
`tools/station-ai.txt` as its instructions. Individual decisions can vary.
The endpoint needs to support required tool calls. At the fixed core
the model can edit fields, press buttons, speak and wait. In the shell
it can press buttons, move, examine, handle tools and wait. The
launcher reserves text entry and speech for the core, where the Common
radio is fitted. A human pilot keeps the usual shell controls. The
model sees which body it controls each turn. After two identical
button refusals in a row, the launcher withholds the button tool for
one decision. This gives the player a chance to report or wait after
a successful recall.

The default model brief prioritizes equipment within eight tiles on
each axis of an available shell on that deck. Human pilots can travel
farther. After recall, the brief asks Opal to report the matching
**Alert cleared** line on Common. It asks for help with distant or
blocked work and reserves air warnings for a separate call based on
a current **Deadly air detected** row. Model reports can be wrong.
Check the device and location against the live readings.

The model uses the delivered interface and disclosed scene. It receives
no server ledger or privileged controls. The two players have separate
identities. Let the model take the AI seat and choose another job.
For hand use, the model chooses a visible target with
`approach_or_interact`. If the object is already within one tile on
each axis of the same deck, the shell tries to use its active hand.
Otherwise it walks up to four ordinary steps and stops. The model
must check the new view and choose the target again to use its hand.
For a special gesture such as picking up a paper bin, `approach`
just walks. The launcher waits 1.25 seconds between decisions so the
console can refresh. After a lone wait in a body, the client keeps
checking locally for up to two minutes. New chat, a changed reading,
movement or another change in view wakes it for a decision. An
unchanged check uses no model request. Use `--turns` to change the
request budget.

## Design references

The local reference checkout pinned by `assets/tg-revision` supplies the
station AI concepts in `code/modules/mob/living/silicon/ai/ai.dm:12-64`
and `code/_onclick/ai.dm:9-50,84-87`. The shell handoff draws on
`ai.dm:998-1044,1064-1069` in that AI directory and
`code/modules/mob/living/silicon/robot/robot.dm:888-911,928-952`.
Here the game keeps the Mind in the core and uses a live device connection
for access to the remote body. For radio use see
`code/modules/mob/living/silicon/ai/ai_say.dm:25-42`. Silicon access to
alarms and breakers follows
`code/modules/atmospherics/machinery/air_alarm/_air_alarm.dm:365-372`
and `code/modules/power/apc/apc_main.dm:477-501` with this game's network
membership and hardware checks.
