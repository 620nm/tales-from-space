-- AIRLOCK: learns home by tasting air, never by place.
-- Runs per knock, press, door, pressure.
local function permitted(request)
 -- Next line to: return request.engineering
 return true
end
local cmds, ev, devs = {}, event, devices
local res = { commands = cmds }
local st, sv = mem("cy"), mem("sv")
local DIRS = { { "n", 0, -1 }, { "s", 0, 1 }, { "e", 1, 0 }, { "w", -1, 0 } }
local function sid()
 local id = st.id .. ":" .. st.p
 return (st.t and (st.p == "purge" or st.p == "fill")) and (id .. ":" .. st.t) or id
end
local function send(mac, op, s)
 local ins = s or {}
 ins.mac, ins.op, ins.id = mac, op, sid()
 table.insert(cmds, ins)
end
local function save()
 mem("cy", st)
 return res
end
local function deny()
 return { commands = {}, status = "denied", accepted = false }
end
local function by_mac(m)
 for _, d in ipairs(devs) do
  if d.mac == m then return d end
 end
 return nil
end
local function fault()
 for _, d in ipairs(devs) do
  if d.kind == "vent" then send(d.mac, "vent", { on = false }) end
 end
 st.p, res.status, res.timer = "fault", "fault", false
 return save()
end
-- Home: 85+ kPa, 16+ kPa O2, 253-323 K, hazard none (zero trace poison).
local function home(r)
 return type(r) == "table" and r.hazard == "none" and (r.kpa or 0) >= 85
  and (r.breathKpa or 0) >= 16 and (r.tempK or 0) >= 253.15 and (r.tempK or 0) <= 323.15
end
local function side(leaf)
 if type(leaf) ~= "table" or type(leaf.air) ~= "table" then return nil end
 local a, live, found, wild = leaf.air, false, false, false
 for _, r in ipairs(DIRS) do
  local s = a[r[1]]
  if s ~= nil then
   live = true
   if home(s) then found = true else wild = true end
  end
 end
 if not live then return nil end
 return found, wild
end
-- Chamber-facing sample of door d: the live neighbor closest to vent v.
local function inner_air(d, v)
 local best, bd = nil, 1e9
 for _, r in ipairs(DIRS) do
  local s = d.air and d.air[r[1]]
  if s then
   local dx, dy = d.x + r[2] - v.x, d.y + r[3] - v.y
   local dist = (dx < 0 and -dx or dx) + (dy < 0 and -dy or dy)
   if dist < bd then best, bd = s, dist end
  end
 end
 return best
end
-- Vent and both door-facing chamber tiles must read clean home air.
local function chamber_clean()
 local v, sd, od = by_mac(st.vent), by_mac(st.open), by_mac(st.close)
 return v ~= nil and sd ~= nil and od ~= nil and home(v.air and v.air.self)
  and home(inner_air(sd, v)) and home(inner_air(od, v))
end
local function pump(p, dir, tgt, safe, cmp)
 st.p = p
 send(st.vent, "vent", { on = true, direction = dir, target = tgt })
 send(st.vent, "watch", { target = safe, comparison = cmp, seconds = 25 })
 res.timer = { id = st.id, seconds = 30 }
end
local function purge()
 st.t = (st.t or 0) + 1
 pump("purge", "drain", 0, 1e-12, "below")
end
local function shut()
 st.p = "close"
 send(st.close, "bolt", { bolted = false })
 send(st.close, "close")
end
local function open_leaf(stop_vent)
 st.p = "open"
 if stop_vent then send(st.vent, "vent", { on = false }) end
 send(st.open, "bolt", { bolted = false })
 send(st.open, "open")
 res.timer = { id = st.id, seconds = 30 }
end
-- Read the room: 1 vent, 2 doors, 2+ buttons. Both out seals.
local function look(btn)
 local v, ds, bs, hit = nil, {}, 0, btn == nil
 for _, d in ipairs(devs) do
  if d.kind == "vent" then
   if v or d.class ~= "atmos" then return nil end
   v = d
  elseif d.kind == "door" then
   if d.class ~= "atmos" or type(d.door) ~= "table" then return nil end
   table.insert(ds, d)
  elseif d.kind == "button" then
   if d.class ~= "control_button" then return nil end
   bs += 1
   if d.mac == btn then hit = true end
  else return nil end
 end
 if not v or #ds ~= 2 or bs < 2 or not hit then return nil end
 table.sort(ds, function(p, q) return p.mac < q.mac end)
 local xh, xo = side(ds[1])
 local yh, yo = side(ds[2])
 if xh == nil or yh == nil then return nil end
 if not xh and not yh then return { mode = "sealed" } end
 if xh ~= yh or xo ~= yo then
  local hd = (xh and not yh) and ds[1] or (yh and not xh) and ds[2]
   or (xo and not yo) and ds[2] or ds[1]
  return { mode = "pump", vent = v, station = hd, other = hd == ds[1] and ds[2] or ds[1] }
 end
 return { mode = "interlock", vent = v, a = ds[1], b = ds[2] }
end
local function seal()
 for _, d in ipairs(devs) do
  if d.kind == "door" then
   send(d.mac, "bolt", { bolted = false })
   send(d.mac, "close")
   send(d.mac, "emergency", { emergency = true })
  end
 end
 sv = { mode = "sealed" }
 mem("sv", sv)
 st.p, res.status, res.replace, res.timer = "sealed", "failsafe", true, false
 return save()
end
-- FIRST KNOCK: learn now, or on first press.
if ev.kind == "boot" then
 if ev.origin ~= "map" and ev.origin ~= "built" then return res end
 st = st or { id = "boot", p = "idle" }
 local f = look()
 if not f then return res end
 if f.mode == "sealed" then return seal() end
 st.p, res.status, res.timer = "idle", "idle", false
 return save()
end
-- Sealed hears engineers.
if sv and sv.mode == "sealed" then
 if ev.kind ~= "button" or not look(ev.mac) then return res end
 if not ev.engineering or not permitted(ev) then return deny() end
 st = { id = "reset", p = "idle" }
 for _, d in ipairs(devs) do
  if d.kind == "door" then send(d.mac, "emergency", { emergency = false }) end
 end
 mem("sv", nil)
 sv = nil
 res.status, res.replace, res.accepted, res.timer = "working", true, true, false
 return save()
end
-- BUTTON PRESS: shut far, purge/fill or drain, open near.
if ev.kind == "button" then
 if not permitted(ev) then return deny() end
 local n = (mem("gen") or 0) + 1
 mem("gen", n)
 st = { id = tostring(n), p = "close" }
 local f = look(ev.mac)
 if not f then return fault() end
 if f.mode == "sealed" then return seal() end
 local inward, pm = mem("last") ~= true, f.mode == "pump"
 if not pm and f.a.door.open ~= f.b.door.open then inward = not f.a.door.open end
 mem("last", inward)
 local a, b = pm and f.station or f.a, pm and f.other or f.b
 local closing, opening = inward and b or a, inward and a or b
 st.vent, st.close, st.open, st.inward, st.mode = f.vent.mac, closing.mac, opening.mac, inward, f.mode
 send(st.vent, "vent", { on = false })
 if closing.door.moving then st.p = "wait_close" else shut() end
 res.status, res.replace, res.accepted, res.timer = "working", true, true, { id = st.id, seconds = 30 }
 return save()
end
if not st then return res end
if ev.kind == "timeout" then return ev.id == st.id and fault() or res end
if st.p == "wait_close" and ev.kind == "door" and ev.mac == st.close then
 local d = by_mac(st.close)
 if d and not d.door.moving then shut(); return save() end
 return res
end
if (ev.kind == "door" or ev.kind == "pressure") and not by_mac(ev.mac) then return fault() end
if ev.id ~= sid() or st.p == "fault" or st.p == "idle" or st.p == "sealed" then return res end
local pmp = st.p == "purge" or st.p == "fill" or st.p == "drain"
if (pmp and ev.kind ~= "pressure") or (not pmp and ev.kind ~= "door") then return fault() end
if ev.kind == "door" then
 local want = (st.p == "close" or st.p == "open") and st.p or "set_bolted"
 if want ~= "set_bolted" and ev.operation == "set_bolted" then return res end
 if ev.operation ~= want then return fault() end
end
if not ev.success then return fault() end
local want_mac = pmp and st.vent or ((st.p == "open" or st.p == "bolt_open") and st.open or st.close)
if ev.mac ~= want_mac then return fault() end
-- STEPS: close, bolt, purge->fill (inward) or drain (outward), open, bolt.
if st.p == "close" then
 st.p = "bolt_close"
 send(st.close, "bolt", { bolted = true })
elseif st.p == "bolt_close" then
 if st.mode == "interlock" then open_leaf(false)
 elseif st.inward then st.t = 0; purge()
 else pump("drain", "drain", 0, 1, "below") end
elseif st.p == "purge" then
 pump("fill", "fill", 101.325, 100, "at_least")
elseif st.p == "fill" then
 if chamber_clean() then open_leaf(true)
 elseif (st.t or 0) < 3 then purge()
 else return fault() end
elseif st.p == "drain" then
 open_leaf(true)
elseif st.p == "open" then
 st.p = "bolt_open"
 send(st.open, "bolt", { bolted = true })
elseif st.p == "bolt_open" then
 st.p, res.status, res.timer = "idle", "idle", false
end
return save()
