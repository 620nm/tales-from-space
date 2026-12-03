local physical_profiles = require("@lib/physical_profiles")
local action_rules = require("@lib/action_rules")

-- Lid, power and cartridge gestures: tg laptop.dm:68-105 (a closed lid
-- answers self-use with the lid alone), computer.dm:564 (the power
-- button is its own press), computer.dm:557-562 (disk eject).
-- Desktop policy and where this departs from tg are in docs/LAPTOP.md.
local WALLPAPERS = { "wallpaper_bliss", "wallpaper_moonlake" }

local content = {
    id = "laptop",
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
    card_slot = { seat = "card", equipment = "id" },
    -- What a map may place: a raised lid and a running machine (the
    -- engine's docs/content-schema/placement.md). A mapped disk rides
    -- the engine's own `media` row.
    placement = {
        open = {
            var = "lunatic/tfs:laptop_open",
            kind = "flag",
            default = false,
            label = "lunatic/tfs:editor.laptop.open",
        },
        powered = {
            var = "lunatic/tfs:laptop_powered",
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

if sim ~= nil then
    sim.define("script_var", "lunatic/tfs:laptop_wallpaper", { replicate = "server" })
    sim.define("script_var", "lunatic/tfs:laptop_powered", { replicate = "server" })
    sim.define("script_var", "lunatic/tfs:laptop_open", { replicate = "server" })
    local behavior = sim.define("behavior", "lunatic/tfs:laptop", { prototype = "laptop" })

    local function sound(asset: string, at: TileAddress)
        sim.sound.play({ sound = asset, at = at })
    end

    local function document(self: Handle, powered: boolean)
        local card = self:item_slot("card") ~= nil
        local cartridge = self:item_slot("media") ~= nil
        local view = {
            kind = "desktop",
            wallpaper = self.vars.laptop_wallpaper,
            powered = powered,
            card = card,
            cartridge = cartridge,
        }
        local actions: { [string]: number } = { power = 0, close = 0 }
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

    local function close(self: Handle)
        self.vars.laptop_open = false
        sim.appearance.set_state({ entity = self, state = "closed" })
        ui.close_all({ owner = self })
    end

    -- The lid alone: a laptop that kept its charge comes up lit, an
    -- unpowered one shows a dark screen until the power button.
    local function raise(self: Handle)
        self.vars.laptop_open = true
        local powered = self.vars.laptop_powered == true
        sim.appearance.set_state({ entity = self, state = if powered then "on" else "off" })
    end

    local function switch(self: Handle, powered: boolean, at: TileAddress)
        self.vars.laptop_powered = powered
        sim.appearance.set_state({ entity = self, state = if powered then "on" else "off" })
        sound(if powered then "computer_start" else "computer_end", at)
        refresh(self, powered)
    end

    -- The screen: the file workspace composes only while the machine is
    -- running, so an unpowered desktop opens without native disclosure.
    local function view_interface(self: Handle, user: Handle)
        local powered = self.vars.laptop_powered == true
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
        self.vars.laptop_wallpaper = WALLPAPERS[index]
        if self.vars.laptop_open == true then
            raise(self)
        end
        for _, slot in ipairs({ "media", "card" }) do
            sim.hints.set_flag({ entity = self, flag = slot, on = self:item_slot(slot) ~= nil })
        end
    end)

    behavior:handle("interaction.use", { kind = "replace", route = "self" }, function(ev)
        local self = ev.subject
        if ev.gesture == "alt_primary" then
            if self.state ~= "closed" then
                close(self)
            end
        elseif ev.gesture == "shift_ctrl_primary" then
            if self:item_slot("media") ~= nil then
                sim.item_slot.eject({ subject = self, slot = "media" })
            end
        elseif ev.gesture == "shift_ctrl_secondary" then
            if self:item_slot("card") ~= nil then
                sim.item_slot.eject({ subject = self, slot = "card" })
            end
        elseif self.state == "closed" then
            raise(self)
        elseif self.vars.laptop_powered ~= true then
            switch(self, true, ev.at)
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
        for _, slot in ipairs({ "card", "media" }) do
            if self:item_slot_accepts(slot, held) then
                sim.item_slot.insert({ subject = self, item = held, slot = slot })
                return true
            end
        end
        return true
    end)

    behavior:handle("item_slot.changed.done", { kind = "react" }, function(ev)
        if ev.outcome ~= "completed" then
            return
        end
        sound(if ev.slot == "card" then "terminal_insert_disc" else "card_slide", ev.at)
        -- The eject rows are offered off what is in the slots, so the
        -- flags follow every insertion and every ejection.
        sim.hints.set_flag({
            entity = ev.subject,
            flag = if ev.slot == "card" then "card" else "media",
            on = ev.subject:item_slot(ev.slot) ~= nil,
        })
        if ev.subject.state ~= "closed" then
            refresh(ev.subject, ev.subject.vars.laptop_powered == true)
        end
    end)

    -- The step a laptop is missing before it can connect: the lid, then power.
    local function unready(self: Handle): string?
        if self.state == "closed" then
            return "lunatic/tfs:entity.laptop.lid_closed"
        end
        if self.vars.laptop_powered ~= true then
            return "lunatic/tfs:entity.laptop.powered_off"
        end
        return nil
    end

    -- A shut lock is the engine's to show: the same session opens on the lock
    -- screen and widens once it opens (the engine's docs/pack-ui/server.md).
    behavior:handle("interaction.use", { kind = "replace", route = "use" }, function(ev)
        local self, target = ev.subject, ev.claim and ev.claim.entity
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
        ui.open({
            viewer = ev.actor,
            owner = target,
            contact = self,
            contact_state = "on",
            channel = "programming",
            -- The laptop titles the window; the workspace bar names the target.
            view = {
                kind = "programming",
                wallpaper = self.vars.laptop_wallpaper,
                tool = { name = self.name, sprite = content.state_sprites[self.state] },
            },
            actions = {},
            include_native = true,
        })
        return true
    end)

    -- `connect` refused a laptop that is not on: say which step is missing.
    behavior:handle("interaction.use.refused", { kind = "react", route = "use" }, function(ev)
        local r = ev.action_refusal
        if r.action ~= "connect" or r.fact ~= "held.state" or r.resolved then
            return
        end
        local missing = unready(ev.subject)
        if missing then
            sim.message.send({ recipient = ev.actor, message = sim.msg(missing, {}) })
        end
    end)

    behavior:handle("interaction.act", { kind = "replace", route = "act" }, function(ev)
        local self = ev.subject
        if self.state == "closed" then
            return true
        end
        if ev.action == "close" then
            close(self)
        elseif ev.action == "power" then
            switch(self, self.vars.laptop_powered ~= true, ev.at)
        elseif ev.action == "eject_id" then
            sim.item_slot.eject({ subject = self, slot = "card" })
        elseif ev.action == "eject_cartridge" then
            sim.item_slot.eject({ subject = self, slot = "media" })
        else
            return { replaced = false }
        end
        return true
    end)
end

return content
