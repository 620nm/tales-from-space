# Shuttles

Three services fly between the ground and an upper terminal. A ship is real all the way: walk about in it, steer it,
build onto it, fall out of it, be killed under it. To put berths on a map, read
[shuttle routes](SHUTTLE-ROUTES.md).

| Service | Console | What it does by itself |
| --- | --- | --- |
| A · Arrivals | blue A, down arrow | Starts at the upper terminal. Leaves it once, 9 seconds after the first person is in the round, then waits for orders. |
| B · Departures | orange B, up arrow | Waits on the ground for orders. |
| C · Crude oil | gold C, oil drop | Its empty tanker does the same after 19 seconds, then waits for a [loading order](#the-oil-tanker). |

A and B carry passengers: A in a small courier, B in a large liner where both its
berths have room for one and in a courier where they do not.

Try all three in [shuttle_yard.ron](../maps/shuttle_yard.ron) in Free Build. You
start in the ground hall. The courier lands on pad A 24 seconds later. The liner
waits at pad B, down the pier; the tanker comes to pad C, east of it. To go outside, take a suit and
an oxygen tank from the racks at the east end of the hall, wear a mask, open the
tank's valve, and use the glass lock beside them.

## Calling and sending a ship

A console stands at each berth, and a panel hangs in the cabin, to the left of
the aisle just inside the hatch. Click either with an **empty hand** while you
carry a command, engineering or supply ID, worn or in the other hand
(`content/lib/shuttles/controls.luau`). An ID in a backpack does not count.

A click sends a waiting ship to its other berth, so the console at the far end
calls it. While the ship is busy, a click at a console only says what it is
doing. Anybody may examine a console or the panel for the same report, without
an ID.

## Riding

1. Go through the glass gangway door and the titanium hatch, and clear both.
   From the order you have 5.5 seconds. The engines start up at once. Everybody
   aboard and in sight beside the hull reads that the ship leaves, and if its hull
   has a hole. People aboard also read it ten seconds before a landing.
2. In the last second and a half both doors shut, **on whoever stands in them**:
   20 brute to the chest and ten seconds on the floor. You end up on the side you
   were nearer to. The ship leaves on time, however often a door is opened again.
3. A takeoff or landing knocks down everybody who is not on a jump seat's tile. Ctrl+click a free seat to buckle in whoever you pull, drag yourself onto one to sit, click it to get out (`content/lib/seats.luau`).
4. The flight takes 15 seconds. The view turns with the cabin if the other
   berth faces another way.
5. The doors unlock after the landing. While the gate has no power they stay
   locked until it returns, but the panel can still send the ship on.

A ship in flight can be called by radio. A headset alone reaches ten tiles; a
powered transceiver with the key of the channel in it reaches thirty and carries
both sides. Only the distance over the ground counts, not the height, and past
three quarters of the reach words drop out (`content/lib/radio.luau`). The shuttle
yard has one in the ground hall, with headsets on the rack beside it.

What nobody can do is hold a ship. Whatever joins it to the ground comes loose at
the launch: plugs, wires, device links, cables and pipes. Whoever sees either
end reads a line. A machine runs again once a socket is in reach, a device
rejoins a box in reach, and pipes that meet after a landing join. What was built
across the edge of the hull is torn down. Whoever stands in a hole in the deck
stays on the ground (`content/lib/shuttles/loose.luau`).

Should a launch be refused all the same, the doors unlock and the ship tries again
every few seconds. The console says why. Somebody who joins the crew late starts
in the cabin of ship A, wherever it is, while a place there is free
([map markers](MAP-MARKERS.md)).

## Under a landing ship

**Whoever is under the hull when it comes down is dead**, also under a hole in
its deck and also shut in a locker. Ten seconds before:

- the berth's console announces the ship to everyone near it;
- everybody under the outline is told to move, also one level up, where the roof
  comes down;
- a striped outline of the hull and the word DANGER appear at the pad,
  and stay until the ship is down. The outline pulses, so nobody takes it for
  paint. The seconds below the word count down to the landing.

In the open you see the ship's shadow first and the hull once it is low.
A landing stops for nothing on the pad. Lockers, machines, floors, walls and
cables there are destroyed. Remains, gear and up to 250 loose items end up beside
the hull; the rest of a larger heap is destroyed.
The ledger keeps a `landing_warned` row for each warning and a `crushed` row for
each death, with the ship, the place and whoever ordered the flight
(`content/lib/shuttles/crush.luau`).

The engines blow loose snow away on every open side, from six seconds before a
landing and at a takeoff. A takeoff also pushes away whoever stands within two
tiles of the hull. A landing pushes nobody out from under it.

Should a landing fail all the same, the ship hovers and tries again. After three
tries it flies to its other berth, or after ten if the reason may pass by itself.
A click at a console or at the panel sends it there at once.

## Steering

Click the cabin panel in flight to take the helm. It needs power, which the
ship's own generator gives, and the whole ship over the map. The panel shows it from above,
with the bow up as in the cabin.

| To | Do |
| --- | --- |
| Fly | Hold a movement key. The ship gains speed, up to 6 tiles a second, and drifts on for a moment after you let go. It never turns. |
| Change height | **Climb**, **Descend** and **Hold height**. You can fly between levels 1 and 6 of the map. |
| Stop | **Stop** |
| Land where you are | **Set down**, see below |
| Hand over | **Let go** |

The ship stops short of another ship, a wall or a roof, and at the edge of the
map. The panel and the consoles say which.

You also lose the helm when somebody drags you away from the panel, when you fall
over or leave the round, when you close the panel and when the power fails.
Somebody else can take it then. Ten seconds after the ship has come to rest with
nobody at the helm it flies on to its berth: straight up, across, and down with
the full warning (`content/lib/shuttles/helm.luau`).

## Setting down in the open

1. Bring the ship to rest over level, open ground: not over a roof, another ship,
   the edge of the map or any landing pad, its own included. The panel then says
   whether there is room below, or what is in the way and on which side.
2. Press **Set down**. A ship in motion stops first. It slides onto the nearest whole tile, and the
   ground gets the same ten seconds of warning and the same landing as a pad.
3. People, loose things and furniture below are crushed or cleared away, bolted
   down or not. Walls and floors that people have laid, the map's own ground and
   other ships are not. If one of them is in the way at the end, the ship climbs
   back up, says why, and the pilot has the helm again.

Nothing else on the ground stops the landing once the warning runs. It needs no pilot either.

The ship unlocks its hatch and stays there until somebody sends it on. The panel
sends it to the berth it was bound for, and a console calls it to its own berth.
The consoles tell how far it lies from the ground berth, and which way
(`content/lib/shuttles/set_down.luau`).

## Falling out

Whoever goes over the edge in flight, and what they tow, lands on the highest
thing below or on the nearest free tile. The fall hurts by its height:
`(levels × 5) ^ 1.5` brute, and five seconds on the floor for each level. That
is 11 brute from one level and 89 from four.

In space you drift off from the outside of the station instead. Where there is
no room below, people are set down at the ship's upper terminal as soon as there
is room there, and loose things may be gone. Each fall is an `overboard` row (`content/lib/shuttles/overboard.luau`).

## Building onto a ship

What you build onto a ship **in flight** belongs to it from then on. A rod bridges a tile of open air or a
hole in the deck, and two floor tiles on that make a floor. Metal sheets build a girder, and two titanium
sheets make that a hull wall. The yard has all of it, and a welder, on the racks in the ground hall.
A ship can grow as far as both its berths have room, up to 9 × 13 tiles on two levels, and never below
itself: a tile on either side of the yard's courier and two astern, but only the four corners of the liner. A
build past that is refused with a word, and you keep your material.

What is built beside a ship on the ground stays there, and is destroyed if it is under the hull at the next
landing. What flies is the ship itself, so a repair or a hole in its roof shows from outside.

## Through the hull

A lit welder takes a hull wall apart like any other: ten seconds for the plating, four for the girder. That
leaves two titanium sheets, and a girder with two of them is hull again. The controls say when a hull is open.
**Wear a suit, and so should the pilot**: over the yard the flame sets the air that comes in alight.
Where a ship lies wall to wall with a room, people can walk through both walls, and the airs mix. When the
ship leaves, all stay on their own half, in the open.

## The oil tanker

The tanker carries 1,000 L of [crude oil](PETROCHEMISTRY.md) in a bolted hold at
its bow, where a transfer arm meets it at each berth.

1. Click the gold console on the ground. The pump moves up to 250 L a stroke,
   and each gold bar on the hold stands for 250 L.
2. The full tanker leaves by itself, unloads at the refinery, and comes back
   empty. Then it waits for the next order.

Examine a console for what is aboard and how much has been delivered. If the
supply runs dry or the refinery is full, the transfer stops and the oil stays
aboard. Click again once there is oil or room.

The tanker leaves the ground only with a full, sealed and pure load, and the
refinery only when it is empty. A load that leaks or spoils in flight still
lands, and is not pumped. Set down in the open, the tanker neither loads nor
unloads, and leaves whatever it holds.

## Saving a round

A map saved while a ship is in flight lacks that ship, and says so in its first
lines. Loading the file gives the service a new ship at the berth where it
starts. The count of delivered oil starts again at zero, and a tanker that lies
loaded at the refinery unloads there.

## Design references

The deck cues are from tgstation, under `_maps/shuttles/`: the courier's bow,
doors and rows (`arrival/arrival_box.dmm:2-31,57-97,138-272`), the liner's cabin
and engine bank (`emergency/emergency_box.dmm:2-45,349-612`), the tanker's hull
and machinery (`cargo/cargo_box.dmm:2-90,92-189`). Our hulls, panels, seat
and jacket are in [the original art](../assets/originals/art/shuttles/).
