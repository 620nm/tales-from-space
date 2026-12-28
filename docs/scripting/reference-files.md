# Reference files and preset disks

`reference/manifest.ron` maps stable IDs to packaged text files. An entry
owns the in-game stem and extension separately from its source path:

```ron
[
    (id: "airlock_controller", name: "airlock", ext: "disl",
        path: "scripts/airlock.luau"),
    (id: "airlock_instructions", name: "readme", ext: "md",
        path: "text/airlock.md"),
]
```

Paths are relative to `reference/`. They must stay inside that directory.
Every extension comes from `content/filetypes.luau`; text and source files
use the same mechanism. References are loaded as data, never as trusted
content modules.

An item, structure or machine can preload these files into its store:

```luau
files = {
    capacity = 737280,
    files = 112,
    seed = {
        { reference = "airlock_controller" },
        { reference = "airlock_instructions" },
    },
}
```

The reference supplies the name, extension and exact body. Do not combine
`reference` with inline `name`, `ext` or `body` fields. Store capacities,
duplicate names and registered filetypes are checked during loading.
Original seeds are fixed; copying one creates an ordinary editable file.
Use [laptop contact](../LAPTOP.md#contact-programming) to install a program
from a preset disk onto a host's store and load it into a program slot.

## Map files and store rows

A map places editable copies on one placement's own store, beside its seeds.
`"file.<id>": true` names a reference ID or a document in the map's own
`files` table, whose IDs may not repeat a reference ID; `"program.<slot>":
"<id>"` binds that copy to a program slot; `"media"` docks a disk
(the engine's `docs/map-properties/stores.md`):

```ron
files: {
    "welcome": (name: "welcome", ext: "md", body: r#"Hello, mapper."#),
},
structures: [
    (4, 3, "access_point", { "file.airlock_controller": true, "file.welcome": true,
        "program.controller": "airlock_controller" }),
],
```

`tests/maps/programmable_airlock.ron` opens its access point this way. A copy the
round edits or renames is the round's: the map export writes back only copies
still exactly as the map made them.

## Editing DiSL

Edit `reference/scripts/airlock.luau` or
`reference/scripts/firelock.luau` directly in a Lua/Luau IDE. They are the
guest sources themselves, with no enclosing string, escaping or generated
copy. The catalog gives them the in-game `.disl` extension. Saving a player
copy leaves the packaged reference intact.

## Blast doors and shutters

Install `barrier.disl` from the orange atmos stock disk in a powered access
point's `controller` slot, or map it with `"file.barrier_controller": true`
and `"program.controller": "barrier_controller"`. Join an `airlock_button`
and up to six powered `blast_door` or `shutters` endpoints to the same host.
The preset accepts any operator. Each press sends `toggle` to every linked
barrier. Set `TARGET` in the installed copy to `"open"` or `"close"` to bring
mixed starting states together. A seventh reachable barrier faults the
request before any orders go out.

A directly wired `loading_buttons` switch toggles the selected side and
checks the operator's access against that leaf. Both door types hold
position between orders and crush occupants when they finish closing.

## Air alarms and firelocks

Every `air_alarm` starts with [air_alarm.disl](../../reference/scripts/air_alarm.luau)
in slot `alarm`. Give the alarm a network card. Join it and the powered
firelock side to the **same direct hub**. A nested hub has its own room. A new
firelock comes with cards fitted in `device_link_1` and `device_link_2`.
The firelock's two network interfaces are named `side_a` and
`side_b` (map interface indices 0 and 1). Their reports stay separate. For
example, with access points at (3, 2) and (10, 2), alarms at (2, 1) and
(9, 1), and a firelock at (6, 1), map both named interfaces to distinct
direct hubs. Choose the named side when drawing each link.

```ron
links: [
    (3, 2, 2, 1),
    (3, 2, 6, 1, (child: Some((kind: Structure, index: 0, interface: 0)))),
    (10, 2, 9, 1),
    (10, 2, 6, 1, (child: Some((kind: Structure, index: 0, interface: 1)))),
]
```

The alarm checks its own tile and the tiles of its monitored vents, scrubbers,
sensors and drains every two seconds. Stock DiSL returns `firelocks = "close"`
on any hazardous reading and `firelocks = "open"` otherwise, alongside its
per-cause warnings. A warning or a manual alarm alone does not close a door.
Omitting `firelocks` abstains. Bad output falls back to the actual warnings.
Neither case supplies the clearance the stock door requires to reopen.

One online alarm requesting closure seals the room and starts one siren.
A clear releases doors the alarm closed only when every close request has
ended. A connected alarm that loses power after reporting a hazard keeps its
existing seals until it can report again, even after a temporary pry. Each
sweep retries after lost motor power, obstruction or motion. A clear leaves
manual closures alone.

Each firelock starts with a replaceable `firelock` program slot seeded with
[firelock.disl](../../reference/scripts/firelock.luau). No map file seed is
needed. The program reads alarm orders separately on each configured network
side and chooses the leaf's alarm seal. It closes on any dangerous side, holds
when a configured side is unknown or no side is configured, and opens only
when every configured side is clear. Unconfigured sides do not block a clear.
Replace the slot's source with an editable copy to change the policy. The
guest input and result contract is in
[controller guests](controllers.md#firelock-programs).

The glass `firelock` and opaque `firelock.heavy` crush occupants at closed
rest. The directional `firelock_edge` seals only its facing and does not
crush. All start open. A crowbar moves a door even without power. A primary
pry holds it open while the user stands beside it. A secondary pry gives at
least two seconds to cross before a standing hazard can close it again.

## Guest analysis

`reference/scripts/.luaurc` declares guest globals for static analysis using
[Luau's configuration format](https://rfcs.luau.org/config-luaurc). At runtime
each host supplies its own bindings. Air alarms provide `event`, `readings`
and `limits`. [Device controllers](controllers.md) provide `event`, `devices`,
`directory` and `mem`. Firelocks provide `networks`. Custom programs also get
machine-owned `mem` and one `mem` capsule for each present card. The stock
firelock program runs without memory capsules. Each guest returns its result at
the top level.
