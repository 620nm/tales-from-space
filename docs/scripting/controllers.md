# Device controller guests

`content/lib/controller.luau` bridges a host's `controller` program slot and its
device network. This **device controller** is unrelated to the engine's
`Principal::Controller` ([TERMS.md](../TERMS.md)). The [airlock program](airlocks.md) is one consumer; its
sequencing and permission policy live in its own reference source.

## Firelock programs

A firelock's `firelock` slot runs once per leaf after its network sides are
sampled. It is separate from the device-controller `controller` slot. The
guest receives no `event`, `devices` or `directory` globals. `networks` is an
ordered array of side rows `{ id, name, status, alarms, parent?, mem? }`. `id`
is the stable `side_a` or `side_b` interface id, `name` its declared label and
`parent` the linked network MAC. `status` is
`danger`, `clear`, `unknown` or `unconfigured`. The `alarms` table maps alarm ids to
their latest `open`, `close`, `abstain` or `unknown` report. A custom program
receives each present card's private `mem` on its row and a machine-owned
global `mem`. The exact stock program runs without either capsule. Capsules
read with `mem(key)`, write with `mem(key, value)` and delete with
`mem(key, nil)`. Writes report success. The store moves with its card. Use
the live status to drive the door and remember only definite reports.

```luau
for _, side in networks do
    if side.mem and (side.status == "danger" or side.status == "clear") then
        side.mem("danger", side.status == "danger")
    end
end
```

`danger` means at least one online, powered alarm on the live side currently
answers `close`. `clear` means the live side has at least one online, powered
alarm and every alarm currently answers `open`. An offline, unbound or
unanswered alarm makes a configured side `unknown`. A side is `unconfigured`
before its first network join or after deliberate release. A missing card
leaves the side `unknown` until reconnection. During an outage, a remembered
close preserves the existing seal without starting a new one.
Reports from separate sides are never pooled.

Return `"close"` when any side is dangerous, `"hold"` when a configured side
is unknown or no side is configured, and `"open"` only when every configured
side is clear. Unconfigured sides do not block opening. A custom guest can
return `nil` for no actuation. A close sets the alarm latch and closes the
leaf unless a pry holds it. An open releases that latch and reopens only a
leaf closed by the alarm. `hold` and `nil` preserve the current seal. An empty
or throttled slot has no actuation. A guest fault or invalid result holds the
seal. If the host cannot open a required memory store, the guest does not run
and the leaf holds. The replaceable stock source and map seeding are in
[reference files](reference-files.md#air-alarms-and-firelocks).

## Inputs

The guest receives `event`, `devices`, `directory` and persistent `mem`.
`devices` lists only live, reachable direct members with their address, kind,
class, coordinates, native door or vent readouts, and directional `air`
sense samples. If two cards share this parent, the lowest reachable MAC
represents the device so a toggle acts once. Kinds are `door`, `vent`,
`button`, `sensor` and `belt`. Doors and vents self-sense through `air`. A bare
air-sensor endpoint arrives as `sensor`. A floor drain or scupper (class
`drain`) is never listed. A conveyor belt somebody joined to the host by hand
carries `belt = { running, reversed, seconds }`. `directory` is a separate,
bounded whole-tree list of advertised `{ mac, service, name }` rows, so a
service behind another member remains discoverable without becoming a guest
handle. An address identifies a member; the host does not resolve arbitrary
addresses into world capabilities.

Blast doors and shutters report `kind = "door"` and `class = "barrier"`.
The [barrier program](reference-files.md#blast-doors-and-shutters) uses both
fields to leave other doors on the same host alone.

Events are boot knocks, button requests, door completions, pressure completions,
addressed service deliveries/replies, send outcomes and bounded timeouts.
A fresh host knocks once with `kind = "boot"` and the engine's own `origin`
(`map` for a placed host, `built` for an assembled one). A map's edges are
sewn after the knock, so a commissioned host meets an empty room and probes
again on its first press. A button
supplies `engineering`, a verified access check on the clicking actor. Every
admitted press reaches the guest's permission policy, including repeats and
interruptions. Service reply tokens remain native opaque values; guests use
the authenticated event and their own bounded state rather than payload
correlation fields.

## Who a door answers to

An installed program can open a leaf that the person pressing its button
cannot open by hand. The panel lock and host access govern installation.
The device checks the sender against its linked parent and validates the
commands before dispatch. The door's `access.permission` event carries
no host identity. Airlocks, windoors, firelocks and barriers accept actorless motor
orders. Named actors normally need the leaf's access.

* Blast doors and shutters ignore bumps and bare hands. A wired
  `loading_buttons` press requires both the switch's one-order grant and
  the operator's access to the selected leaf.
* [Firelocks](reference-files.md#air-alarms-and-firelocks) have class
  `firelock` and ignore bumps and bare hands. A standing alarm can reclose
  a leaf after a controller opens it.
* A manual windoor order can use a configured free side along the
  leaf's axis. A person on the anchor tile uses the reverse direction.
  A bump gets no side grant.
* The [Station AI](../STATION-AI.md) console can authorize one motor or
  latch order after checking the operator, uplink and selected endpoint.
  The leaf checks the core, tick and operation. A latch order must also
  match the request ID, latch name and intended state. The console clears
  that grant immediately after issuing the order.

Damaged windoors deny every ordinary order.

Windoors, firelocks and barriers accept open, close and toggle orders. A well-formed bolt or emergency
order for a missing latch returns `success = false` and `reason = "unsupported"`
from that device. Other orders in the cycle proceed. The controller receives
its original request ID even though the receiver separates guest orders
from clicks and timed closes.

Only a successful bump opening starts a wait, measured from motor rest.
A leaf that admits an empty set of grants in its own access realm waits
eight seconds. A restricted leaf waits five. A controller open on a powered,
idle leaf supersedes the wait even if the leaf is already open. A controller
close retires the wait at successful rest. Obstruction or power loss preserves
the original deadline. After it falls due the leaf retries once per second.

`sim.access.check` is a plain read of the default answer and never runs a
subject's `access.permission` override. A pack that wants the full answer
calls its own policy function.

## Outputs

Return `{ commands, status?, timer?, replace?, accepted? }`. Each command
names `mac`, a bounded correlation `id`, and an operation:

| Operation | Fields |
| --- | --- |
| `open`, `close`, `toggle` | no extra fields |
| `bolt` | `bolted` boolean |
| `emergency` | `emergency` boolean |
| `vent` | `on`; while on, `direction = "fill" \| "drain"`, `target` kPa |
| `belt` | `running` boolean, optional `reversed` boolean; answers nothing |
| `watch` | `target` kPa, `comparison = "at_least" \| "below"`, `seconds` |
| `service` | `to` advertised MAC, `service`, portable `payload`, `request` boolean |

`status` is `idle`, `working`, `denied`, `fault` or `failsafe`. `timer = { id, seconds }`
replaces the host deadline, `timer = false` cancels it, and omission leaves
it alone. Guest durations are seconds, above zero through 60; the bridge
ceiling-converts each once at the trusted boundary, so a deadline never
fires early at any tick rate, and keeps absolute due ticks in tick units.
Correlation IDs are nonempty strings of at most 64 bytes.

`replace = true` discards unsent plans from an earlier request.
`accepted = true` advances the host's duplicate watermark for that button.
Authoritative press sequences are tracked per sender, so a newer packet
from another button cannot erase an older admitted press. Denials do not
advance the watermark. Cancelable task identities permit an edited guest
to replace a deadline with an earlier one without polling.

`toggle` reads the receiving door's state when it handles the order and issues
an ordinary open or close operation. Its completion reports that resolved
operation with the original request ID, so guest policy does not depend on a
possibly stale `devices[].door` snapshot.

## The turbine service

The steam turbine's `steam_core` advertises `turbine.control` in
`directory`. A `service` command to one carries
`{ op = "status" }`, `{ op = "start" }`, `{ op = "stop" }`,
`{ op = "set_intake", intake = <fraction> }`, `{ op = "connect" }`, or
`{ op = "disconnect_client", client_mac = <mac> }` (with optional client/actor
metadata for consoles and laptops); ask with `request = true`. The reply
arrives as a service event whose payload is `{ kind = "turbine.status", op, ok,
reason?, revoked?, privileged?, status?, clients?, history? }`: `status` holds
`connected`, `active`, `rpm`, `power_w`, `integrity`, `max_rpm`,
`max_temperature_k`, `intake_k` and `intake`, and a refused request names its
`reason` (`running`, `not_running`, `not_linked`, `wrecked`, `too_fast`,
`revoked`, `unauthorized`). The rotor derives sender trust strictly from the
live sender entity's prototype (so DiSL controllers cannot spoof embedded
consoles, laptops or silicons) and answers senders on its own hub (plus
network-wide silicon laptops). A refused send replies
`ok = false, reason = "unreachable"` in the same shape.

## Delivery and limits

Plans contain at most six commands and at most one `service` command. The bridge validates the complete plan
before queuing it. Ordinary device commands are sent to their direct member;
`service` commands are sent by the controller host after the same whole-plan
validation, while native link authorization rechecks the live tree and
advertisement. Each device independently validates commands addressed to it
and requires the emitter to be its current parent. Host fault-stop envelopes
can address all 64 direct children; each device still validates at most six
addressed commands.

`content/lib/device_queue.luau` paces real messages with one task and at most
four queued packets per sender. Button and completion packets batch up to
sixteen events; excess button requests receive a busy refusal. Its sleeps
are transmission deadlines, not per-tick polling.

Completions return through the same network. Correlate request identity and
operation; unbolting is not a motor completion. A malformed or faulted guest
stops reachable vents and reports a fault. The bridge adds no sequencing
interlock. Guest policy remains editable while native power, bolts and
physical obstruction checks remain authoritative.
