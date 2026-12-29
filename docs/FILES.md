# Computer file readers

`ui/files-reader.ts` owns the pack's preview grammar. Files remain available
through the text editor; previews do not execute programs or confer authority.

Markdown (`.md`) previews headings, quoted lines, lists and fenced code as
text nodes. Lists retain their authored markers. Inline Markdown, links,
images and raw HTML remain inert text. No preview loads a URL. Previews use
at most 384 nodes (`READER_NODES`, bounded by the caller's remaining tree
budget), 4096 UTF-16 units per node and 65536 source units; a notice
identifies truncation. Full contents remain in the editor.

Atmosphere records (`.atmo`) are JSON objects with these fields:

| Field | Contract |
| --- | --- |
| `version` | Required integer `1` |
| `title` | Optional string, at most 160 UTF-16 units |
| `temperature_k` | Required finite, nonnegative number in kelvin |
| `pressure_kpa` | Required finite, nonnegative number in kilopascals |
| `gases` | Required array of at most 32 gas records |

A gas record contains exactly `id` (nonblank string, at most 80 UTF-16 units)
and `moles` (finite, nonnegative number). Gas IDs must be unique. Unknown
fields, unsupported versions, missing required fields, empty documents,
oversized documents and invalid JSON select the ordinary text editor.
Records report only their authored values, never live atmosphere telemetry.

Access material (`.pem`) previews ordinary text with an access-material label.
Creating, copying or editing it creates no credentials or authentication rights.
Source (`.disl`) uses the trusted Luau editor and native diagnostics.

Application packages (`.app`) are non-creatable and read-only
(`content/filetypes.luau`). `parseAppManifest` reads compact `key=value` lines
requiring `app` and `service`, with optional `target_mac` and `label_key`;
`appFileReader` renders a read-only package card (never falling back to
editable text) with a Launch press on the laptop's own `host` (A:) store or a
copy-to-launch hint on other drives.

Research backups (`.rd`) are non-creatable and read-only
(`content/filetypes.luau`, `content/lib/research/disk.luau`). Line 1 is the
`RD1` version header; each non-empty line after it names one unlocked
`lunatic/tfs:research.station` node id (or `node_id:rank` when rank exceeds 1),
never points, queues, or AI trees. `researchDiskReader` resolves known station
node ids through `research.node.<id>.name` and marks unknown or malformed lines
as unrecognized; `ui/files-editor.ts` suppresses the Source tab so `.rd` files
stay read-only while remaining copyable across floppies.

Strange-disk `.HC` bitmaps (`validBitmap`) accept up to 128×128 pixels (at most
16,384 pixels) and 1–16 `#RRGGBB` palette entries.

Reader and buffer regression checks use the engine checkout's installed esbuild:

```sh
LUNATIC_ENGINE=/absolute/path/to/lunatic node --import ./tools/node/sdk-preamble.mjs tools/test-file-readers.mjs
LUNATIC_ENGINE=/absolute/path/to/lunatic node --import ./tools/node/sdk-preamble.mjs tools/test-file-buffers.mjs
```

Both commands also accept the engine path as their first argument. Set an
absolute engine path when running from a pack worktree.
