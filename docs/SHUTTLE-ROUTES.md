# Shuttle routes

How to give a map berths for the [shuttles](SHUTTLES.md). The finished example is
[shuttle_yard.ron](../maps/shuttle_yard.ron): three pads, two of them turned, and
three terminals. How the ships are drawn and flown is in
[the ships themselves](SHUTTLE-SHIPS.md).

## What a service needs

Each service needs **two berths on one map**: `apron_x` on the ground and
`terminal_x` above, where `x` is its letter. Leave a letter out and the map has
no such service. With only one of its two sites the map is refused, or has no ship.

| Letter | Ships it tries, in this order | Starts at |
| --- | --- | --- |
| `a` | courier 7 × 11, liner 9 × 13 | `terminal_a` |
| `b` | liner 9 × 13, courier 7 × 11 | `apron_b` |
| `c` | tanker 7 × 11 | `terminal_c` |

The first ship that fits **both** sites is used. The list is
[the manifest](../content/regions/manifest.ron), which also puts the ship on the
map: leave `regions.designs` and `regions.placements` out of the map file.

The map needs a world with ground (`kind: Exact(terrestrial)` under
`environment`), one level below the ground (`levels_below_ground: 1`), and two
levels for each berth: a terminal on level 2 takes 2 and 3. In space there is no
ground, so build both berths as terminals. Like any map it needs a `player_spawn`
([map markers](MAP-MARKERS.md)).

## Making a berth

### 1. The rows

Choose the tile of the ship's **gate**, the center of its bow, and the way the bow
points. Any of the four ways will do, and the two berths may differ: the ship
turns as it lands, with everything aboard. Then let the tool write the rows:

```sh
node tools/maps/berth.mjs apron_b 12 24 0 north liner
node tools/maps/berth.mjs terminal_b 24 12 2 east liner
```

The words are the site, the gate's `x y z`, the way of the bow, and the ship whose
size the berth gets. `liner`, the largest, leaves a smaller ship
[room to grow](#how-far-a-ship-may-grow). It prints a site for `regions.sites`, and the structures and
cables for the lists of the gate's level. Paste them into the map file. A site says:

- `reference`: the gate. The hull extends aft from it.
- `facing`: where the bow points.
- `volume`: every tile of the ship's rectangle, for its deck and for its roof.
- `supports`: the tile below the gate, which must be able to carry weight.

No two sites may share a tile, supports included. Keep the map's own cables,
pipes, labels and furniture out of the volume.

### 2. The ground

**A pad on the ground** is the plain ground of the field around it, on both
levels: `(composition: ())`. People can then walk onto it, and snow lies on it. An
open cut there would refuse every step. Paint no blend on the tiles of a site: they take none.
In a snowy world a pad starts bare and collects snow from the first fall.

**A terminal in the air** is open on both levels: `(composition: (substrate: Open))`.
One level below, a deck of `station_base`, `grille` and `reinforced_window_pane`
carries the ship.

### 3. The gate

The bow touches the hall. The tool puts everything in its place. Seen with the
bow north, `R` being the gate:

```text
   hall    G =      generator, and a cable from it to the tile before the door
           . D C    gate door on the tile north of R, console to its east
   ship      R
```

The hall needs a floor under all of it. The parts are:

- **Door** (services A and B): an `airlock` with `"paint": "public_glass"` and
  `"bolted": true`. It takes its power from the cable on the hall side. The
  ship's hatch has a motor of its own.
- **Tank** (service C): a `stationary_tank` in place of the door.
- **Console**: a `berth_console` whose state is the name of the site, such as
  `apron_a`. Never place two with the same state.
- **Pane**: a `window_reinforced` on the ship's side of the console's tile, and of
  the tank's. Neither holds back air. Without the pane the hall is open to the
  outside whenever no ship is there, and whoever waits in it suffocates.

Turn the picture with the site: the console is always on the ship's starboard
side. It finds the way the ship lies from the door or tank beside it, so any
other place leaves the controls offline. Only consoles that come with the map
start a service, not one placed during a round.

### 4. Around it

- Seal the hall, with a roof on the level above, and give it air: floors painted
  in the editor bring their own. A bolted gate door holds the air when no ship is
  there. Light it with wall `light`s on a cable, and
  open ground with `floodlight` masts.
- A ship on its timetable flies through whatever stands in the way, other ships
  included. Place the pads so that their ways do not cross. Only
  [the yard's tool](#the-yards-tool) checks that, and only for the yard.
- A pilot can fly only where the whole ship is over the map, and gets the helm
  only there. A takeoff carries the ship 48 tiles over its bow, a landing begins 48
  astern. Leave 57 tiles of ground before the bow of the pad people will steer
  from: 48, and 9 for what the pilot sees. With less, the helm is
  refused for the seconds the ship is beyond the edge.

### 5. Tanks for service C

The tool names two blends that the map must have under `blends`:

```ron
"supply": (rows: [("crude_oil", 8000.0)], temperature_k: 293.15, amount: total),
"intake": (temperature_k: 293.15, amount: total),
```

With `unlimited` set, the supply never ends and the refinery never fills. Take it
out for tanks that run dry and fill up.

### 6. Trying it

Check the file first. From the engine's checkout, with the pack baked:

```sh
cargo run -q -p lunatic-server -- maps "$LUNATIC_PACK" --mode free_build \
  --web "$LUNATIC_PACK/target/web" --dir <directory of the map>
```

| It says | Then |
| --- | --- |
| `outside the site's reserved volume` | The site it names is too small for every ship of the service. |
| `unknown placement site` | The other berth of the service is missing. |

Then load the map as a new round in Free Build. A or C comes down by itself once you are in, and
B waits for its console.

| What you see | Then |
| --- | --- |
| At B, the courier comes where you expected the liner | One of the two sites is too small for the liner. |
| The controls are offline | A server that starts on the map warns of two consoles with one state and of a console without a gate, by tile. So does Validate in an editor connected to one. |
| The controls name the starboard side of the gate | The console stands on the wrong side of its gate door or tank. |
| "This world has no sky to fly in" | The world has no [sky aloft](SHUTTLE-SHIPS.md#the-flight-map-and-its-sky). |

## How far a ship may grow

People can [build onto a ship in flight](SHUTTLES.md#building-onto-a-ship). It
grows as far as it still fits **both** its berths, up to 9 × 13 tiles and two
levels. A berth as large as the hull leaves only the corners the hull does not
fill. A larger one leaves room for more, which is why pad A of the yard is 9 × 13.
If one berth is smaller than the other, the smaller decides, so no ship can be
built too big to land. The `region_moved` row of each launch says when a berth
limits its ship (`room`), and which one.

The limit is `fits` in `content/lib/shuttles/dispatch.luau`. A ship built onto past
its outline warns, counts down and blows snow as a 9 × 13 one.

A structure that cannot turn keeps a ship from a berth that faces another way.
So every structure whose side matters needs all four `facings`
(`tools/test-roster-facts.mjs` checks the roster).

## The yard's tool

`shuttle_yard.ron` is written by `tools/maps/shuttle-yard.mjs`. Change that
file and run it with node; it overwrites an editor save. It refuses pads whose
ships could meet in the air (`tools/maps/flight-lanes.mjs`).
