# Matter vault

[The workshop](../maps/matter_vault.ron) starts a Free Build engineer between
two sheet stacks. Put the west stack in the engineering lathe below it and
the east stack in the recycler. Watch the lift on the north wall. The left
bank gets 25 metal sheets, the right bank gets 30, and the lathe keeps five.
Open the protolathe between the two machines, choose **Materials** and request
ten sheets. The right bank supplies them. The engineering lathe can also
order the difference when a design costs more than its local stock.

## Construction

Install the matching blue command board in a wired machine frame. Fit the
parts below and use a screwdriver to finish. The tool vendor sells the boards,
base parts, belt assemblies and encryption keys.

| Board | Parts |
| --- | --- |
| Matter lockbox | Four matter bins |
| Matter conveyor | One conveyor belt assembly, one servo, one micro-laser and one capacitor |
| Department lathe | One Engineering, Medical, Security or Command encryption key |
| Recycler | No additional parts |

A lockbox is passive. Place lockboxes in an unbroken east–west row beside
a conveyor. The conveyor serves up to 16 per side. Between two conveyors the
nearer one owns each box, with ties going to the west. A gap ends the bank.
A box with its maintenance panel open stays physically joined and keeps its
stock out of service until closed.

Power the conveyor and the devices that use it. Wire them into the same
device tree, for example through outlets on a networked APN. With several
conveyors, a device selects the first online conveyor by address with an
attached bank. The screen is black without power, red without a network or
spare room, and yellow at rest with space available. A full vault can still
deliver orders. The import and export screens follow the moving load.

## Stock and orders

The unit of account is one sheet of metal, glass, plasteel, titanium or
plastic. A lathe or recycler holds up to 100 of each. Click with a stack to
load as many sheets as fit. The recycler also recovers one glass sheet from
a shard or one metal sheet from machine remains. It offers the entire intake
to the vault. Each lathe keeps the first five of each material from incoming
stock and offers the excess. Sheets deliberately requested stay local.

- **Send** includes the reserve. **Request** orders one or ten sheets.
  **Eject** releases one sheet or the whole local pile. A lockbox opens
  directly onto its own inventory. A wrench releases all local material
  even when there is no power.
- The fitted key sets the department and its designs. The operator needs
  matching station access to load, withdraw, eject or fabricate. Blank and
  common keys unlock nothing. Access, reach and stock are checked again
  before fabrication finishes. The research protolathe retains its existing
  free stock-part designs and has a separate Materials page.
- Each conveyor accepts 16 orders including the current trip. The head
  owns the lift until delivery. A local print cannot spend reserved sheets.
  Ejected sheets lose their place. Reloading them starts a new order.
  A deposit prefers the less occupied bank and a withdrawal the fuller one.
  If only one bank can complete the order it takes the trip. Otherwise both
  banks may contribute through one animated side.
- The source owns the sheets through both animation phases. A deposit
  materializes on the lowered lift, rises and slides into storage. A
  withdrawal loads at the top, descends and teleports. Only a completed trip
  moves stock. Interrupted intake waits locally and retries on reconnection.
- A blast that destroys a machine or a crowbar disassembly drops each of its
  local balances as one stack. Removing a conveyor or lathe leaves remote
  inventories in their lockboxes. The engine handles exact stack exchanges
  and removal drops through `sim.store.exchange` and `resources.*.spill_as`.

## Upgrades

Each bin contributes 25 sheets times its part efficiency, rounded down
after adding all four. This shared limit ranges from 100 to 300 sheets.
Stock above a downgraded limit stays available for withdrawal.

The capacitor starts empty and stores 60 kJ for one trip. Refilling draws
10 kW times capacitor efficiency. A full conveyor idles at 50 W. The
servo divides the 3.8 s travel time and the laser divides the 1.1 s
teleport time by their own efficiencies. The base part ladder of 1, 1.5,
2 and 3 gives recharge times of 6, 4, 3 and 2 seconds.

## Sources

- The Cargo study in `lunatic-sprites/samples/matter-vault/` supplies the
  32×48 modules, edge rules and gallery timing. Editable pack art lives in
  `assets/originals/art/machines/{matter_vault,fabrication}/`. The five
  moving loads use the pack's sheet sprites. Plastic shares plasteel's art.
- Starlight `8d2b804a80db`, under `Resources/Textures/`, supplies the
  lathe and working display from `Structures/Machines/techfab.rsi/meta.json:3-4,11-23,41-55`
  (EmoGarbage, DinnerCalzone) and the command edit from
  `_Starlight/Structures/Machines/techfab.rsi/meta.json:3-4,23-24` (wonderfulnewworld).
  The recycler comes from `Structures/Machines/recycling.rsi/meta.json:7-8,43-79`
  (CEV-Eris `01f7518e`). The command board derives from
  `Objects/Misc/module.rsi/meta.json:3-4,107` (tgstation, Shiptest, EmoGarbage404).
- Shared storage and department precedents in tgstation are
  `code/modules/mining/machine_silo.dm:26-43,71-99,195-239`,
  `code/modules/research/machinery/departmental_protolathe.dm:7-47` and
  `code/game/machinery/recycler.dm:51-56,251-263`. Local sheet recovery follows
  `code/game/machinery/_machinery.dm:912-922,932-987`,
  `code/game/objects/obj_defense.dm:195-215` and
  `code/datums/materials/material_container/material_container.dm:86-97,690-720,742-746`.
  SS14 links silos in `Content.Shared/Materials/OreSilo/SharedOreSiloSystem.cs:32-68,93-134`
  and ejects stored sheets during dismantling in
  `Content.Server/Materials/MaterialStorageSystem.cs:36-53,157-175`.
