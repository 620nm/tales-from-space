-- Ionizing radiation kinds, shielding materials, and field solver defaults.
--
-- Physical sources (unit conversion: 1 cm2/g = 0.1 m2/kg):
--   * Photons (`gamma`, 1.0 MeV reference): NIST XCOM mass attenuation
--     (`mu/rho`) and mass energy-absorption (`mu_en/rho`); ICRU-44 soft
--     tissue `mu_en/rho = 0.003074 m2/kg`.
--   * Radiation weighting (`weighting_factor`, `w_R`): ICRP Publication 103
--     (2007), Table 2 and eq. 4.3 (`alpha = 20`, `beta = 1`, `gamma = 1`,
--     fast 1-2 MeV fission `neutron = 20`).
--   * Alphas (`alpha`, ~5 MeV): NIST ASTAR CSDA stopping range in dry air
--     (`0.0426 kg/m2` -> `mu/rho ~ 5 / R_CSDA ~ 120 m2/kg`, stopping >99%
--     within 3.6 cm of 1 atm air).
--   * Betas (`beta`, single band at 0.25 MeV max): Katz-Penfold empirical
--     mass attenuation `1.7 * E_max^(-1.14) = 8.2 m2/kg` (NIST ESTAR). Stops
--     completely inside glass (>= 2 mm) and metal vessels while remaining
--     detectable close up in open air (docs/RADIATION.md, single-band beta).
--   * Fast neutrons (`neutron`, 1-2 MeV fission spectrum): ENDF/B and
--     Chapman-Storrs macroscopic removal cross-sections (`Sigma_R / rho`),
--     and ICRU 63 / ICRP 116 kerma-to-flux ratio `0.012 m2/kg` in soft tissue.
--   * Fictional alloy `plasteel`: approximated as a 50/50 Fe-W composite
--     from NIST XCOM (docs/RADIATION.md, plasteel shielding).
--
-- Shared kind and material IDs match shielding declarations across
-- `content/compositions.luau`, `content/structures/`, `content/items/`, and
-- `content/terrain.luau`.
return {
    kinds = {
        alpha = {
            -- ICRP 103 Table 2: alpha particles w_R = 20.
            weighting_factor = 20.0,
            -- NIST ASTAR ~5 MeV stopping benchmark; internal alpha deposits
            -- (1 - 0) = 100% directly into body mass_kg.
            tissue_absorption_m2_per_kg = 0.010,
            falloff = "inverse_square",
            -- ~43 um range in soft tissue: zero alpha power escapes a body.
            internal_outward_fraction = 0.0,
            -- Dry air / light-matter fallback (~3.6 cm stopping range at 1 atm).
            default_attenuation_m2_per_kg = 120.0,
        },
        beta = {
            -- ICRP 103 Table 2: electrons/betas w_R = 1.
            weighting_factor = 1.0,
            -- NIST ESTAR soft-tissue stopping benchmark.
            tissue_absorption_m2_per_kg = 0.010,
            falloff = "inverse_square",
            -- Soft-to-medium beta range in tissue is < 1 mm: 100% deposits internally.
            internal_outward_fraction = 0.0,
            -- Katz-Penfold 0.25 MeV single-band fallback (docs/RADIATION.md).
            default_attenuation_m2_per_kg = 8.2,
        },
        gamma = {
            -- ICRP 103 Table 2: photons w_R = 1.
            weighting_factor = 1.0,
            -- NIST XCOM / ICRU-44 soft tissue mu_en/rho at 1.0 MeV.
            tissue_absorption_m2_per_kg = 0.003074,
            falloff = "inverse_square",
            -- ~50% of 1 MeV photon energy escapes an adult torso (exp(-0.007 * 100)).
            internal_outward_fraction = 0.50,
            -- NIST XCOM dry air mu/rho at 1.0 MeV (typical light-element Compton value).
            default_attenuation_m2_per_kg = 0.006358,
        },
        neutron = {
            -- ICRP 103 eq. 4.3: 1-2 MeV fission peak w_R = 20.
            weighting_factor = 20.0,
            -- ICRU 63 / ICRP 116 kerma-to-flux ratio in soft tissue at 1-2 MeV.
            tissue_absorption_m2_per_kg = 0.012,
            falloff = "inverse_square",
            -- Fast-neutron escape fraction from an adult torso (exp(-0.0095 * 100)).
            internal_outward_fraction = 0.40,
            -- ENDF/B & Chapman-Storrs dry air fast-neutron removal fallback.
            default_attenuation_m2_per_kg = 0.00410,
        },
    },
    materials = {
        -- Dry air (75.5% N, 23.2% O, 1.3% Ar by mass; 1.205 kg/m3 at 20 C, 1 atm).
        air = {
            attenuation_m2_per_kg = {
                alpha = 120.0,
                beta = 8.2,
                gamma = 0.006358,
                neutron = 0.00410,
            },
            absorption_m2_per_kg = { gamma = 0.002789 },
        },
        -- Liquid water / ice (H2O; 1000 kg/m3; 11.2% H gives high neutron removal).
        water = {
            attenuation_m2_per_kg = {
                alpha = 120.0,
                beta = 8.2,
                gamma = 0.007072,
                neutron = 0.01030,
            },
            absorption_m2_per_kg = { gamma = 0.003103 },
        },
        -- Polyethylene / HDPE plastic ((CH2)n; 950 kg/m3; 14.4% H excels at neutrons).
        plastic = {
            attenuation_m2_per_kg = {
                alpha = 120.0,
                beta = 8.2,
                gamma = 0.007268,
                neutron = 0.01210,
            },
            absorption_m2_per_kg = { gamma = 0.003190 },
        },
        -- Dry cellulose/lignin wood ((C6H10O5)n; ~650 kg/m3; ~6.2% H).
        wood = {
            attenuation_m2_per_kg = {
                alpha = 110.0,
                beta = 8.2,
                gamma = 0.006750,
                neutron = 0.00700,
            },
            absorption_m2_per_kg = { gamma = 0.002960 },
        },
        -- Cotton / aramid fabric (cellulose/polyamide; ~6% H).
        cloth = {
            attenuation_m2_per_kg = {
                alpha = 110.0,
                beta = 8.2,
                gamma = 0.006750,
                neutron = 0.00700,
            },
            absorption_m2_per_kg = { gamma = 0.002960 },
        },
        -- Aluminium (Z = 13; 2700 kg/m3; IUPAC spelling).
        aluminium = {
            attenuation_m2_per_kg = {
                alpha = 90.0,
                beta = 8.2,
                gamma = 0.006146,
                neutron = 0.00292,
            },
            absorption_m2_per_kg = { gamma = 0.002694 },
        },
        -- Soda-lime / borosilicate glass (SiO2 base; 2500 kg/m3).
        glass = {
            attenuation_m2_per_kg = {
                alpha = 90.0,
                beta = 8.2,
                gamma = 0.006250,
                neutron = 0.00310,
            },
            absorption_m2_per_kg = { gamma = 0.002740 },
        },
        -- Silicate / basalt rock and dry concrete (~2700 kg/m3).
        rock = {
            attenuation_m2_per_kg = {
                alpha = 90.0,
                beta = 8.2,
                gamma = 0.006358,
                neutron = 0.00330,
            },
            absorption_m2_per_kg = { gamma = 0.002785 },
        },
        -- Titanium (Z = 22; 4506 kg/m3; NIST XCOM Ti at 1.0 MeV).
        titanium = {
            attenuation_m2_per_kg = {
                alpha = 75.0,
                beta = 8.2,
                gamma = 0.005892,
                neutron = 0.00232,
            },
            absorption_m2_per_kg = { gamma = 0.002568 },
        },
        -- Structural carbon steel (Fe; Z = 26; 7874 kg/m3; 1 MeV HVL 14.7 mm).
        steel = {
            attenuation_m2_per_kg = {
                alpha = 70.0,
                beta = 8.2,
                gamma = 0.005995,
                neutron = 0.00214,
            },
            absorption_m2_per_kg = { gamma = 0.002617 },
        },
        -- Fictional plasteel composite (modeled as 50/50 Fe-W; docs/RADIATION.md).
        plasteel = {
            attenuation_m2_per_kg = {
                alpha = 60.0,
                beta = 8.2,
                gamma = 0.006310,
                neutron = 0.00240,
            },
            absorption_m2_per_kg = { gamma = 0.003080 },
        },
        -- Shielding lead glass (~65% PbO / 35% SiO2; 5100 kg/m3; HVL 20.0 mm).
        lead_glass = {
            attenuation_m2_per_kg = {
                alpha = 60.0,
                beta = 8.2,
                gamma = 0.006800,
                neutron = 0.00170,
            },
            absorption_m2_per_kg = { gamma = 0.003420 },
        },
        -- Lead (Pb; Z = 82; 11340 kg/m3; 1 MeV gamma HVL 8.6 mm, neutron HVL 59 mm).
        lead = {
            attenuation_m2_per_kg = {
                alpha = 45.0,
                beta = 8.2,
                gamma = 0.007102,
                neutron = 0.00103,
            },
            absorption_m2_per_kg = { gamma = 0.003787 },
        },
        -- Uranium (U; Z = 92; 18950 kg/m3; 1 MeV gamma HVL 4.6 mm).
        uranium = {
            attenuation_m2_per_kg = {
                alpha = 45.0,
                beta = 8.2,
                gamma = 0.007899,
                neutron = 0.00091,
            },
            absorption_m2_per_kg = { gamma = 0.004469 },
        },
    },
    settings = {
        max_contributors = 8,
        min_distance_m = 0.5,
        -- 1e-9 Gy/s = 3.6 uGy/h: ~2500x below 1 g Ra-226 at 1 m (2.53e-6 Gy/s)
        -- and ~630x below 2 m (6.33e-7 Gy/s), while culling negligible distant
        -- rays so 500-source passes stay inside the 2 ms budget.
        cutoff_gy_per_s = 1e-9,
        absorbed_heat_threshold_j = 1e-3,
    },
}
