# Utility Outlet Port artwork

`utility_outlet_port.aseprite` is the 32×32 RGBA document. A script in the
sprite workshop builds it, so change the art there and never by hand here. The
fitting is a flush floor plate with a hinged lid over a recessed socket, drawn
straight from above with no cast shadow.

The closed plate occupies a 24×17 footprint at `(4, 8)`. Opening it stands the
lid up behind the well (24×22 bounds at `(4, 3)`). Both pictures keep the same
floor anchor and transparent surroundings; no sprite offset is required.

The plate is meant to be overlooked. Its face, gap and lit edge are the
station floor's own `#808080`, `#515255` and `#999999`, which are not swatches
of `tales-from-space.gpl`, and nothing on the closed plate is darker than a
floor seam.

## Tags and layers

Each tag covers one frame. Every layer stays visible, because the bake refuses
a hidden one:

| Frame / tag | Layer | Holds |
| --- | --- | --- |
| 1 / `closed` | `case` | The shut plate |
| 2 / `open` | `case` | The well with its six dead gray lamps |
| 3 / `lit` | `net_l1` `net_l2` `net_l3` `pow_l1` `pow_l2` `pow_l3` | One lit lamp each |

## Lamps

Two rows of three 4×2 lamps, one column per cable layer, starting at
`x = 9`, `14` and `19`: network on rows 12–13, power on rows 15–16. A lit lamp
is a white row over a `#c4c4c4` one, so a tint colors it and keeps its shading.

| Lamp | Disconnected | Connected | Active |
| --- | --- | --- | --- |
| `pow_l1` | `#565a63` | `#8c0522` | `#ff441b` |
| `pow_l2` | `#565a63` | `#8c7614` | `#ffd60e` |
| `pow_l3` | `#565a63` | `#1a2f8f` | `#2647e0` |
| `net_*` | not drawn | `#a2a9b1` | `#00ccff` |

L3 is a deep blue, apart from the network blue `#00ccff`. `#565a63` is the top
row of the dead lamp already in `open`; the lower row lands a shade darker
than the drawn one, too little to see.

The prototype folds the engine's five channel states into these three
pictures: `disconnected` is itself, `inactive` and `starved` are `connected`,
and `emergency` and `nominal` are `active`. `channels_in_states = { "open" }`
draws the lamps only while the lid is open, so the closed plate shows none of
them.

A network lamp is `appearance.channel_links`: nothing where no network is to be
had, so the dead lamp in `open` shows; `available` is the connected color, and
`linked` the active one.

## Atlas

`assets/sprites/95-originals.ron` bakes `utility_outlet_port` and
`utility_outlet_port_open` from the `closed` and `open` tags, nine
`uop_pow_{l1,l2,l3}_{disconnected,connected,active}` sprites as `Tinted` copies
of the `pow_*` layers, and six `uop_net_{l1,l2,l3}_{available,linked}` ones of
the `net_*` layers. Runtime composition picks each lamp independently and stacks
it over the open well.

The prototype is `content/structures/power/utility_outlet_port.luau`. The
engine's `docs/content-schema/fixture-states.md` defines channel selection.
