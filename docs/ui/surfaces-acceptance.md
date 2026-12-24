# Station UI acceptance

The minimum viewport is 1024×768; also inspect 1366×768 and 1600×1000.
The engine's fixture runner owns mount, geometry, focus, input and screenshots.
A fixture is evidence for its disclosed state, not for live station rendering.

| Surface | Required states | Acceptance evidence |
|---|---|---|
| HUD controls | empty hands, worn equipment, busy action groups, unavailable body | compact/regular/wide HUD and expanded-action fixtures; hands and action targets remain visible |
| Worn gear power | one and two pieces, idle, flat, no cell | `hud-gear-power` fixture; charge, draw and a countdown per piece, amber when low |
| Session status | staff mark, frozen/held/delayed hold, refused and fault lines, client absent | `hud-client-status` fixture; at most three lines, refused in amber, the throw toggle line never drawn, nothing taking pointer input |
| World loading | files counting, failed and retrying, ready, outside a world | `hud-loading-mid`, `-failed`, `-ready` fixtures; one status line with counts, failure in amber saying it retries by itself (no press), gone when ready or `assets` is null |
| Chat and inspection | empty, long log, expanded history, pinned/full receipt | separate bounded scrolling; chat input remains visible |
| Round preparation | empty, valid draft, invalid draft, countdown, waiting, admitted | draft and ready actions echo round/revision; controls explain server issues |
| OOC | bodyless session, long history, reconnect/cutover | opaque display name, bounded log, text preserved and composer remains available |
| Storage | held, worn, ground, empty, nested, revoked disclosure | Alt-click opens each container; close and transfers echo the shown receipt; ground panels disappear when access ends |
| Crew board | lobby, full job, condition/respawn | labels explain unavailable choices; keyboard reaches available choices |
| Readouts and matter | populated, empty, long labels, unavailable device | title/body (plus status footer when unavailable); readout values never truncate controls |
| Construction | affordable, insufficient stock, selected recipe, empty roster | material counts beside unavailable arm; selected action has a word |
| Choices and shelves | selected, disabled, zero stock, empty | selection mark and text; stock explains disabled vend |
| Computers | offline, populated/full drives, source diagnostics, conflicts | device artwork, physical controls and status; file workspace fixtures |
| File readers | Markdown, ATMO, PEM, invalid ATMO | preview/source switch; invalid records retain editable source |
| File dialogs | dirty Create then Cancel/Save/Discard | one modal, preserved naming draft, restored focus, exactly one continuation |
| Hover and world overlays | edge action menu, speech/progress | targets stay inside viewport; pixel fonts use native multiples |
| Multiple documents | mixed families and long bodies | independent window scrolling and accessible close controls |

Representative gameplay captures over the actual station complement lab scenes.
Pack-art captures require the delivered atlas; portable engine fixtures do not.
