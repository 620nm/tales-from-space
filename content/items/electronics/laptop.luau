local action_rules = require("@lib/action_rules")
local android_app = require("@lib/remote/android_app")
local embedded_system = require("@lib/embedded_system")
local laptop_apps = require("@lib/laptop_apps")
local media_drive = require("@lib/media_drive")
local physical_profiles = require("@lib/physical_profiles")
local pipe_panel = require("@lib/pipe_panel")

-- Lid, power and cartridge gestures: tg laptop.dm:68-105 (a closed lid
-- answers self-use with the lid alone), computer.dm:564 (the power
-- button is its own press), computer.dm:557-562 (disk eject).
-- Desktop policy and where this departs from tg are in docs/LAPTOP.md.
local WALLPAPERS = { "wallpaper_bliss", "wallpaper_moonlake" }

local content = {
    id = "laptop",
    category = "devices/computing",
    entity_class = "carried",
    visual_layer = "item",
    motion_response = physical_profiles.loose_item1kg,
    name_label = "lunatic/tfs:entity.laptop.name",
    name = "laptop",
    sprite = "laptop_closed",
    state = "closed",
    states = { "closed", "off", "on" },
    state_sprites = {
        closed = "laptop_closed",
        off = "laptop_off",
        on = "laptop_on",
    },
    gestures = {
        "secondary",
        "alt_primary",
        "shift_ctrl_primary",
        "shift_ctrl_secondary",
    },
    -- What is in the two slots, so an eject row is offered only when
    -- there is something to eject.
    hint_flags = { "media", "card" },
    interaction_labels = {
        -- A hand holding something the laptop takes is there to put it
        -- in, not to pick the laptop up.
        primary = {
            label = "lunatic/tfs:ui.affordance.take",
            held = {
                floppy = "lunatic/tfs:ui.affordance.insert_disk",
                card = "lunatic/tfs:ui.affordance.insert_id",
            },
        },
        -- One press, one step: the lid, then the power button, then the
        -- screen. Each state says which step this gesture is now.
        self = {
            label = "lunatic/tfs:ui.affordance.view_interface",
            states = {
                closed = "lunatic/tfs:ui.affordance.open_lid",
                off = "lunatic/tfs:ui.affordance.power_on",
            },
        },
        secondary = {
            label = "lunatic/tfs:ui.affordance.view_interface",
            states = {
                closed = "lunatic/tfs:ui.affordance.open_lid",
                off = "lunatic/tfs:ui.affordance.power_on",
            },
        },
        alt_primary = {
            label = "lunatic/tfs:ui.desktop.close_lid",
            states = {
                closed = false,
            },
        },
        shift_ctrl_primary = {
            label = "lunatic/tfs:ui.affordance.eject_cartridge",
            only_when = { "media" },
        },
        shift_ctrl_secondary = {
            label = "lunatic/tfs:ui.affordance.eject_id",
            only_when = { "card" },
        },
    },
    acts_on_items = true,
    seats = {
        drive = { accepts = { tags = { "floppy" } } },
        card = {},
    },
    drive = { seat = "drive" },
    files = { capacity = 65536, files = 16 },
    ui = { modules = { "files", "editor" } },
    -- Network endpoint so laptops can join access points and run remote `.app` clients.
    link = { device_link_interface = true, role = "endpoint", class = "terminal" },
    slots = {
        card = { seat = "card", accepts = { equipment = "id" } },
    },
    -- What a map may place: a raised lid and a running machine (the
    -- engine's docs/content-schema/placement.md). A mapped disk rides
    -- the engine's own `media` row.
    placement = {
        open = {
            field = "lunatic/tfs:laptop_open",
            kind = "flag",
            default = false,
            label = "lunatic/tfs:editor.laptop.open",
        },
        powered = {
            field = "lunatic/tfs:laptop_powered",
            kind = "flag",
            default = false,
            label = "lunatic/tfs:editor.laptop.powered",
        },
    },
}

local CLOSED: action_rules.Selector = action_rules.fact("target.state", "closed")
local OFF: action_rules.Selector = action_rules.fact("target.state", "off")
local ON: action_rules.Selector = action_rules.fact("target.state", "on")
local function lid_step(
    gesture: string,
    step: string,
    at: action_rules.Selector
): action_rules.Action
    return action_rules.gesture_use(
        "lid_" .. gesture,
        gesture,
        "lunatic/tfs:ui.affordance." .. step,
        at
    )
end

content.actions = {
    action_rules.primary(
        "connect",
        action_rules.fact("target.has_programming_interface", true),
        action_rules.fact("held.state", "on")
    ),
    -- The hint alone: shown while the laptop is not on and never ready, so it
    -- authorizes nothing; `connect` above is the row such a click is refused by.
    {
        id = "connect_not_ready",
        gesture = "primary",
        route = "held",
        label = "lunatic/tfs:ui.affordance.connect_not_ready",
        visible = { ["not"] = action_rules.fact("held.state", "on") },
        target = action_rules.fact("target.has_programming_interface", true),
        held = false,
        suggest = true,
        suggest_implement = { item = "laptop", state = "on" },
    },
    {
        id = "download_app",
        gesture = "primary",
        route = "held",
        label = "lunatic/tfs:ui.affordance.download_app",
        target = embedded_system.target_selector(),
        held = action_rules.fact("held.state", "on"),
    },
    {
        id = "download_app_not_ready",
        gesture = "primary",
        route = "held",
        label = "lunatic/tfs:ui.affordance.connect_not_ready",
        visible = { ["not"] = action_rules.fact("held.state", "on") },
        target = embedded_system.target_selector(),
        held = false,
        suggest = true,
        suggest_implement = { item = "laptop", state = "on" },
    },
    {
        id = "download_body_app",
        gesture = "primary",
        route = "attack",
        uses_held = true,
        label = "lunatic/tfs:ui.affordance.download_app",
        target = {
            all = {
                action_rules.kind("player"),
                embedded_system.target_selector(),
            },
        },
        held = action_rules.fact("held.state", "on"),
    },
    {
        id = "insert_disk",
        gesture = "primary",
        route = "receiver",
        uses_held = true,
        label = "lunatic/tfs:ui.affordance.insert_disk",
        held = action_rules.fact("held.tag", "floppy"),
    },
    {
        id = "insert_id",
        gesture = "primary",
        route = "receiver",
        uses_held = true,
        label = "lunatic/tfs:ui.affordance.insert_id",
        held = action_rules.fact("held.tag", "card"),
    },
    -- One press, one step: the lid, then the power button, then the screen;
    -- each gesture keeps one id, its row the first step whose state holds.
    lid_step("self", "open_lid", CLOSED),
    lid_step("self", "power_on", OFF),
    lid_step("self", "view_interface", ON),
    lid_step("secondary", "open_lid", CLOSED),
    lid_step("secondary", "power_on", OFF),
    lid_step("secondary", "view_interface", ON),
    action_rules.gesture_use(
        "close_lid",
        "alt_primary",
        "lunatic/tfs:ui.desktop.close_lid",
        { ["not"] = CLOSED }
    ),
    -- An eject is offered only while its slot holds something.
    action_rules.gesture_use(
        "eject_cartridge",
        "shift_ctrl_primary",
        "lunatic/tfs:ui.affordance.eject_cartridge",
        action_rules.fact("target.flag", "media")
    ),
    action_rules.gesture_use(
        "eject_id",
        "shift_ctrl_secondary",
        "lunatic/tfs:ui.affordance.eject_id",
        action_rules.fact("target.flag", "card")
    ),
}

local WALLPAPER_FIELD = "lunatic/tfs:laptop_wallpaper"
local POWERED_FIELD = "lunatic/tfs:laptop_powered"
local OPEN_FIELD = "lunatic/tfs:laptop_open"

if sim ~= nil then
    sim.define("entity_field", WALLPAPER_FIELD, {
        schema = { kind = "enum", values = WALLPAPERS },
        replicate = "server",
    })
    sim.define("entity_field", POWERED_FIELD, { schema = "bool", replicate = "server" })
    sim.define("entity_field", OPEN_FIELD, { schema = "bool", replicate = "server" })
    local behavior = sim.define("behavior", "lunatic/tfs:laptop", { prototype = "laptop" })

    local SLOT_SEATS: { { seat: string, reason: string } } = {
        { seat = "card", reason = "card_insert" },
        { seat = "drive", reason = "media_insert" },
    }
    -- Last hand an actor inserted from, used to break ties when both hands are
    -- empty on eject since Luau has no active-grasper read.
    local last_hand: { [string]: string } = {}

    local function sound(asset: string, at: TileAddress)
        sim.sound.play({ sound = asset, at = at })
    end

    local function site_of(entity: Handle): TileAddress?
        local cur: Handle? = entity
        for _ = 1, 8 do
            if cur == nil then
                return nil
            end
            if cur.tile ~= nil then
                return cur.tile
            end
            cur = sim.custody.holder(cur)
        end
        return nil
    end

    local function document(self: Handle, powered: boolean)
        local card = sim.seat.contents(self, "card")[1] ~= nil
        local cartridge = sim.seat.contents(self, "drive")[1] ~= nil
        local apps = if powered
            then laptop_apps.list_installed(self, embedded_system.meta_of)
            else {}
        local active_app = if powered then android_app.active_view(self) else nil
        local view = {
            kind = "desktop",
            wallpaper = sim.field.get(self, WALLPAPER_FIELD),
            powered = powered,
            card = card,
            cartridge = cartridge,
            apps = apps,
            active_app = active_app,
        }
        local actions: { [string]: number } = { power = 0, close = 0 }
        if powered then
            actions.launch_app = 16
        end
        if active_app ~= nil then
            actions.close_app = 0
        end
        if card then
            actions.eject_id = 0
        end
        if cartridge then
            actions.eject_cartridge = 0
        end
        return view, actions
    end

    local function refresh(self: Handle, powered: boolean)
        local view, actions = document(self, powered)
        ui.update_all({ owner = self, view = view, actions = actions, include_native = powered })
    end

    android_app.set_refresh(function(machine: Handle): ()
        if machine.alive and machine.state ~= "closed" then
            refresh(machine, sim.field.get(machine, POWERED_FIELD) == true)
        end
    end)

    local function close(self: Handle, actor: Handle?)
        sim.field.set({ entity = self, key = OPEN_FIELD, value = false })
        sim.appearance.set_state({ entity = self, state = "closed" })
        embedded_system.close_all(self, actor)
        ui.close_all({ owner = self })
    end

    -- The lid alone: a laptop that kept its charge comes up lit, an
    -- unpowered one shows a dark screen until the power button.
    local function raise(self: Handle)
        sim.field.set({ entity = self, key = OPEN_FIELD, value = true })
        local powered = sim.field.get(self, POWERED_FIELD) == true
        sim.appearance.set_state({ entity = self, state = if powered then "on" else "off" })
    end

    local function switch(self: Handle, powered: boolean, at: TileAddress, actor: Handle?)
        sim.field.set({ entity = self, key = POWERED_FIELD, value = powered })
        sim.appearance.set_state({ entity = self, state = if powered then "on" else "off" })
        sound(if powered then "computer_start" else "computer_end", at)
        if not powered then
            embedded_system.close_all(self, actor)
        end
        refresh(self, powered)
    end

    -- The screen: the file workspace composes only while the machine is
    -- running, so an unpowered desktop opens without native disclosure.
    local function view_interface(self: Handle, user: Handle)
        local powered = sim.field.get(self, POWERED_FIELD) == true
        local view, actions = document(self, powered)
        ui.open({
            viewer = user,
            owner = self,
            view = view,
            actions = actions,
            include_native = powered,
        })
    end

    -- A mapped laptop's lid, power and disk were seeded before this runs,
    -- so the picture and the eject hints follow what it was placed with.
    behavior:handle("entity.initialize.done", { kind = "react" }, function(ev)
        local self = ev.entity
        local index = 1 + math.floor(sim.random_for("wallpaper", self) * #WALLPAPERS)
        sim.field.set({ entity = self, key = WALLPAPER_FIELD, value = WALLPAPERS[index] })
        if sim.field.get(self, OPEN_FIELD) == true then
            raise(self)
        end
        sim.hints.set_flag({
            entity = self,
            flag = "media",
            on = sim.seat.contents(self, "drive")[1] ~= nil,
        })
        sim.hints.set_flag({
            entity = self,
            flag = "card",
            on = sim.seat.contents(self, "card")[1] ~= nil,
        })
    end)

    behavior:handle("interaction.use", { kind = "replace", route = "self" }, function(ev)
        local self = ev.subject
        if ev.gesture == "alt_primary" then
            if self.state ~= "closed" then
                close(self, ev.actor)
            end
        elseif ev.gesture == "shift_ctrl_primary" then
            media_drive.eject(
                self,
                "drive",
                ev.actor,
                ev.at,
                last_hand[tostring(ev.actor)],
                "media_eject"
            )
        elseif ev.gesture == "shift_ctrl_secondary" then
            media_drive.eject(
                self,
                "card",
                ev.actor,
                ev.at,
                last_hand[tostring(ev.actor)],
                "card_eject"
            )
        elseif self.state == "closed" then
            raise(self)
        elseif sim.field.get(self, POWERED_FIELD) ~= true then
            switch(self, true, ev.at, ev.actor)
        else
            view_interface(self, ev.actor)
        end
        return true
    end)

    behavior:handle("interaction.use", { kind = "replace", route = "interact" }, function(ev)
        local self, held = ev.subject, ev.implement
        if held == nil then
            return { replaced = false }
        end
        for _, entry in SLOT_SEATS do
            if self:item_slot_accepts(entry.seat, held) then
                local hand = media_drive.hand_holding(ev.actor, held)
                if hand ~= nil then
                    last_hand[tostring(ev.actor)] = hand
                end
                local landing = self.tile or ev.actor.tile or ev.at
                if hand ~= nil then
                    sim.entity.transfer({
                        entity = held,
                        to = { holder = self, seat = entry.seat },
                        displace_to = { holder = ev.actor, seat = hand },
                        fallback_to = landing,
                        reason = entry.reason,
                    })
                else
                    sim.entity.transfer({
                        entity = held,
                        to = { holder = self, seat = entry.seat },
                        displace_to = landing,
                        reason = entry.reason,
                    })
                end
                return true
            end
        end
        return true
    end)

    local function sync_seat(machine: Handle, seat: string): ()
        if not machine.alive or machine.prototype ~= "laptop" then
            return
        end
        local flag = if seat == "card" then "card" elseif seat == "drive" then "media" else nil
        if flag == nil then
            return
        end
        -- The eject rows are offered off what is in the seats, so the
        -- flags follow every insertion and every ejection.
        sim.hints.set_flag({
            entity = machine,
            flag = flag,
            on = sim.seat.contents(machine, seat)[1] ~= nil,
        })
        if seat == "card" then
            embedded_system.sync_sessions(machine)
        end
        if machine.state ~= "closed" then
            refresh(machine, sim.field.get(machine, POWERED_FIELD) == true)
        end
    end

    sim.handle("entity.transfer.done", { kind = "react" }, function(ev)
        if ev.result ~= "done" then
            return
        end
        local function on_seat(machine: Handle?, seat: string?): ()
            if
                machine == nil
                or not machine.alive
                or machine.prototype ~= "laptop"
                or (seat ~= "card" and seat ~= "drive")
            then
                return
            end
            local at = site_of(machine) or ev.to or ev.from
            if at ~= nil then
                sound(if seat == "card" then "terminal_insert_disc" else "card_slide", at)
            end
            sync_seat(machine, seat)
        end
        on_seat(ev.holder, ev.seat)
        on_seat(ev.from_holder, ev.from_seat)
    end)

    -- Native Files panel eject leaves `drive` without a script transfer command.
    sim.handle("entity.location.changed", { kind = "react" }, function(ev)
        local holder, seat = ev.from_holder, ev.from_seat
        if
            holder ~= nil
            and holder.alive
            and holder.prototype == "laptop"
            and (seat == "drive" or seat == "card")
        then
            sync_seat(holder, seat)
        end
    end)

    -- The step a laptop is missing before it can connect: the lid, then power.
    local function unready(self: Handle): string?
        if self.state == "closed" then
            return "lunatic/tfs:entity.laptop.lid_closed"
        end
        if sim.field.get(self, POWERED_FIELD) ~= true then
            return "lunatic/tfs:entity.laptop.powered_off"
        end
        return nil
    end

    behavior:handle("attack.swing", { kind = "replace", route = "attack" }, function(ev)
        local self = ev.implement
        local target = ev.target
        if self == nil or target == nil then
            return { replaced = false }
        end
        if embedded_system.try_download_app(self, target, ev.actor) then
            return true
        end
        return { replaced = false }
    end)

    -- A shut lock is the engine's to show: the same session opens on the lock
    -- screen and widens once it opens (the engine's docs/pack-ui/server.md).
    behavior:handle("interaction.use", { kind = "replace", route = "use" }, function(ev)
        local self = ev.subject
        local target = (ev.claim and ev.claim.entity) or ev.target
        if embedded_system.try_download_app(self, target, ev.actor) then
            return true
        end
        -- The `connect` row's own fact: anything else keeps its ordinary click.
        local link = target and sim.link_state(target)
        if not link or not link.programming then
            return { replaced = false }
        end
        local missing = unready(self)
        if missing then
            sim.message.send({ recipient = ev.actor, message = sim.msg(missing, {}) })
            return true
        end
        -- The host's half of the engine's contact check (sim/ui/contact.rs), said
        -- here because a refused `ui.open` closes without a word.
        if not sim.is_powered(target) then
            sim.message.send({
                recipient = ev.actor,
                message = sim.msg("lunatic/tfs:entity.laptop.contact_unpowered", {}),
            })
            return true
        end
        local props = sim.property.read(target)
        local is_alarm = target.prototype == "air_alarm"
        local live: { [string]: any }? = nil
        if (props ~= nil and props.parts ~= nil) or is_alarm then
            live = {}
            if props ~= nil and props.parts ~= nil then
                live.keys = { "parts" }
            end
            if is_alarm then
                live.linked = { keys = pipe_panel.LINKED_KEYS }
            end
        end
        ui.open({
            viewer = ev.actor,
            owner = target,
            contact = self,
            contact_state = "on",
            channel = "programming",
            -- The laptop titles the window; the workspace bar names the target.
            view = {
                kind = "programming",
                wallpaper = sim.field.get(self, WALLPAPER_FIELD),
                tool = { name = self.name, sprite = content.state_sprites[self.state] },
            },
            actions = if is_alarm then pipe_panel.REMOTE_ACTIONS else {},
            live = live,
            include_native = true,
        })
        return true
    end)

    -- `connect` / `download_app` refused a laptop that is not on: say which step is missing.
    behavior:handle("interaction.use.refused", { kind = "react", route = "use" }, function(ev)
        local r = ev.action_refusal
        if
            (r.action ~= "connect" and r.action ~= "download_app")
            or r.fact ~= "held.state"
            or r.resolved
        then
            return
        end
        local missing = unready(ev.subject)
        if missing then
            sim.message.send({ recipient = ev.actor, message = sim.msg(missing, {}) })
        end
    end)

    behavior:handle("link.service.reply", { kind = "react" }, embedded_system.on_reply)

    local function on_documents_write_done(ev: DocumentsWriteDonePayload): ()
        embedded_system.on_write_done(ev)
        local machine = ev.subject
        if
            machine == nil
            or not machine.alive
            or machine.prototype ~= "laptop"
            or machine.state ~= "on"
        then
            return
        end
        refresh(machine, true)
    end

    local function on_documents_delete_done(ev: DocumentsDeleteDonePayload): ()
        local machine = ev.subject
        if
            machine == nil
            or not machine.alive
            or machine.prototype ~= "laptop"
            or machine.state ~= "on"
        then
            return
        end
        embedded_system.sync_sessions(machine)
        refresh(machine, true)
    end

    sim.handle("documents.write.done", { kind = "react" }, on_documents_write_done)
    sim.handle("documents.delete.done", { kind = "react" }, on_documents_delete_done)

    behavior:handle("interaction.act", { kind = "replace", route = "act" }, function(ev)
        local self = ev.subject
        if ev.channel ~= nil then
            return embedded_system.on_act(ev)
        end
        if self.state == "closed" then
            return true
        end
        if ev.action == "close" then
            close(self, ev.actor)
        elseif ev.action == "power" then
            switch(self, sim.field.get(self, POWERED_FIELD) ~= true, ev.at, ev.actor)
        elseif ev.action == "launch_app" then
            local uid = laptop_apps.parse_uid(ev.value)
            if uid ~= nil then
                embedded_system.launch(self, ev.actor, uid)
                if self.state == "on" then
                    refresh(self, true)
                end
            end
        elseif embedded_system.on_desktop_act(self, ev.actor, ev.action, ev.value) then
            if self.state == "on" then
                refresh(self, true)
            end
        elseif ev.action == "eject_id" then
            media_drive.eject(
                self,
                "card",
                ev.actor,
                ev.at,
                last_hand[tostring(ev.actor)],
                "card_eject"
            )
        elseif ev.action == "eject_cartridge" then
            media_drive.eject(
                self,
                "drive",
                ev.actor,
                ev.at,
                last_hand[tostring(ev.actor)],
                "media_eject"
            )
        else
            return { replaced = false }
        end
        return true
    end)
end

return content
