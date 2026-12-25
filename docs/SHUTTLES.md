# Passenger flights and crude oil

Start the map as a fresh round. A separate editor preview posted into
an already running round cannot move regions.

Carry a command, engineering or supply ID, worn or in the other hand. The
controls refuse anyone else, but answer an examine (`content/lib/shuttles/controls.luau`).

Approach a berth console with an empty hand. Look for the blue A and
down arrow, the orange B and up arrow or the gold C and oil drop.
Examine it to check the route and the ship's current operation. A
passenger can also use the flight panel just inside the cabin, left
of the center aisle. The destination console announces incoming ships
and lets nearby viewers know when boarding or loading can begin.

| Berth | Initial service | Using the controls |
| --- | --- | --- |
| A · Arrivals | A courier leaves the upper terminal after 9 seconds. | Call the ship from the other end or dispatch the docked ship. |
| B · Departures | A larger liner waits at the surface. | Use the same controls from either terminal or aboard. |
| C · Crude oil | An empty tanker takes off after 19 seconds. | Start loading. The loaded trip, discharge and empty return are automatic. |

## The shuttle yard

[shuttle_yard.ron](../maps/shuttle_yard.ron) is ready to play in Free Build.
You start in the ground hall, facing both pads. The courier lands on A by
itself within thirty seconds. The liner waits at B for its console or panel.
B lies the other way round: its ship points south, at a room at the end of the
pier. The liner turns as it docks there, and the view of whoever is aboard with it.
The pads are open ground in the snow, and anyone outside can walk across them.
To stand outside, take an EVA suit and an oxygen tank from the racks at
the east end, open the tank's valve and use the glass lock beside them.
Edit `tools/maps/shuttle-yard.mjs` and run it with node to change the map. It
refuses pads whose ships could meet in the air (`tools/maps/flight-lanes.mjs`).

## Riding a shuttle

Walk through the glass gangway door and the double titanium hatch. Step
into the cabin and clear the thresholds. A manual passenger dispatch
starts the engines and allows 5.5 seconds for boarding. In the last
second and a half the gangway door and the hatch are ordered shut and bolted,
and they crush whoever stands in them: 20 brute to the chest and ten seconds
on the floor, as an airlock without its safeties does in tg
(`content/lib/door_crush.luau`). Whoever was in the hatch ends up in the
cabin, whoever was in the gangway back in the hall. The ship leaves on time,
however often the doors are opened again. A machine plugged in across the hull,
or a device linked to the ground, comes loose at the launch and never delays it.
A gate without power holds nothing. The ship leaves and lands on time, and
its doors stay bolted until the power returns. The panel can still send it
on. During a flight a click at a berth reports progress.

Sit on a jump seat for the ride. Takeoff and landing shake the cabin and
knock down anyone standing in it.

Use the cabin panel in flight to take the helm. The movement keys fly the
ship as seen from the cabin, and the panel has climb, descend, hold height,
stop and let go. The ship gains speed under a held key, keeps some way on
after it, never turns by itself, and shows what is below it outside. It stops at another
ship, a wall or the edge of the map; panel and consoles say why. Stepping
away, falling, leaving the round, closing the panel or losing its power
takes the hands off. The trip waits as long as somebody steers. Ten
seconds after the ship comes to rest with nobody at the helm it flies on
to its berth, with the whole warning (`content/lib/shuttles/helm.luau`).

The engines are heard five seconds before a launch, at it and on arrival, up to 32 tiles away.

The deck, its ceiling, the people aboard, their equipment and the cabin
air travel together. In flight they are on a map of their own, laid over the
map of the berths, where people outside see the ship and its shadow pass.
In the air there is one outcome, to land: on time, whatever stands or is
built on the pad, and whatever has broken aboard or at the gate. Should the
engine itself refuse the landing, the hull hovers and tries again every three
seconds. After three refusals that cannot pass by themselves, or ten that
can, it flies to its other berth. The controls say why and send it there at
once (`content/lib/shuttles/dispatch.luau`; the numbers are in `timings.luau`).
Ten seconds before a landing the destination console announces the ship,
and anyone standing under it is told to move. A striped outline of the
hull and a tone repeat at the pad until the ship is down. Each warning is
a `landing_warned` row in the ledger.

Whatever leaves a ship in the air, and its tow, lands on the highest thing below
or the nearest free tile, inside the map's edge. A body takes tg's harm for the
height: `(levels * 5) ^ 1.5` brute, five seconds down a level. In space it drifts
off from the station. Without room, people go to the ship's terminal and loose
things are gone. Each is an `overboard` row (`lib/shuttles/overboard.luau`).

Whoever is still under the hull is crushed, people shut in a locker included.
Their remains, their gear and any loose items end up beside the ship.
Lockers, machines, floors, walls and cables on the pad are destroyed. Each
death is a `crushed` row naming the ship, the pad and whoever ordered the
flight (`content/lib/shuttles/crush.luau`).
Watch from the windows at either end. What flies is the ship's own roof,
tile by tile, so a repair shows in the air. It rises for five seconds and
leaves over its bow. It comes in from behind and takes ten seconds to
settle. It looks larger the higher it is. The paths are
`content/regions/motions.ron`, `course.luau` flies them, and every duration of
a trip is in `content/lib/shuttles/timings.luau`.
The engines drive loose frost outward from the hull's own outline, on every
side open to the sky. A takeoff also carries away whoever stands within two
tiles of the hull. A landing moves nobody: whoever is under it stays there.
The numbers are in `content/wind_sources.luau`; `lib/shuttles/blast.luau`
starts the blast at a takeoff and six seconds before a landing. A sealed
concourse shelters its occupants. The cold world's HCN snow accumulates
in ten-second batches (`content/lib/cryo_sky.luau`).

## Tanker operations

The tanker has a bolted 1,000 L hold at the bow. The jacket banks flank
the central passage. A fixed transfer arm meets the bow at each dock.
The loader draws up to 250 L of liquid [crude oil](PETROCHEMISTRY.md)
per stroke. Each gold bar on the manifold marks 250 L aboard. Examine
the console for the exact contents and delivered total.
A partial load stays aboard. If the supply runs out, loading can resume
once the source has more oil. Use the console again to retry.

The tanker leaves the surface only with a full, sealed, uncontaminated load,
and the refinery only once its hold is empty. The hold is looked at on the
ground, before a launch and after a landing, never in the air: a load that
leaks or spoils in flight still lands, and the transfer stops there. Each
discharge credits the delivered volume. The next load waits for a new order.
A permanent supplier and refinery
can use `unlimited` stationary tanks with explicit `total` blends.
An empty blend makes the refinery draw off delivered cargo each
atmosphere pass. A finite supplier or receiver can run dry or fill up.

A live map export retains the berth and the vessel's authored starting blend.
A ship in flight is on another map, so the export lacks it. The next round starts
a new tally, and the refinery drains the load it finds aboard.

## Mapping a route

The pack chooses designs from [the manifest](../content/regions/manifest.ron).
Keep `regions.designs` and `regions.placements` out of the host source.
Under `regions.sites`, reserve two sites per service. Substitute
`a`, `b` or `c` for the final letter.

| Site | Purpose |
| --- | --- |
| `apron_a` | Lower berth. Its console keeps the trip |
| `terminal_a` | Upper berth |

Nothing is reserved above or between them. Each service flies on a map of its
own, `maps/ship_flight.ron`, which `content/lib/shuttles/ship_maps.luau`
installs under the sky of the berths' world
([Aloft](gamemodes/skies.md#aloft)). A ship without one waits at its berth with
its doors free, and the controls say so.

A site may face any of the four ways: the ship and all aboard turn as it
lands. Reserve two levels for each hull, with a
support directly below the reference. Use disjoint footprints,
including the foundations. A wall that stands in the path stops the ship in
sight of it; it still lands on time. The sites need not match: the surface pad
is solid ground, the terminal is open. Keep
fixed wiring, pipes, labels and furnishings outside the movable volume.
The engine's `docs/mapping/region-library.md` and
`docs/mapping/region-moves.md` describe admission.
One structure aboard that cannot turn keeps the ship from landing there, so
give every buildable one all four `facings` (`tools/test-roster-facts.mjs`).

Leave a surface pad as the plain ground around it, on both of its levels, so
people can walk onto it. An open cut there refuses every step. The ground one
level down is its support, and snow lies on it like on the rest of the field.
Lay the open terminal over grille and reinforced glass. A site's own cells take
no painted matter, so a pad opens bare and the first ten-second batch covers it. Light a hall with wall `light`s on a cable, as in the shuttle
yard, and open ground with `floodlight` masts.

The reference is the center tile of the bow, and the deck extends aft from
it. The directions below are for a site that faces north; turn them with any
other. Both passenger routes try the 9 × 13 liner first and the
7 × 11 courier second. Both sites must fit. The tanker needs 7 × 11.
The deck and ceiling are in the individual files under
[`content/regions/`](../content/regions/). The portable
[`cargo_box.region`](../designs/cargo_box.region) remains an independent
editor example.

Place one `berth_console` one tile east and one north of each endpoint
reference, in the state that names its site, such as `terminal_a`. Place an `airlock` painted
`public_glass` with `bolted` set one tile north of the reference on
passenger routes, or a
`stationary_tank` there for C. The console finds which way the berth faces
from that door or tank. The apron's console owns the trip, and the panel and
the other console refer to it. The panel, hatch and hold are found by their
cells in the ship's design (`content/lib/shuttles/berths.luau`): a new
passenger hull needs a row there. Power the gangway door from the north. The ship's hatch has its
own motor driving both halves together. A sealed, breathable concourse
with windows lets passengers watch with the doors shut.

## Roofs

From above a ship is its ceiling level, plus the engines and tanks no roof
covers. Each design has a titanium rim, a cockpit canopy at the bow and
louvers over the engines. The rest names the ship:

| Ship | Told by |
| --- | --- |
| Courier | one blue chevron pointing at the bow |
| Liner | three orange stripes and two rows of round skylights |
| Tanker | a narrow spine with two oil drops between open tank banks |

The markings are the `hull_*` decals (`content/compositions.luau`), drawn in
[hull_marks.aseprite](../assets/originals/art/shuttles/hull_marks.aseprite).

## Design references

The deck cues are from tgstation, under `_maps/shuttles/`: the courier's bow,
doors and rows (`arrival/arrival_box.dmm:2-31,57-97,138-272`), the liner's cabin
and engine bank (`emergency/emergency_box.dmm:2-45,349-612`), the tanker's hull
and machinery (`cargo/cargo_box.dmm:2-90,92-189`). Our hulls, panels, seat
and jacket are in [the original art](../assets/originals/art/shuttles/).
