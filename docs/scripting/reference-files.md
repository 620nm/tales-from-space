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

## Guest analysis

`reference/scripts/.luaurc` declares `event`, `devices` and `mem` for Luau
analysis using [Luau's configuration format](https://rfcs.luau.org/config-luaurc).
It does not create runtime bindings. The host supplies those values as
documented in [controllers.md](controllers.md), and the guest returns its
result at the top level. Other guest hosts should declare their own analysis
globals in their source directory.
