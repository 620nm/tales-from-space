# Writing and printing

The pack's writing system treats a sheet of paper as one append-only file.
The file is named `paper1.md`, carries at most 8 KiB of body text, accepts at
most 64 immutable fragments, and accepts at most 4096 bytes in one append.
The engine's file store owns those bounds and the fragment ledger. The pack
owns the paper, pen, crayon, and machine vocabulary.

`paper` seeds one empty `paper1.md` entry in an append-only `FileStore`.
Ordinary file create, save, rename, and delete operations refuse that store.
The writing helper is the only player path that appends. It snapshots the
implement's color, font family, and author on each fragment; it never puts a
document body or remote reference in entity fields.

The four-color pen cycles black, red, green, and blue. It has unlimited uses
and writes in `patrick-hand`. A crayon box contains one physical crayon for
each of red, orange, yellow, green, blue, purple, and black. Each crayon has 30
uses and writes in `kalam-bold`. A crayon append is paper-only and spends one
use only after native append admission succeeds. A refused target or full
paper spends nothing.

The paper bin starts full with 30 blank-sheet units; `paper_bin.empty` starts
with none and the same capacity. Both appear in the editor palette. A bin's
picture shows paper while stock remains and the bare basket when empty.
Initialization, completed interactions, and transfers refresh that picture
from the actual resource count. Drawing materializes one `paper`
entity and debits one unit. Refilling a machine transfers only the missing
amount, leaves the source container in place, and applies the transfer as one
atomic native operation. A toner cartridge follows the same rule with 30
toner units.

The photocopier starts with 30 paper units and 30 toner units. It scans paper
without charge. The operator chooses one to ten copies, with one and
black-and-white as defaults. Every completed output consumes exactly one
paper unit and one toner unit, including color output. Before a batch starts,
the print queue (`content/lib/printing.luau`) preflights the complete requested
batch: a powered machine holding enough of both. If the batch cannot be fully
resourced, nothing is consumed. A failure after work begins keeps the
completed prefix and its charges. A page takes 4 s. The source sheet stays in
the scanner until the operator ejects it manually; the queue locks the slot
for the whole batch and its busy field refuses every competing action. A player
leaving the area does not cancel an accepted job. If the power fails mid-batch
the next page finds the copier dark: the job stops, the slot opens and the
panel shows the failure, with the finished pages kept and charged.

A machine's busy field holds the sim second its job is due to end. A task the
host kills without cleanup (fuel, watchdog, quarantine) leaves the field and the
slot lock behind; a field more than one second past its deadline is stale, so the
machine reads idle, and the next job, insert or eject clears it and opens the
slot. A task that raises is caught, cleaned up after, and recorded as a
`lunatic/tfs:print_job_failed` row (`content/ledger.luau`) naming the machine
and the error text; the panel or reply says the job failed.

The fax holds one paper sheet. A scan takes 2 s. A send locks the sheet in its
slot, streams its text to the recipient's `fax.print` service, and ejects the
sheet onto the sender's ground tile when the scan ends. The recipient's own
queue prints one fresh monochrome sheet, spending its own paper and toner. The
message carries the sender's start stamp in sim-clock seconds, so the sheet
lands on both machines at the same deadline; a receiver honors a stamp only
within a quarter second of transit and never from the future, so a peer's
stamp shifts timing and nothing else. It never teleports a sheet. A known
preflight failure starts no job. A blank sheet faxes as a blank page.

The send's verdict is the recipient's page result, not the scan: the
recipient replies `fax.printed` when its page lands and `fax.failed` on a
refusal (busy, offline, out of stock, a payload over the bound) or a late
failure. The sender reports the verdict when the reply arrives, a hop after the
sheet ejects, and reports failure when no reply comes within one second. A
refused send still ejects the source when the scan ends, and nothing is charged
to the sender. The fax has no queue: it stays busy until its job settles and
refuses another request until its verdict is in.

A sheet's body is at most 8192 bytes, the paper's write bound, and a fax
payload carries at most 8192 bytes in chunks of at most 4096. A body over that
is refused before the scan starts, with the message "The sheet is too long to
fax." for the operator; no paper can reach it, so the refusal guards a future
larger sheet.

Fax endpoints advertise automatically under their prototype name. A player
can rename or hide an endpoint; hiding persists through network changes.
Names are trimmed, control-free, and at most 64 bytes. The panel displays
addresses beside names to distinguish recipients across pages. Discovery
includes only other online endpoints in the same connected device tree,
with 32 native rows per page. Initialization and directory-change events
restore advertisements after network changes without polling. A selected
recipient that disappears also loses its pending confirmation. The service bridge uses
the five messages `fax.print`, `fax.send`, `fax.printed`, `fax.sent`, and
`fax.failed`, with Markdown chunks no larger than 4096 bytes and no more
than 8192 bytes total. The delivery and reply handlers use the native
`link.service.delivery` and `link.service.reply` anchors. Replies remain
private and correlated by native request tokens; no remote entity handle
crosses the script boundary.
`reference/scripts/fax.luau` is an inert editable DiSL example: an engineering
button chooses named directory rows, sends bounded Markdown through a joined
fax endpoint, and correlates `fax.printed`, `fax.sent`, or `fax.failed` by its
request id. The AP-hosted controller bridge originates requests from its
controller; native routing validates the remote MAC, service, advertisement,
and connected device tree before delivery.

The fax panel places the endpoint name in the top bar, a paper preview on the
left, and the paged directory on the right. Clicking a directory recipient
selects it and opens a viewer-specific confirmation; only its confirm/send
action submits the selected MAC. The UI reads native resource, busy, source, and directory
state; content handlers only translate the pack's action keys into generic
writing, resource, printing, and addressed-service helpers. Writing appends
through `sim.documents.append`; copier/fax pages run on the print queue, a
machine task that sleeps out each page and lands it with one
`sim.documents.materialize` costing one paper and one toner. Fax input uses a
`source.chunks` table capped at 4096 bytes per chunk and 8192 total. Each
page's `documents.materialize.done` refreshes machine panels and settles a
received fax. Stock moves use
`sim.resources.transfer` with the amount omitted to transfer the available
missing quantity.

Script action payloads are always `{ value = "..." }`, including button
actions. The copier publishes `set_count`, `set_color`, `copy`, and `eject`;
the fax publishes `advertise`, `name`, `target`, `page`, `confirm`,
`cancel`, `send`, and `eject`. Fax target and confirmation state is retained
per viewer, while the destination sent to native link routing is the selected
MAC string.

Porting anchors: tg `code/modules/paperwork/paper.dm:701-748`,
`code/modules/paperwork/pen.dm:125-152`,
`code/modules/paperwork/paperbin.dm:3-18,42-77,91-141`,
`code/modules/paperwork/photocopier.dm:140-152,281-379,386-464`,
`code/modules/paperwork/fax.dm:222-237,294-351,406-428`, and
`code/game/objects/items/crayons.dm:24-74,628-634,726-752`.
Tuned values above follow the pack's
approved writing contract where it intentionally differs from tg.
