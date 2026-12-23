# Laptop

The laptop starts closed and switched off unless a map places it otherwise:
its `open` and `powered` knobs raise the lid and switch it on, and the
engine's `media` row docks a disk in its slot (the engine's
`docs/content-schema/placement.md` and `docs/map-properties/stores.md`). A
laptop placed so draws its lid and screen, and offers its eject rows, from the
first tick. Creation assigns one wallpaper
from `wallpaper_bliss` and `wallpaper_moonlake`; that selection stays with
the item through handoffs, lid changes and power cycles. Wallpapers fill the
16:9 screen with hard pixel scaling. An open, powered laptop uses an animated
green screen sprite in the world and inventory.

## Three steps, three presses

Opening a laptop is the lid, then the power button, then the screen, and no
press does two of them. The hover card names the step the next press takes:
Open lid on a closed one, Power on once the lid is up, View interface once it is
running.

- Self-use or right-click raises the lid of a closed laptop. Nothing boots
  and no window opens. A laptop that kept its charge comes up already
  running; an unpowered one shows its dark screen.
- The same gesture on an unpowered open laptop switches it on, with the
  startup sound and a refresh for every current reader.
- Once powered, the same gesture shows the 16:9 desktop without toggling
  power. Alt-click offers Close lid only while open, powered or not; on a
  closed laptop that hint is absent and the gesture does nothing.

The desktop's power glyph, top right of the machine heading, switches power
on or off; the eject actions sit beside it. Alt-click closes the lid and every
reader's window, preserving power; the desktop draws no lid control.
The titlebar × dismisses only that reader's window and leaves the lid open.
Closed laptops reject stale desktop acts.

Switching off leaves the desktop window available with a black screen and
the power and eject presses. All current readers see power and slot changes together.

## Slots

Hold an ID card or floppy cartridge in the active hand and click the laptop
to insert it; an occupied slot swaps its previous item into the inserting
hand. This works on the floor, in the other hand and inside an opened
container, including nested bags. Use on the other hand works either
way round: with the laptop active and the disk or card in the other
hand, the engine offers the pair reversed and the laptop's receiver
row judges the other-hand item. A hand holding either one reads the
laptop's own row as Insert cartridge or Insert ID card.
The input glyphs show a plus and the active item's 32×32 sprite on this
row, in world and inventory hover cards. Inspect and unrelated shortcuts
stay key-only; descriptions retain one shared left edge.
Insertion actions select the held card or disk explicitly and use the
receiver route with `uses_held = true`. They read the same on a closed
laptop: insertion takes the card or disk whatever the lid is doing.
The desktop ejects either slot. Shift+Ctrl-click
ejects the floppy and Shift+Ctrl right-click the card; each row is offered
only while that slot holds something, which the laptop keeps as its `media`
and `card` hint flags. Cards retain their identity and disks retain their
files.

Inventory squares honor the same declared right-click, Alt-click and
Shift+Ctrl gestures as the laptop on the floor. Shift-click examines.
Undeclared modified presses never move an item or open a container. With
an empty active hand, bare clicks retain hand selection and container
navigation; using the active hand's own square does not apply it to itself.

## Files

The powered desktop shares the programming terminal's file workspace: A: is
the laptop's 64 KiB, 16-file store, and an inserted floppy appears as B:.
Native providers validate every file operation. Switching off revokes file
disclosure and actions without losing saved files. A desktop left open while
switched off has no native file workspace: composition follows power, not
the lid.

The screen below the trusted title bar stays 16:9 over the wallpaper; drive
panes resize locally and removing B: expands the center reader. The title bar
shows the owner sprite and provides maximize/restore and reader-local dismissal.

New offers Markdown (`.md`), Luau source (`.disl`), atmosphere records (`.atmo`)
and access material (`.pem`). Source uses the trusted editor and native
diagnostics. Application packages (`.app`) are non-creatable and read-only
(`content/filetypes.luau`), visible in Files, copyable to floppies and
deletable; opening one renders a read-only package card with a Launch button on
A: (or a copy-to-launch hint on B:). Other read-only files carry tags and omit
rename, save and revert controls. Markdown, valid ATMO and PEM switch between
View and Edit (View and Source when read-only), preserving unsaved text.
Markdown is bounded, inert content; valid ATMO JSON uses a pack reader while
malformed or empty records stay editable; PEM files grant no credentials.

The strange disk's `Adam.HC` opens as a generated 64×48 picture (4× sharp
pixels, shrinking below 256px) and song; Source shows the stored media data.

Save/Discard/Cancel guards unsaved work when changing files, workspace pages,
locking the device or dismissing the workspace. Navigation captures the mounted
editor's latest text; Save waits for a matching accepted revision; Create keeps
its naming draft across Cancel and releases pending save guards so refused saves
never trap it. Disk ejection guards only dirty work on B:; revoked providers,
lost media and closed documents cancel pending continuations.

## Contact programming

Use an open, powered laptop on a reachable device with a configured programming
interface to open its workspace over the laptop's wallpaper; the device needs
power and no network (`content/lib/laptop_contact.luau`). The window's title
shows the laptop it is worked through; the workspace's bar names the device with
its address and link state, and says Connected. Devices declaring reachable
controls open on Controls; other contacts open on Files. Programs opens the slot
controls; a compact summary stays under the tabs. Lock/Unlock stays in the
device bar with its lock-state icon. Details, the first workspace tab, holds the
device's roster, join candidates and fitted parts; members and candidates read
as cards naming each device, its address (a candidate's with its kind of node)
and its link state, a wired-in member saying so. In Files, the device's side
stands on the left and the laptop's on the right, each switching between its own
drives: the device's A: and, where it has a disk slot, B:, and the laptop's A:
(its storage) and B: (its disk slot). Each file has one Copy press, into the
drive the other side shows; only files on the device's A: run in its program
slots.

A closed laptop says its lid needs opening and an open, unpowered one says to
turn it on; neither connects. An air alarm and an area power control lock by a
latch, thrown by a right-click: shut, they refuse the laptop in their own words,
and their open windows close. A hub whose network lock is shut opens on a lock
screen. Unlock checks the access the user's body carries: what either hand
holds, the item in its id slot, and the card in the card slot of any of those
items (`content/lib/access/actor_access.luau`). A refusal is recorded and shows
that user an Access denied dialog until OK, and success opens the same
workspace. Shutting the lock from the workspace returns it to the lock screen.

Controls also holds a ceiling light's page (`ui/documents/light-page.ts`: color,
brightness, watts, power source and tube) and an air alarm's
(`ui/documents/air-alarm.ts`, the same page a bare hand gets: readings, bad air
by fixture, mode, preset and limits, one metric's sliders open at a time). An
alarm's files and programs are a laptop's alone. Programs shows how each slot
differs from its stock program and offers a factory reset. A failed program is
said there for a power box or a chamber, else on the light's or alarm's page.

An access point has no panel of its own and no disk slot. A bare hand or any
other tool hovering it reads Connect with a laptop, and clicking it says a
laptop is needed. Switching hands, dropping, closing or switching off the
laptop, losing reach, or the target losing power closes the contact workspace.

[Preset disks](scripting/reference-files.md) carry reference files ready to
copy. The [airlock example](scripting/airlocks.md) includes a controller and
instructions; insert its disk into the laptop, copy its source to the laptop's
A: on the desktop, then copy it from the laptop's A: to the device's A: and load
it into the program slot — or connect with the disk still in and copy from the
laptop's B:.

## Wireless networking and logs

The powered desktop exposes **Networking** and **Logs** workspace tabs beside
**Files** (`ui/files.ts`, `content/lib/device_networking.luau`). **Networking**
shows current link state, MAC address, connected hub, an **Auto-discover**
toggle, manual **Disconnect**, and nearby hubs with distance and availability.
**Logs** lists newest-first device audit entries (`network_join`,
`network_disconnect`).

Auto-discover defaults on for laptops and joins the nearest online, accessible
hub on power-on, opening the desktop, card insertion, `link.directory.changed`,
and the 1 s `laptop_network_sweep`, roaming automatically when walking out of a
hub's radius. Manual **Disconnect** turns Auto-discover off and releases the
link so the laptop stays disconnected until manually joined or Auto-discover is
re-enabled. Access points declare `endpoint_join = "access"`: keyless APs admit
wireless endpoints even while their management lock is shut, whereas keyed APs
require the acting body or the laptop's `card` slot to satisfy the AP's `access`
word; locked APCs remain gated on `unlocked` and are never auto-joined.

## Embedded apps

The laptop is a network endpoint (`class = "terminal"`) able to join access
points and run downloaded `.app` clients (`content/lib/embedded_system.luau`,
`content/lib/laptop_apps.luau`). Clicking an open, powered laptop onto an
embedded-app target (`turbine_computer` or `steam_core`) checks
the actor's carried access or the laptop's card slot (or silicon status),
writes `<filename>.app` (e.g. `turbine_control.app`) to the laptop's A:
store, and clears any prior MAC revocation on that target. Installed `.app`
files on A: appear as launchers on the powered desktop and also launch from
their Files package card (including UID 0), rechecking access and opening the
remote app window over the shared device network (`docs/power/steam-turbine.md`).
Closing the lid or switching off closes all open remote app windows.

## Reference

Paths below are relative to the read-only tgstation checkout.

- `code/modules/modular_computers/computers/item/laptop.dm:68-72`:
  self-use on a closed lid raises the lid and stops there;
  `:74-85` the Toggle Open verb; `:89-95` Alt-click; `:95-105`
  right-click reaching self-use.
- `code/modules/modular_computers/computers/item/computer.dm:564-590`:
  the power button as its own press, with its start-up sound and message.
- `code/modules/modular_computers/computers/item/computer.dm:297-323`:
  ID insertion and swapping; `:557-562`: the Ctrl+Shift disk gesture.
- `code/game/sound/sound_keys/sound_keys.dm:458-467`: keyboard roster.

Lid, power and screen remain separate presses; Alt-click closes an open lid
as in the reference. Accessible inventory items support the same gestures,
including laptops in bags. Battery drain, modular hardware, arbitrary
general-purpose programs and background computer audio are absent.
