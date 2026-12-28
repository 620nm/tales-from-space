-- The window a held laptop opens on a device it touches (docs/LAPTOP.md,
-- "Contact programming"): which devices take one, what stands in it beside the
-- engine's files and programs, and keeping that current.
--
-- The engine ends a contact when the laptop, the reach or the power goes, and
-- draws its own lock screen for a network lock (its docs/pack-ui/server.md). It
-- knows no latch: a box locked by one is refused here, and its windows shut with
-- it. Nothing asks the pack about a file or program act, so that closing is what
-- keeps a locked box from being programmed.
local air_alarm_control = require("@lib/atmos/air_alarm_control")
local area_box = require("@lib/power/area_box")
local area_power_program = require("@lib/power/area_power_program")
local chamber_watch = require("@lib/closets/chamber_watch")
local device_link = require("@lib/device_link")
local light_flags = require("@lib/light_flags")
local light_page = require("@lib/light_page")
local pipe_panel = require("@lib/pipe_panel")

local laptop_contact = {}

-- What a window says about the laptop it is worked through.
export type ContactFrame = {
    kind: "programming",
    wallpaper: string?,
    tool: { name: string?, sprite: string },
}
type PageKey = "light" | "alarm" | "fault"
type Contact = {
    id: number,
    viewer: Handle,
    target: Handle,
    frame: ContactFrame,
    live: UiLiveFeed?,
    faulted: boolean, -- as last shown, for a device in `FAULTS`
}
-- `word` picks the notice's sentence (ui/files-programs.ts).
type FaultSource = { read field: string, read word: "box" | "chamber" }

local CHANNEL = light_page.CHANNEL
local ALARM = "air_alarm"
local ALARM_LOCKED = "lunatic/tfs:ui.air_alarm.locked"
local UPDATE_TOKEN = "laptop_contact"
local LIGHT_ACTIONS: { [string]: number } = {
    light_color = light_page.ACTIONS.light_color,
    light_brightness = light_page.ACTIONS.light_brightness,
}
table.freeze(LIGHT_ACTIONS)

-- Devices with program slots that may have no network address to be known by.
local ADDRESSLESS: { [string]: boolean } = {
    [ALARM] = true,
    [light_flags.PROTOTYPE] = true,
    apc = true,
    apc_no_cell = true,
    cadaver_chamber = true,
    ["cadaver_chamber.cadaver"] = true,
    firelock = true,
    ["firelock.heavy"] = true,
    firelock_edge = true,
}
table.freeze(ADDRESSLESS)

local POWER_FAULT: FaultSource = { field = area_power_program.FAULT, word = "box" }
local CHAMBER_FAULT: FaultSource = { field = chamber_watch.FAULT, word = "chamber" }
local FAULTS: { [string]: FaultSource } = {
    apc = POWER_FAULT,
    apc_no_cell = POWER_FAULT,
    apn = POWER_FAULT,
    cadaver_chamber = CHAMBER_FAULT,
    ["cadaver_chamber.cadaver"] = CHAMBER_FAULT,
}
table.freeze(FAULTS)

-- The windows open on each device, oldest first, by `tostring` of the device. A
-- lost row only stops a window's redraws; one the engine closed on its own goes
-- when its next redraw is refused.
local contacts: { [string]: { Contact } } = {}
local next_id = 0

-- Whether a laptop touched to `target` opens a window on it.
function laptop_contact.accepts(target: Handle): boolean
    local link = sim.link_state(target)
    if link ~= nil then
        return link.programming
    end
    local prototype = target.prototype
    return prototype ~= nil and ADDRESSLESS[prototype] == true
end

-- Why a device locked by a latch takes no laptop, or nil.
function laptop_contact.refusal(target: Handle): string?
    local link = sim.link_state(target)
    if (link ~= nil and link.locked ~= nil) or not device_link.locked(target) then
        return nil
    end
    return if target.prototype == ALARM then ALARM_LOCKED else area_box.COVER_LOCKED
end

-- Forgets the contact numbered `id`. The list is replaced and never edited, so
-- a caller may be walking it.
local function forget(id: number): ()
    for key, open in contacts do
        for index, contact in open do
            if contact.id == id then
                if #open == 1 then
                    contacts[key] = nil
                else
                    local rest = table.clone(open)
                    table.remove(rest, index)
                    contacts[key] = rest
                end
                return
            end
        end
    end
end

local function view_with(frame: ContactFrame, key: PageKey, page: unknown): { [string]: any }
    return { kind = frame.kind, wallpaper = frame.wallpaper, tool = frame.tool, [key] = page }
end

local function push(
    contact: Contact,
    key: PageKey,
    page: unknown,
    actions: { [string]: number }
): ()
    local refused = ui.update({
        viewer = contact.viewer,
        owner = contact.target,
        channel = CHANNEL,
        view = view_with(contact.frame, key, page),
        actions = actions,
        live = contact.live,
        token = { kind = UPDATE_TOKEN, id = contact.id },
    })
    if refused ~= nil then
        forget(contact.id)
    end
end

local function fault_of(target: Handle): (FaultSource?, boolean)
    local source = FAULTS[target.prototype or ""]
    if source == nil then
        return nil, false
    end
    return source, sim.field.get(target, source.field) == true
end

local function live_feed(target: Handle): UiLiveFeed?
    local rows = sim.property.read(target)
    local keys = if rows ~= nil and rows.parts ~= nil then { "parts" } else nil
    if target.prototype == ALARM then
        return { keys = keys, linked = { keys = pipe_panel.LINKED_KEYS } }
    end
    return if keys ~= nil then { keys = keys } else nil
end

-- Opens `target` to `viewer` through the running `laptop` in their hand, whose
-- `on_state` is the state it must stay in. The caller asked `accepts` and
-- `refusal` first.
function laptop_contact.open(
    laptop: Handle,
    on_state: string,
    target: Handle,
    viewer: Handle,
    frame: ContactFrame
): ()
    local fault, faulted = fault_of(target)
    local view: { [string]: any } =
        { kind = frame.kind, wallpaper = frame.wallpaper, tool = frame.tool }
    local actions: { [string]: number } = {}
    local light = light_page.view(target)
    if light ~= nil then
        view, actions = view_with(frame, "light", light), LIGHT_ACTIONS
    elseif target.prototype == ALARM then
        local window, acts = air_alarm_control.window(target)
        view, actions = view_with(frame, "alarm", window), acts
    elseif fault ~= nil and faulted then
        view = view_with(frame, "fault", fault.word)
    end

    local live = live_feed(target)
    local refused = ui.open({
        viewer = viewer,
        owner = target,
        contact = laptop,
        contact_state = on_state,
        channel = CHANNEL,
        view = view,
        actions = actions,
        live = live,
        include_native = true,
    })
    if refused ~= nil then
        return
    end
    next_id += 1
    local open: { Contact } = {}
    for _, contact in contacts[tostring(target)] or {} do
        if contact.viewer ~= viewer then
            open[#open + 1] = contact
        end
    end
    open[#open + 1] = {
        id = next_id,
        viewer = viewer,
        target = target,
        frame = frame,
        live = live,
        faulted = faulted,
    }
    contacts[tostring(target)] = open
end

-- Every light relit comes through here, so one nobody is looking at costs two
-- lookups at most.
local function on_light(light: Handle, watts: number?): ()
    if next(contacts) == nil then
        return
    end
    local open = contacts[tostring(light)]
    local page = if open ~= nil then light_page.view(light, watts) else nil
    if open == nil or page == nil then
        return
    end
    for _, contact in open do
        push(contact, "light", page, LIGHT_ACTIONS)
    end
end

local function on_alarm(
    alarm: Handle,
    window: { [string]: any },
    acts: { [string]: number }
): ()
    for _, contact in contacts[tostring(alarm)] or {} do
        push(contact, "alarm", window, acts)
    end
end

-- Once a second: nothing announces that a power box's or a chamber's program
-- stopped, so the open windows are asked.
function laptop_contact.refresh(): ()
    local names: { string } = {}
    for name in contacts do
        names[#names + 1] = name
    end
    table.sort(names)
    for _, name in names do
        local open = contacts[name]
        local target = open[1].target
        if not target.alive then
            contacts[name] = nil
            continue
        end
        local fault, faulted = fault_of(target)
        if fault == nil then
            continue
        end
        for _, contact in open do
            if contact.faulted ~= faulted then
                contact.faulted = faulted
                push(contact, "fault", if faulted then fault.word else nil, {})
            end
        end
    end
end

-- `latch.changed` for anything: a lock shut on a device closes its windows,
-- whoever shut it. `contacts` may have lost one that is still open, and the
-- engine would let it go on programming a locked box, so it is never asked.
function laptop_contact.on_latch(ev: LatchChangedPayload): ()
    if ev.latch ~= device_link.LOCK or not ev.on then
        return
    end
    contacts[tostring(ev.subject)] = nil
    ui.close_all({ owner = ev.subject, channel = CHANNEL })
end

-- `ui.update.done`: a window the engine had closed takes no more redraws.
function laptop_contact.on_update_done(ev: UiUpdateDonePayload): ()
    if ev.result == "done" or ev.reason == "viewer_disabled" or type(ev.token) ~= "table" then
        return
    end
    local token = ev.token :: { [string]: unknown }
    if token.kind == UPDATE_TOKEN and type(token.id) == "number" then
        forget(token.id)
    end
end

function laptop_contact.reset(): ()
    table.clear(contacts)
    next_id = 0
end

function laptop_contact.register(): ()
    light_flags.watch(on_light)
    air_alarm_control.watch(on_alarm)
end

return laptop_contact
