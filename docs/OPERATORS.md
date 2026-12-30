# Running a server

Use one launch file, `server.toml`, to select the [mode](GAMEMODES.md),
map and private inputs. The server reads these files from its working
directory. Keep that directory outside the pack and the served web tree.
Use `umask 077` before creating files. Keep the same writable audit
directory across restarts to retain cases, refusals and saved settings.

## First launch

Stage a snapshot and start an authenticated gateway using the engine's
`docs/local-gateway.md`. The title screen lets you copy a public profile
ID before the game server starts. For a public deployment see the
engine's `docs/deploy.md`.

Adapt these paths to the installed pack and baked snapshot. This example
starts Free Build on [Shuttle yard](../maps/shuttle_yard.ron) so the clock
runs immediately. For Space Station choose `mode = "space_station"` and
a map with [crew spawns](MAP-MARKERS.md). The server selects the mode
before it reads the pack settings.

```toml
# server.toml
content = "/opt/lunatic/current/pack/content"
web = "/opt/lunatic/current/snapshot"
map = "/opt/lunatic/current/pack/maps/shuttle_yard.ron"
mode = "free_build"
bind = "127.0.0.1:8080"
audit_dir = "audit"
staff_owners = "staff-owners.txt"
settings = "settings.toml"
pack_endpoints = "pack-endpoints.toml"
api_keys = "api-keys.txt"
```

Copy each owner's public profile ID from the title screen into
`staff-owners.txt`, one per line, 64 lowercase hexadecimal digits each.
Only the allowlist below needs the `pk_` prefix.

```toml
# settings.toml
[values]
"lunatic/tfs:shift_minutes" = 45
"lunatic/tfs:population_limit" = 24
"lunatic/tfs:join_policy" = "open"
"lunatic/tfs:allowed_profiles" = []
"lunatic/tfs:welcome_text" = "Welcome aboard. Meet at the shuttle hall."
```

Create `pack-endpoints.toml` with just `version = 1` to enable the pack
routes. For public status alone, keep `pack_endpoints` and omit `api_keys`
from the launch file. Removing `pack_endpoints` disables all three routes
on restart.

To grant separate summary and announcement keys on a fresh host, run this
once in the private directory. Give each tool only its own token. The
server checks the SHA-256 digests in `api-keys.txt`.

```sh
umask 077
for scope in summary announce
do
    token=$(openssl rand -hex 32) || exit 1
    printf '%s' "$token" > "$scope.token"
    digest=$(sha256sum "$scope.token" | cut -d' ' -f1)
    printf '%s %s tfs_api.%s\n' "$scope" "$digest" "$scope"
done > api-keys.txt
unset token
```

Set `LUNATIC_GATEWAY_SECRET` to the secret shared with the gateway.
Check the launch file before starting the server from the same directory.

```sh
lunatic-server --config server.toml --check-config
lunatic-server --config server.toml
```

## Join and shift settings

Both modes read [the same declarations](../content/settings.luau).
File edits take effect at startup. The winning value comes from a live
override, saved override, `LUNATIC_SETTINGS`, file or default, in that
order. [BWOINK](STAFF.md#server-settings) can set and reset overrides.

| Key after `lunatic/tfs:` | Default | Effect |
| --- | --- | --- |
| `shift_minutes` | `60` | 1–1440 whole minutes of simulation time. A live change applies to the [next shift](gamemodes/shift.md). |
| `population_limit` | `0` | Nonnegative whole number of seats. Zero means unlimited. |
| `join_policy` | `"open"` | `open` admits eligible profiles, `allowlist` requires a listed key and `closed` refuses all ordinary joins. |
| `allowed_profiles` | `[]` | Exact strings made of `pk_` and the 64-digit lowercase public ID. In `allowlist` mode an empty list admits only owners. |
| `welcome_text` | `""` | Empty disables the private greeting. Otherwise use one line of up to 160 characters starting with a nonspace. Omit control, format and line separator characters. |

The four join settings apply immediately to subsequent attempts, including
reconnects and connections carried into the next round. Existing sessions
stay connected. The server checks stored refusals first. At a positive
limit, other admitted profiles plus pending reservations must total less
than the limit. A profile waiting for a Mind occupies a seat. A replacement
connection excludes its own profile from both counts. Owners bypass these
checks. A successful join can trigger the greeting again on reconnect.

## Read status and send an announcement

Call the authority directly from a second shell in the private directory.
The browser gateway never forwards these routes. Join the round before
sending the announcement so someone can hear it.

```sh
base=http://127.0.0.1:8080/api/v0/pack/lunatic/tfs
curl -q -fsS --noproxy '*' "$base/status"
printf 'Authorization: Bearer %s\n' "$(cat summary.token)" |
    curl -q -fsS --noproxy '*' -H @- "$base/round"
printf 'Authorization: Bearer %s\n' "$(cat announce.token)" |
    curl -q -fsSi --noproxy '*' -H @- -H 'Content-Type: text/plain' \
    --data-binary 'Meet at the shuttle hall.' "$base/announce"
```

| Route | Required scope | Result |
| --- | --- | --- |
| `GET /status` | Public | `connected_minds`, `minds_may_be_truncated` and `population_limit` only. |
| `GET /round` | `tfs_api.summary` | Status plus `tick`, `elapsed_seconds` of simulation time and `shift_remaining_seconds` (null without a closing timer). |
| `POST /announce` | `tfs_api.announce` | One nonblank UTF-8 text line of at most 512 bytes, free of control, format and line separator characters. HTTP 202 means queued for the [round audience](gamemodes/shift.md#who-hears-it). |

Both reads omit names, profile keys and operator text. The public count
includes only current Minds with a connected player. Pending joins and
disconnected Minds contribute nothing. At the 256-Mind query limit the
flag is true and the count is a lower bound. Use admission rules to decide
who can join.

Pack requests need gameplay ticks. During preparation or a pause they can
time out. The engine's `GET /api/v0/status` still reports the phase.
With keys configured, a missing or wrong scope gives 401. Announcements
return 415 for the wrong media type, 413 for excess bytes and 400 for
an invalid line. Check the round ledger for a new
`script_notification_delivered` row with audience
`lunatic/tfs:round` and positive recipients. A timeout can follow a
committed send, so check before retrying.

The engine's `docs/API.md` covers key rotation and separate administrative
scopes. `settings` permits reading and changing settings, `participants`
permits private participant lookup and enforcement, and `ledger` permits
reading the private event log. The two example keys have none of these.

## Local verification

To exercise a fresh configuration and [staff controls](STAFF.md#participant-access)
with separate owner and player profiles, run
`node tools/live/operator-server.mjs "$LUNATIC_ENGINE"` from the pack root.
It uses Chrome, the engine's debug `lunatic-server`, `lunatic-gateway` and
`xtask` binaries, a stamped `target/gui-web` build, the pack's baked
`target/web` and both UI bundles. Pass `--web <path>` for a different bake.

## tgstation reference

Source lines refer to [the pinned checkout](../assets/tg-revision).

| Topic in `code/datums/world_topic.dm` | Decision |
| --- | --- |
| `world_topic.dm:22-41,54-70,194-249` | Adapt `ping`, `playing` and `status` to one public population report and a scoped round clock. Independent bearer scopes replace the shared query key. Omit staff counts, identity, host and game details to keep status aggregate and small. |
| `world_topic.dm:167-171` | Adapt `News_Report` to a plain broadcast with a fixed sender. |
| `world_topic.dm:72-165,251-312` | Leave out PR `announce`, `Ahelp`, `Comms_Console`, `create_news_channel` and `create_news_article`. These require separate publishers or a trusted server network. |
| `world_topic.dm:173-192` | Omit `adminmsg`, `namecheck` and `adminwho` to keep private messages and identities in authorized tools. |

| Entry in `code/controllers/configuration/entries/general.dm` | Decision |
| --- | --- |
| `general.dm:290,423-454,690` | Adapt `usewhitelist`, `hard_popcap`, `panic_bunker` and `motd` to exact profiles, one seat limit, explicit closure and a private greeting. Omit softer warnings, membership exemptions, interviews and playtime checks. The host can verify only the selected profile. |
| `general.dm:43-61,216-249` | Keep the 120-second station lobby and 20 Hz pack default. Preparation and closing grace stay with the modes. Shift length and mode selection are local choices. The BYOND hub and its listing cap have no counterpart here. |
| `general.dm:274-288,350-353,377-381,403,646-661,736-742,808` | Respawn, jobs and game balance stay in mode rules and tuning files so staff changes keep a consistent rule set. |
| `general.dm:2-40,64-214,250-268,292-348,355-375,383-401,405-421,456-568` | Leave names, votes, job history, links, AFK removal, redirects, reputation checks and BYOND client controls out of pack settings. Staff, audit, transport and identity use dedicated host controls. |
| `general.dm:569-644,663-688,692-733,744-807,810-814` | Runtime diagnostics, assets and profiling belong to engine tools. External ban lists, chat bridges, webhooks, map voting and machine identifiers require integrations outside this server's profile and admission rules. |
