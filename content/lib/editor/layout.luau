-- Palette order, conduit sections and view presets for the station editor.
type PaletteSectionDecl = {
    key: string,
    label: string,
    icon: string?,
    categories: { string }?,
    lenses: { string }?,
    bands: { string }?,
}
type CategoryPlace = { section: string, category: string }
type SharedCategoryHeading = { section: string, category: string, label: string }
type SharedCategoryDecl = { from: { CategoryPlace }, shown_in: { SharedCategoryHeading } }
type PaletteLayoutDecl = {
    sections: { PaletteSectionDecl },
    homes: { [string]: string },
    conduit_sections: { [string]: string }?,
    shared_categories: { SharedCategoryDecl }?,
}
type StrataFilterDecl = { layers: { string }?, conduits: { string }?, placed: { string }?, decals: boolean? }
type ViewPresetDecl = { key: string, label: string, lens: string, show: StrataFilterDecl?, dim: { string }? }

local palette_layout: PaletteLayoutDecl = {
    sections = {
        {
            key = "build",
            label = "lunatic/tfs:editor.section.build",
            icon = "wall-0",
            categories = { "floors", "walls", "windows", "doors", "frames", "stairs" },
            bands = { "open_air", "terrain" },
        },
        {
            key = "natural",
            label = "lunatic/tfs:editor.section.natural",
            icon = "terrain_silicate_rough_flat_1",
            categories = { "ground/level", "ground/shape", "ground/material", "ground/cover", "ground/liquid", "terrain", "natural" },
            bands = { "subterrain", "terrain" },
        },
        {
            key = "piping",
            label = "lunatic/tfs:editor.section.piping",
            icon = "vent_off",
            categories = {
                "pipe/standard",
                "pipe/multi_level",
                "pipe/radiator_pipe",
                "atmospheres",
                "supplies",
                "matter_blends",
                "controls",
                "room",
                "drainage",
                "inline",
                "storage",
            },
            lenses = { "subfloor", "blend" },
        },
        {
            key = "power",
            label = "lunatic/tfs:editor.section.power",
            icon = "apc",
            categories = { "power/cable", "power/multi_level", "distribution", "generation", "links" },
            lenses = { "subfloor", "device_links" },
        },
        {
            key = "machines",
            label = "lunatic/tfs:editor.section.machines",
            icon = "chem_dispenser",
            categories = { "medical", "chemistry", "process", "computers", "vendors", "office", "fabrication", "comms", "kitchen" },
        },
        {
            key = "furniture",
            label = "lunatic/tfs:editor.section.furniture",
            icon = "locker",
            categories = { "tables", "seating", "beds", "storage" },
        },
        {
            key = "equipment",
            label = "lunatic/tfs:editor.section.equipment",
            icon = "toolbox",
            categories = {
                "tools",
                "wearables",
                "medical",
                "security",
                "fittings",
                "machine components",
                "parts",
                "containers",
                "food",
                "weapons",
            },
        },
        {
            key = "mobs",
            label = "lunatic/tfs:editor.section.mobs",
            icon = "android",
            categories = { "robotics", "mobs" },
        },
        {
            key = "markers",
            label = "lunatic/tfs:editor.section.markers",
            icon = "marker_player_spawn",
            categories = { "spawns" },
        },
        {
            key = "decor",
            label = "lunatic/tfs:editor.section.decor",
            icon = "nfpa_704_placard",
            categories = { "decals", "signs", "posters", "lighting" },
        },
    },
    homes = {
        compositions = "build",
        terrain = "natural",
        matter_blends = "piping",
        conduits = "power",
        decals = "decor",
        structures = "build",
        machines = "machines",
        items = "equipment",
        mobs = "mobs",
    },
    conduit_sections = {
        power = "power",
        pipe = "piping",
    },
    shared_categories = {
        -- One fitting carries pipes and cables, so both sections offer it.
        {
            from = {
                { section = "piping", category = "pipe/spine" },
                { section = "piping", category = "pipe/hatch" },
            },
            shown_in = {
                { section = "piping", category = "pipe/multi_level", label = "lunatic/tfs:editor.category.pipe_multi_level" },
                { section = "power", category = "power/multi_level", label = "lunatic/tfs:editor.category.power_multi_level" },
            },
        },
    },
}

local views: { ViewPresetDecl } = {
    { key = "piping", label = "lunatic/tfs:editor.view.piping", lens = "subfloor", show = { conduits = { "pipe" } }, dim = { "placed", "decals" } },
    { key = "power", label = "lunatic/tfs:editor.view.power", lens = "subfloor", show = { conduits = { "power" } }, dim = { "placed", "decals" } },
    { key = "links", label = "lunatic/tfs:editor.view.links", lens = "device_links", dim = { "decals", "item" } },
    { key = "atmosphere", label = "lunatic/tfs:editor.view.atmosphere", lens = "blend", dim = { "placed", "decals" } },
}

return table.freeze({ palette_layout = palette_layout, views = views })
