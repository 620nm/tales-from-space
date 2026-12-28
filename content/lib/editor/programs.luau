-- Sample environments and documentation for the editor’s program slots.
local limits = require("@lib/atmos/air_alarm_limits")
local readings = require("@lib/atmos/air_alarm_readings")

type SampleAirReading = { kpa: number, breathKpa: number, tempK: number, hazard: string }
type SampleDoorFlags = { open: boolean, powered: boolean, bolted: boolean, emergency: boolean, moving: boolean }
type SampleDeviceRow = {
    mac: string,
    kind: string,
    class: string,
    door: SampleDoorFlags?,
    air: { n: SampleAirReading, s: SampleAirReading }?,
}
type SampleDirectoryRow = { service: string, mac: string, kind: string }
type ControllerSampleEvent = {
    kind: string,
    origin: string?,
    mac: string?,
    sequence: number?,
    engineering: boolean?,
    id: string?,
    operation: string?,
    success: boolean?,
    service: string?,
    request_id: string?,
    payload: { kind: string }?,
}
type ControllerCycleMem = {
    id: string,
    phase: string,
    vent: string,
    close: string,
    open: string,
    inward: boolean,
    mode: string,
}
type ControllerSampleMem = { cy: ControllerCycleMem?, fax: { sequence: number, pending: number }? }
type ControllerSampleEnv = {
    event: ControllerSampleEvent,
    devices: { SampleDeviceRow },
    directory: { SampleDirectoryRow },
    mem: ControllerSampleMem?,
}
type ControllerSample = { label: string, env: ControllerSampleEnv }
type FirelockStatus = "danger" | "clear" | "unknown" | "unconfigured"
type FirelockOrder = "open" | "close"
type FirelockNetwork = {
    id: string,
    name: string,
    status: FirelockStatus,
    parent: string?,
    alarms: { [string]: FirelockOrder },
    mem: { [string]: unknown }?,
}
type FirelockSampleEnv = { networks: { FirelockNetwork } }
type FirelockSample = { label: string, env: FirelockSampleEnv }
type CarrySampleEnv = { content: string, channel: string, source: string, pass: number, mem: { relayed: number }? }
type CarrySample = { label: string, env: CarrySampleEnv }
type ProgramEnvDoc = { name: string, doc: string }

local SAMPLE_AIRLOCK_DEVICES: { SampleDeviceRow } = {
    {
        mac = "02-00-00-00-00-01",
        kind = "door",
        class = "atmos",
        door = { open = false, powered = true, bolted = false, emergency = false, moving = false },
        air = {
            n = { kpa = 101.3, breathKpa = 21.3, tempK = 293.15, hazard = "none" },
            s = { kpa = 101.3, breathKpa = 21.3, tempK = 293.15, hazard = "none" },
        },
    },
    {
        mac = "02-00-00-00-00-02",
        kind = "door",
        class = "atmos",
        door = { open = false, powered = true, bolted = false, emergency = false, moving = false },
        air = {
            n = { kpa = 101.3, breathKpa = 21.3, tempK = 293.15, hazard = "none" },
            s = { kpa = 0.0, breathKpa = 0.0, tempK = 2.7, hazard = "none" },
        },
    },
    { mac = "02-00-00-00-00-03", kind = "vent", class = "atmos" },
    { mac = "02-00-00-00-00-04", kind = "button", class = "control_button" },
    { mac = "02-00-00-00-00-05", kind = "button", class = "control_button" },
}

local SAMPLE_DIRECTORY: { SampleDirectoryRow } = {
    { service = "fax.print", mac = "02-00-00-00-00-10", kind = "fax" },
    { service = "fax.send", mac = "02-00-00-00-00-10", kind = "fax" },
    { service = "fax.send", mac = "02-00-00-00-00-11", kind = "fax" },
    { service = "turbine.control", mac = "02-00-00-00-00-12", kind = "turbine" },
}

local controller_samples: { ControllerSample } = {
    {
        label = "lunatic/tfs:editor.program.sample.controller.boot",
        env = { event = { kind = "boot", origin = "map" }, devices = SAMPLE_AIRLOCK_DEVICES, directory = SAMPLE_DIRECTORY },
    },
    {
        label = "lunatic/tfs:editor.program.sample.controller.button",
        env = {
            event = { kind = "button", mac = "02-00-00-00-00-04", sequence = 1, engineering = true },
            devices = SAMPLE_AIRLOCK_DEVICES,
            directory = SAMPLE_DIRECTORY,
        },
    },
    {
        label = "lunatic/tfs:editor.program.sample.controller.barriers",
        env = {
            event = { kind = "button", mac = "02-00-00-00-00-04", sequence = 1, engineering = false },
            devices = {
                { mac = "02-00-00-00-00-04", kind = "button", class = "control_button" },
                {
                    mac = "02-00-00-00-00-01", kind = "door", class = "barrier",
                    door = { open = false, powered = true, bolted = false, emergency = false, moving = false },
                },
                {
                    mac = "02-00-00-00-00-02", kind = "door", class = "barrier",
                    door = { open = true, powered = true, bolted = false, emergency = false, moving = false },
                },
            },
            directory = SAMPLE_DIRECTORY,
        },
    },
    {
        label = "lunatic/tfs:editor.program.sample.controller.door_closed",
        env = {
            event = { kind = "door", mac = "02-00-00-00-00-02", id = "1:close", operation = "close", success = true },
            devices = SAMPLE_AIRLOCK_DEVICES,
            directory = SAMPLE_DIRECTORY,
            mem = {
                cy = {
                    id = "1",
                    phase = "close",
                    vent = "02-00-00-00-00-03",
                    close = "02-00-00-00-00-02",
                    open = "02-00-00-00-00-01",
                    inward = true,
                    mode = "pump",
                },
            },
        },
    },
    {
        label = "lunatic/tfs:editor.program.sample.controller.service_reply",
        env = {
            event = { kind = "service", service = "fax.print", request_id = "fax:1", payload = { kind = "fax.printed" } },
            devices = SAMPLE_AIRLOCK_DEVICES,
            directory = SAMPLE_DIRECTORY,
            mem = { fax = { sequence = 1, pending = 1 } },
        },
    },
}

local controller_env_docs: { ProgramEnvDoc } = {
    { name = "event", doc = "lunatic/tfs:editor.program.env.controller.event" },
    { name = "devices", doc = "lunatic/tfs:editor.program.env.controller.devices" },
    { name = "directory", doc = "lunatic/tfs:editor.program.env.controller.directory" },
    { name = "mem", doc = "lunatic/tfs:editor.program.env.controller.mem" },
}

local carry_samples: { CarrySample } = {
    {
        label = "lunatic/tfs:editor.program.sample.carry.common",
        env = { content = "All decks report nominal pressure.", channel = "Common", source = "Chief Engineer", pass = 1 },
    },
    {
        label = "lunatic/tfs:editor.program.sample.carry.engineering",
        env = { content = "Distribution line pressure low in aft corridor.", channel = "Wrench", source = "Station Engineer", pass = 1 },
    },
    {
        label = "lunatic/tfs:editor.program.sample.carry.relay_hop",
        env = { content = "Check in on north wing bulkhead.", channel = "Watchline", source = "Security Officer", pass = 2, mem = { relayed = 1 } },
    },
}

local carry_env_docs: { ProgramEnvDoc } = {
    { name = "content", doc = "lunatic/tfs:editor.program.env.carry.content" },
    { name = "channel", doc = "lunatic/tfs:editor.program.env.carry.channel" },
    { name = "source", doc = "lunatic/tfs:editor.program.env.carry.source" },
    { name = "pass", doc = "lunatic/tfs:editor.program.env.carry.pass" },
    { name = "mem", doc = "lunatic/tfs:editor.program.env.carry.mem" },
}

-- Trial memory is independent for each row. A removed card has no store.
local function example_side(id: string, name: string, parent: string?, status: FirelockStatus): FirelockNetwork
    local alarms: { [string]: FirelockOrder } = {}
    if status == "danger" or status == "clear" then
        alarms[id .. "_alarm"] = if status == "danger" then "close" else "open"
    end
    return {
        id = id,
        name = name,
        parent = parent,
        status = status,
        alarms = alarms,
        mem = if status == "unknown" then nil else { ["$mem"] = { danger = false } },
    }
end

local function firelock_trial(label: string, a: FirelockStatus, b: FirelockStatus): FirelockSample
    return {
        label = label,
        env = {
            networks = {
                example_side("side_a", "Side A", "01-02-03-04-05-06", a),
                example_side("side_b", "Side B", if b == "unconfigured" then nil else "11-12-13-14-15-16", b),
            },
        },
    }
end

local firelock_samples: { FirelockSample } = {
    firelock_trial("lunatic/tfs:editor.program.sample.firelock.hazard", "danger", "clear"),
    firelock_trial("lunatic/tfs:editor.program.sample.firelock.clear", "clear", "clear"),
    firelock_trial("lunatic/tfs:editor.program.sample.firelock.unknown", "unknown", "unconfigured"),
}

local firelock_env_docs: { ProgramEnvDoc } = {
    { name = "networks", doc = "lunatic/tfs:editor.program.env.firelock.networks" },
    { name = "mem", doc = "lunatic/tfs:editor.program.env.firelock.mem" },
}

-- Use the same limits as a fresh wall unit. The hazard case includes a
-- healthy local reading and a dangerous reading from a linked sensor.
local function alarm_sample(label: string, level: limits.AlertLevel, pressure: number)
    local rows: { readings.Reading } = {}
    rows[1] = {
        mac = "02-00-00-00-00-02", class = "sensor", level = level,
        cause = if level == "none" then nil else "pressure", kPa = pressure, K = 293.15,
    }
    rows[#rows + 1] = {
        mac = "02-00-00-00-00-01", class = "atmos_alarm", level = "none",
        kPa = 101.325, K = 293.15,
    }
    return {
        label = label,
        env = {
            event = { kind = "reading", manual = false },
            readings = rows,
            limits = readings.guest_limits(limits.set_of({}, "standard")),
        },
    }
end

local programs = {
    slots = {
        alarm = {
            samples = {
                alarm_sample("lunatic/tfs:editor.program.sample.alarm.hazard", "hazard", 10),
                alarm_sample("lunatic/tfs:editor.program.sample.alarm.warning", "warning", 40),
                alarm_sample("lunatic/tfs:editor.program.sample.alarm.clear", "none", 101.325),
            },
            env = {
                { name = "event", doc = "lunatic/tfs:editor.program.env.alarm.event" },
                { name = "readings", doc = "lunatic/tfs:editor.program.env.alarm.readings" },
                { name = "limits", doc = "lunatic/tfs:editor.program.env.alarm.limits" },
            },
        },
        controller = { samples = controller_samples, env = controller_env_docs },
        carry = { samples = carry_samples, env = carry_env_docs },
        firelock = { samples = firelock_samples, env = firelock_env_docs },
    },
}

return table.freeze(programs)
