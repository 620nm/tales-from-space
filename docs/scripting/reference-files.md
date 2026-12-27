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

Edit `reference/scripts/airlock.luau` directly in a Lua/Luau IDE. It is the
guest source itself, with no enclosing string, escaping or generated copy.
The catalog gives it the in-game `.disl` extension. Saving a player copy
changes that copy; it does not rewrite the packaged reference.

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
firelocks to the **same direct hub**. For example, with an access point at
(3, 2), an alarm at (2, 1) and a firelock at (6, 1), the map uses
`links: [(3, 2, 2, 1), (3, 2, 6, 1)]`. A nested hub has its own room.

The alarm checks its own tile and the tiles of its monitored vents, scrubbers,
sensors and drains every two seconds. Stock DiSL returns `firelocks = "close"`
on any hazardous reading and `firelocks = "open"` otherwise, alongside its
per-cause warnings. A warning or a manual alarm alone does not close a door.
A custom program can omit `firelocks` to leave control to others. Bad output
falls back to the actual warnings without issuing a door order.

One online alarm requesting closure seals the room and starts one siren.
A clear releases doors the alarm closed only when every close request has
ended. A connected alarm that loses power after reporting a hazard keeps its
existing seals until it can report again, even after a temporary pry. Each
sweep retries after lost motor power, obstruction or motion. A clear leaves
manual closures alone.

The glass `firelock` and opaque `firelock.heavy` crush occupants at closed
rest. The directional `firelock_edge` seals only its facing and does not
crush. All start open. A crowbar moves a door even without power. A primary
pry holds it open while the user stands beside it. A secondary pry gives at
least two seconds to cross before a standing hazard can close it again.

## Guest analysis

`reference/scripts/.luaurc` declares guest globals for static analysis using
[Luau's configuration format](https://rfcs.luau.org/config-luaurc). At runtime
each host supplies its own bindings. Air alarms provide `event`, `readings`
and `limits`. [Controllers](controllers.md) provide `event`, `devices`,
`directory` and `mem`. Each guest returns its result at the top level.
