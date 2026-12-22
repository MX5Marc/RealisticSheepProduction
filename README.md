# Realistic Sheep Production 1.0.0.0

[Illustrated player guide](docs/Realistic-Sheep-Production-Player-Guide.pdf) · [Derwen Modding downloads](https://github.com/MX5Marc/Derwen-Modding-Downloads/releases)

**Mod for Farming Simulator** · FS25 · PC

Collect sheep milk alongside wool. On the northern calendar, production follows the seasons, with a spring rise, a peak in May and June, and a winter pause from November to January.

### Collect the milk

Leave room in the wool pallet area. The mod tops up an existing milk pallet before adding another. If the area is full, clear a space for the waiting milk. Pallets use the standard **MILK** fill type.

### Plan for the season

Standard sheep qualify at **eight months**. At full productivity and before optional adjustments, ten eligible sheep give **80 litres in May** and **24 litres in September**. The game spreads that total over the month. With three-day months, that works out to about 26.7 litres per day in May and 8 in September.

### Optional integrations

- **Realistic Livestock** can supply individual ewe data, including lactation, health and productivity.
- **Pasture Welfare** can adjust output to pasture conditions.
- **Seasonal Wool Production** keeps control of wool when active. Otherwise this mod also varies wool production by season.

### Install

**Use one package name per save.** For a new save use the file below. If a save already uses `FS25_RealisticSheepProduction.zip`, keep the old package with that save. Back it up before trying a switch. Saved milk pallets may still refer to the old name. Automatic migration has not been verified.

Download **`FS25_DM_RealisticSheepProduction.zip`** from **Assets**. Keep it zipped in `Documents/My Games/FarmingSimulator2025/mods`. Select **Realistic Sheep Production** when you load your save.

The illustrated **`Realistic-Sheep-Production-Player-Guide.pdf`** is a separate download. Only the mod ZIP goes in the mods folder.

### Use and sharing

You can play, make private edits and share gameplay videos. Multiplayer use is welcome where supported. Please share the official download link. Get written permission before redistributing files, publishing edits, bundling the mod with a map or reusing scripts or assets. Third-party rights remain in place.

Read the [Derwen Modding Licence v1.0](LICENSE.txt) or see the end of `modDesc.xml` in the ZIP.

## Packaging

From the repository root, run `git archive --format=zip -o ../FS25_DM_RealisticSheepProduction.zip HEAD`. The archive contains the game files with `modDesc.xml` at the root. Upload the PDF separately.

The 1.0.0.0 package passed all 15 GIANTS Test Runner 0.9.24 groups with zero package warnings. The checks included GIANTS Editor 10.0.14. Gameplay testing remains separate.
