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
Whoever has either end in sight reads one line (`content/lib/shuttles/loose.luau`).
A gate without power holds nothing. The ship leaves and lands on time, and
its doors stay bolted until the power returns. The panel can still send it
on. During a flight a click at a berth reports progress.

In flight a hole in the hull can be bridged with rods, and what is built onto
the ship stays with it, on the way down and on every later trip. It can fill the
rectangle its berths have room for. A build past that is refused, and says so.

Sit on a jump seat for the ride. Takeoff and landing shake the cabin and
knock down anyone standing in it.

Use the cabin panel in flight to take the helm. The movement keys fly the
ship as seen from the cabin, and the panel has climb, descend, hold height,
stop and let go. The ship gains speed under a held key, keeps some way on
after it and never turns by itself. The panel shows the ship and the ground
from above, bow up as in the cabin. It stops at another ship, a wall or the
edge of the map; panel and consoles say why. A pilot climbs to 6 levels
at most: from the top of a map of four levels a ship higher up is no longer
drawn whole (`exterior.fade` in `content/capabilities.luau`), and the pilot
would lose sight of it (`HIGHEST` in `helm.luau`). Stepping
away, falling, leaving the round, closing the panel or losing its power
takes the hands off. The trip waits as long as somebody steers. Ten
seconds after the ship comes to rest with nobody at the helm it flies on
to its berth: straight up, across to where its landing begins, and down with
the whole warning (`content/lib/shuttles/helm.luau`, `course.luau`).

"Set down" lands a ship at rest right where it hovers, on level open ground,
never on a roof and never on a landing pad, its own included. The ground gets the warning, the crush and the blast of a
pad; a beacon nobody can see or take speaks for the place. People, loose
things and furniture make way. Walls, floors, the map's own ground and other
ships do not: if one is there when the ten seconds are over, the ship climbs
back up, says why, and its pilot has the helm again. Nothing else on the ground
stops it, and it needs no pilot any more. Down, it opens its hatch and stays, off any timetable, until its
panel sends it home or a berth's console calls it there. The consoles tell how
far off it lies (`lib/shuttles/set_down.luau`, `landing_site.luau`).

The engines are heard five seconds before a launch, at it and on arrival, up to 32 tiles away.

Nothing plugged in, linked or piped across the hull holds a ship: it comes
loose at the launch, and a pipe that waits at a berth joins the one it meets.
A refused launch is tried again every three seconds, without end.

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
and anyone under it, one level up too, is told to move. A striped outline of the
hull and a tone repeat at the pad until the ship is down. Inside it stand
DANGER and the seconds left, in tenths; after a refused landing they count to
the next try. Each warning is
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
A ship in flight is on another map, so the file lacks it and says so in its first
lines. A round on such a file gives the service a fresh ship at its first berth.
The next round starts a new tally, and the refinery drains the load it finds aboard.

## Mapping a route

Pads, terminals, ship designs, flight paths and roofs are for mappers:
[shuttle routes](SHUTTLE-ROUTES.md).

## Design references

The deck cues are from tgstation, under `_maps/shuttles/`: the courier's bow,
doors and rows (`arrival/arrival_box.dmm:2-31,57-97,138-272`), the liner's cabin
and engine bank (`emergency/emergency_box.dmm:2-45,349-612`), the tanker's hull
and machinery (`cargo/cargo_box.dmm:2-90,92-189`). Our hulls, panels, seat
and jacket are in [the original art](../assets/originals/art/shuttles/).
