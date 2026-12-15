# WUS_RxResourceNeeds
Modeling the resources (personnel, quals, and equipment) needed to restore low-intensity wildfire regimes in the western United States.

> **Status (2026-11-05):** the Burn Day Model, target area, and annual Rx target (AFN/BFN) are implemented and have been run for New Mexico, 1979–2025. The unit size/complexity, firing method, line production, resource mix, and state rollup stages are **wired-in stubs with placeholder parameters**: they run end to end but their numbers are not estimates. See the [status table](#status). [`spatialanalysis_pseudocode.md`](spatialanalysis_pseudocode.md) is the statement of project intent.

## To do

**Review modeling decisions**
- [x] Live fuel moisture for rate of spread set to **L2** (herbaceous two-thirds cured: 60% herbaceous, 90% woody; `fire_behavior.live_default`). Rationale and sensitivity: [Why L2 live fuel moisture](#why-l2-live-fuel-moisture). Optional refinement: a season-dependent choice (L1 Nov-Mar, L2 Apr-Jun and Oct, L4 Jul-Sep).
- [x] Replace EVT name patterns with reviewed BPS/EVT crosswalks (`config/treatable_bps.csv`, `config/treatable_evt_phys.csv`).
- [x] Spot-check the 13 treatable BPS classes and the excluded forest classes in `config/treatable_bps.csv` (e.g. aspen and mesic mixed conifer, whose FRG varies by map zone).
- [x] Use Swain ST1 Forest Plans thresholds for now (`thresholds.plan_set: forest`). Possible later refinements: sensitivity runs with `all`/`nonforest`, vegetation-dependent thresholds (forest bounds on tree pixels, non-forest on current shrub/grass), or NM-only medians from Swain's burn-plan repository.
- [x] Mid-flame wind follows Swain et al. 2023 exactly (daily-mean 10 m wind × 1.5 × 0.4; `wind.method: swain`). Andrews WAFs remain available as `wind.method: andrews`.
- [x] Unit burn day = at least half of the unit's treatable area in prescription (`rollup.burn_day_rule: share`, `burn_day_share: 0.5`). This replaced an earlier rule of at least 441 treatable acres in prescription (`burn_day_rule: acres`, still available), which let units with large treatable area burn on days when only a small share of them was in prescription and gave units with < 441 treatable acres no burn days at all.

**Add missing data layers**
- [x] Exclude designated wilderness from planned Rx (wilderness.net NWPS boundaries, Nov 2024; `target_area.wilderness`).
- [ ] Decide whether BLM Wilderness Study Areas should also be excluded (needs the BLM WSA layer).
- [x] WUI from Community Wildfire Risk Reduction Zones (Direct + Indirect Exposure + all Wildfire Transmission Zone classes); per-unit `wui_share` replaces the statewide placeholder.

**Calibrate downstream stages** (placeholders in `config/downstream_params.yml`)

Data and method decisions so far:
- Landowner: PAD-US 4.1 (USGS), chosen so the same layer scales to the western US, plus BIA tribal boundaries. PAD-US has no explicit private class, so private land is derived as the area not covered by PAD-US Fee (ownership) polygons or BIA tribal land, plus any Fee polygons with a private or nonprofit owner type. PAD-US Fee contains almost no tribal land, so tribal land comes from the BIA AIAN Land Area Representations. The BLM surface management agency layer for New Mexico is the fallback if the derived class proves unreliable.
- Roads: OpenStreetMap (not TIGER or Forest Service roads).
- Past burns: TWIGS Treatment Index (`https://gis.reshapewildfire.org/arcgis/rest/services/Hosted/Treatment_Index_View/FeatureServer/0`). It has polygons with acres, date, agency, activity and method, but no crew or resource fields, so it can inform unit sizes, timing, and annual accomplished acres, not the resource mix. Filter to broadcast burning (not pile burning or treatments burned in wildfire) and clean the date field, which has impossible values.
- Complexity class cutoffs: recommended and implemented (see [Unit complexity](#unit-complexity)). **Open decision:** with the default `max` rule 73% of treatable acres rate High (mid scenario), so the `two` rule (31% High, 68% Moderate) may be the more useful default.

To do:
- [x] Unit sizes by landowner (PAD-US 4.1 and BIA tribal boundaries) and WUI, compared with TWIGS. A unit size *distribution* replaces equal splitting: a lognormal fitted to cleaned TWIGS burns, applied to each subfireshed × owner × WUI pool and truncated at what the pool can hold (see [Unit size distribution](#unit-size-distribution)). It reproduces TWIGS unit counts by size, but puts 34% of acres in units > 2,000 ac against 60% in TWIGS. **Next:** let pools span neighbouring subfiresheds (real large units do), and keep looking for a physical explanation of the Gila's larger units (none found yet).
- [ ] Split patches by flame length class as well as landowner and WUI (patches now carry acres by flame length class, but are not yet split by it).
- [x] Fire behavior: rate of spread and flame length under cool, mid and hot prescription conditions, modelled aspatially (Rothermel) and joined to the fuel model map. **Next:** decide the live moisture scenario (above); optionally add a season-dependent version.
- [x] Unit complexity model: fuel homogeneity, slope variability, flame length, distance to OpenStreetMap roads, WUI and surrounding fuels, with recommended low/medium/high cutoffs. **Next:** choose the combination rule (`max` vs `two`), consider adding aspect, and calibrate against real burn plans.
- [ ] Line production (chains/hr): rate of spread by patch is now available (head fire, cool and hot); turn it into line production needed and use it in the resource mix (the stub value is computed but not yet used).
- [ ] Firing method rules for hand, drone, and heli ignition (currently a simple placeholder model; hand crews do up to about 200 ac/day).
- [ ] Explore firing production per firing crew member (and the right terminology for it) in more detail later; for now a simple placeholder firing production model is used.
- [ ] Resources per unit-day across firing, holding, and contingency (needs real burn plans or expert input).
- [ ] Replace the even-spread rollup with a simple scheduling model of when burns happen against burn windows.
- [ ] Validate downstream estimates (acres, unit sizes, firing method, crews used) against a few anecdotal burn plans or realized burns.

**Model improvements**
- [ ] Ignition component threshold (needs the full NFDRS spread component).
- [ ] Bias-correct gridMET against RAWS (Barros et al. 2021).
- [ ] Better NFDRS state-of-weather adjustment than the srad approximation.

**Open questions from the pseudocode**
- [x] **Monsoon burn days:** a green-up screen (Growing Season Index) now removes days when herbaceous fuels are green. Jul-Sep falls from 38% to 2% of modelled burn days (observed 9%). See [Green-up screen](#green-up-screen).
- [ ] **Timing mismatch, winter and spring (logged, unresolved).** With the green-up and ventilation screens, 55% of modelled burn days fall in Dec-Mar (observed 10%) and 21% in Apr-Jun (observed 54%). See [Known discrepancies](#known-discrepancies-between-modelled-and-observed-burning). Next steps:
  - Winter: the NM SMP ventilation screen is applied (see [Ventilation screen](#ventilation-screen)) but moved winter only from 59% to 55%; a snowpack screen and the Swain stagnation metric also barely changed it. The only tested lever with a large effect is the minimum temperature (Tmax ≥ 12.8 °C brings Dec-Mar to 31%); check winter temperature bounds against NM burn plans.
  - Spring: 1-hr < 4% and 10-hr < 6% fail on 70-94% of spring cell-days. Check whether afternoon-peak, clear-sky-adjusted moisture runs drier than what NM burn plans measure, against NM burn-plan bounds (Swain's repository). Relaxing to 3% / 4% gives the best seasonal match but more than doubles total burn days.
  - April: since Hermits Peak / Calf Canyon (2022), April's share of burned acres fell from 21-28% to 7% and fall rose to 45%. Treat as a management scenario, not weather.
- [ ] Live fuel moisture: decide whether to switch `fire_behavior.live_mode` to `seasonal`. On modelled burn days the green-up model gives herbaceous 34% and woody 63%, close to L1 (30 / 60), not the L2 default (60 / 90). See [Green-up screen](#green-up-screen).
- [ ] Validate predicted burn windows against other observed Rx burns (WildCAD, burn plans), beyond the TWIGS seasonality comparison.
- [ ] Investigate whether managed wildfire (wildfire managed for resource objectives, e.g. Gila and Aldo Leopold wilderness) competes with planned Rx for the same people and equipment. Questions: does managed-wildfire season overlap the burn windows predicted here; how many resources does it tie up; and how much of the dry-forest fire need (including the ~284k treatable ac in wilderness excluded from this planned-Rx estimate) does it meet?
- [ ] Extend from the NM pilot to the western US.

## Goal and pilot scope

For each Fireshed Registry unit, estimate how much prescribed (Rx) fire is needed, how many days per year are burnable, how large and complex the burn units are, how they would be ignited and held, and what people, quals, and equipment that requires. Unit needs roll up to the state by week and year, accounting for burn-window **synchrony** (whether places are burnable at the same time) and year-to-year variability.

**Pilot:** New Mexico. Analysis units are the 3,157 Fireshed Registry 4th-edition **subfiresheds** (~25k ac) that intersect NM, kept whole (3,014 NM, plus 143 in AZ/CO/TX/OK). The 4th edition replaced the earlier "project area" layer with subfiresheds; the code calls them `project_id`.

## Repository structure

```
WUS_RxResourceNeeds/
├── _targets.R            # targets pipeline (run with targets::tar_make())
├── R/                    # pipeline functions, one file per stage
├── config/               # all parameters (YAML/CSV), see below
├── tests/                # testthat unit tests; run_tests.R runner
├── tools/                # optional parallel prefetch scripts (LANDFIRE, gridMET)
├── data/raw/             # downloads (git-ignored)
├── data/processed/       # intermediate products (git-ignored)
├── results/figures/      # PNG figures
├── results/tables/       # CSV tables
├── docs/                 # report (report.Rmd -> report.md), run notes, references
├── renv.lock             # pinned package versions
└── scripts/              # LEGACY empty numbered scripts, superseded by R/ + _targets.R
```

## Setup and running

Requires R ≥ 4.3 (built with R 4.6.1 on Windows) and internet access for first-time downloads.

1. Restore packages: `renv::restore()`
2. LANDFIRE's LFPS v2 API requires an email. Add it to your user `.Renviron`: `LANDFIRE_EMAIL=you@example.org`
3. Build: `targets::tar_make()` (inspect with `targets::tar_visnetwork()`, read results with `targets::tar_read(rx_target)`)
4. Test: `Rscript tests/run_tests.R` (443 expectations)

All settings live in `config/pipeline.yml`. The config is split into per-section targets, so changing `years` doesn't redo the 30 m LANDFIRE processing. First-time downloads can be run in parallel with `Rscript tools/prefetch_landfire.R fuels 1 2` (and `fuels 2 2`, `evt`, `bps`) and `Rscript tools/prefetch_gridmet.R 1979 2025` after `bbox`/`lf_tiles` are built.

A full rebuild with downloads cached takes about 49 minutes (first-time downloads of the NARR ventilation inputs add about 2-4 hours, depending on the NOAA PSL server) and uses about 7 GB of disk. Details are in [`docs/run_notes.md`](docs/run_notes.md).

## Pipeline

```mermaid
graph TD
  A[Swain ST1 → config/burn_thresholds.yml] --> G
  B[gridMET daily] --> C[NFDRS FM1/FM10]
  B --> F[Mid-flame wind: Swain 1.5 × 0.4]
  D[LANDFIRE FBFM40/CC/CH/CBH] --> E[WAF per gridMET cell, optional andrews method]
  E --> F
  C --> G[Daily in-Rx classification per pixel]
  F --> G
  H[LANDFIRE EVT/BPS/slope + toggles] --> I[Treatable fraction per cell]
  J[Subfiresheds intersecting NM] --> K
  G --> K[Daily rx_share per unit]
  I --> K
  K --> L[Burn-day counts, weekly exceedance, synchrony]
  H --> M[AFN = Σ area / MFRI]
  L --> N[BFN = AFN / burn days]
  M --> N
  N --> O[STUBS: unit size/complexity → firing method → line production → resource mix]
  O --> P[STUB: state weekly/annual rollup]
```

## Methods as implemented

### Burn-day thresholds
From Swain et al. 2023, Supplementary Table ST1. `R/extract_swain_st1.R` extracts the table from `docs/References/43247_2023_993_MOESM1_ESM.docx` to `config/swain2023_ST1.csv`. The values are encoded in `config/burn_thresholds.yml`, and `tests/testthat/test-swain.R` checks every value against the extracted table. The default is the **Forest Plans** column (`thresholds.plan_set`). Bounds are inclusive. Following Swain's Methods, afternoon conditions are used.

| Variable | Forest plans | Pipeline layer |
|---|---|---|
| Air temperature (°C) | 7.2–28.9 | gridMET daily max `tmmx` |
| Relative humidity (%) | 15–60 | gridMET daily min `rmin` |
| Mid-flame wind (m/s) | 0–4.5 | gridMET `vs` × 1.5 (afternoon) × 0.4 (10 m → mid-flame), as in Swain |
| 1-hr FM (%) | 4–12 | NFDRS, computed |
| 10-hr FM (%) | 6–14 | NFDRS, computed |
| 100-hr FM (%) | 7.5–15 | gridMET `fm100` |
| 1000-hr FM (%) | 10–20 | gridMET `fm1000` |
| Ignition component | 20–75 | **not applied** (needs the full NFDRS spread component) |

### Weather and fuel moisture
- **gridMET:** daily data on the 1/24° grid, subset over THREDDS OPeNDAP with `ncdf4` (`R/gridmet.R`). Variables fetched: tmmx, rmin, vs, fm100, fm1000, srad.
- **1-hr and 10-hr fuel moisture** (`R/nfdrs.R`): Simard (1968) EMC regressions as used in NFDRS (Cohen & Deeming 1985). MC1 = 1.03·EMC and MC10 = 1.28·EMC, at Tmax/RHmin.
- **Fuel-level adjustment:** temperature and RH are adjusted for state of weather (+25/19/12/5 °F; RH ×0.75/0.83/0.92/1.0). Sky condition is estimated from gridMET srad ÷ FAO-56 clear-sky radiation (`nfdrs.cloud_adjust: srad`; set it to `none` to disable).

### Mid-flame wind
- **Default (`wind.method: swain`):** exactly Swain et al. 2023 Methods. gridMET's daily-mean 10 m wind is scaled by 1.5 for afternoon conditions and by 0.4 for surface friction to get mid-flame wind (`afternoon_factor`, `swain_midflame_factor`). It doesn't depend on fuels, so every pixel has a value.
- **Alternative (`wind.method: andrews`):** 10 m wind × 1.5 ÷ 1.15 (10 m → 20 ft) × a fuel-based WAF. The WAF grid below is still built and saved in both modes, and `lf_derived` depends only on the sheltered-WAF thresholds, so switching methods doesn't rerun the 30 m step.
- **WAF equations** (`R/waf.R`, Andrews 2012 as implemented in BehavePlus):
  - Unsheltered: 1.83 / ln((20 + 0.36δ)/(0.13δ)), where δ is the Scott & Burgan fuel bed depth (`config/waf_fbfm40.csv`).
  - Sheltered: 0.555 / (√(fH)·ln((20 + 0.36H)/(0.13H))), where f = crown ratio × canopy cover / 3.
  - Sheltered applies when f ≥ 0.05 and canopy height H ≥ 6 ft.
- **Per-cell fuel inputs:** each gridMET cell uses its modal burnable LANDFIRE 2022 FBFM40, taken over treatable 30 m pixels, falling back to all burnable pixels. Canopy cover, height and base height are averaged over the same pixels. Non-burnable cells (NB91–99 only) are NA.
- **Result:** WAF ranges 0.10–0.55 (median 0.35). 19% of cells are sheltered.

### Target (treatable) area
A 30 m pixel is treatable when it is **historical dry forest** (BPS) **and currently burnable** (EVT). Both come from reviewed, code-level crosswalks, not name matching (`R/target_area.R`):
- **`config/treatable_bps.csv`:** one row per LANDFIRE BPS_CODE, with a `treatable` TRUE/FALSE flag, a reason and the source fields (GROUPVEG, FRG_NEW, FRI_ALLFIR). The default rule is forest/woodland BPS in Fire Regime Group I (≤ 35-yr return), excluding pinyon-juniper, juniper and shrubland BPS. That gives 13 classes in NM:
  - ponderosa pine woodland and savanna (including the "-South" variants)
  - dry-mesic and mesic montane mixed conifer
  - Madrean lower montane pine-oak, upper montane conifer-oak and Encinal
  - Rocky Mountain aspen and aspen-mixed conifer
- **`config/treatable_evt_phys.csv`:** one row per EVT_PHYS. Current conifer, hardwood, shrub, grass and exotic vegetation are treatable, so fire-excluded and post-fire conversions within dry-forest BPS count. Developed, agriculture, water, snow/ice, quarries, sparse and riparian are excluded.
- **No silent drops:** the pipeline stops if the data contain a BPS_CODE or EVT_PHYS with no row. `Rscript tools/build_treatable_crosswalk.R` appends new codes with the default rule and `review = "new"`, and leaves existing (reviewed) rows unchanged.
- **Outputs:** the raster values actually used are written to `data/processed/landfire/treatable_bps_codes.csv` and `treatable_evt_codes.csv`.
- **Toggles:**

| Toggle | Default |
|---|---|
| slope ≤ 25% (LF SlpD) | on |
| minimum patch 20 ac (8-connected) | on |
| designated wilderness exclusion (wilderness.net NWPS 2024; geometries repaired) | on |

All of this runs at 30 m on a mosaic of 55 LFPS tiles (~673M cells), then aggregates to a treatable fraction per gridMET cell.

### WUI
- **Source:** Community Wildfire Risk Reduction Zones (CWiRRZ; Dillon et al. 2024, RDS-2024-0030), a 30 m CONUS raster already on the LANDFIRE grid (EPSG:5070). It's downloaded automatically (`target_area.wui`).
- **Definition:** WUI = Direct Exposure + Indirect Exposure + all five Wildfire Transmission Zone classes (Tree, Shrub, Grass, Agriculture, Non-Vegetated), i.e. raster codes 1–7. Minimal Exposure (0), Outlying Wildlands (8, > 2,400 m from buildings) and Water (9) are not WUI.
- **Per-unit outputs** (`project_landfire_stats.csv`): `wui_area_share`, the share of treatable acres in WUI, and `wui_share`, the share of annual acres of *need* (AFN, i.e. pixels weighted by 1/MFRI) in WUI. The unit-size stub uses `wui_share`.
- **Scope:** WUI doesn't change the target area, burn days or AFN. It only affects the downstream stubs (unit sizes, firing method, resources). It is also a complexity element (see [Unit complexity](#unit-complexity)).

### Landowner
- **Source:** PAD-US 4.1 Fee (ownership) polygons from the USGS map service (`R/landowner.R`), queried by bounding box so the same code works for any state or the whole West. Chosen for the planned west-wide scale-up.
- **Classes:** Own_Name is mapped to USFS, BLM, NPS, FWS, DOD, OtherFed, Tribal, State, Local, NGO, Private, Unknown, falling back to Manager then Owner Type. Grouped coarsely into Federal, State/Local, Tribal and Private/Other.
- **Tribal:** PAD-US Fee has almost no tribal land (1 of ~12,000 NM polygons), so tribal land comes from the Bureau of Indian Affairs AIAN Land Area Representations (AIAN-LAR, the BIA's official boundaries of reservations and trust or restricted-fee land; `landowner.bia` in the config, fetched in `R/landowner.R`). Before this was added, tribal land was counted as Private. The LAR is an external boundary, so inside checkerboard areas (e.g. the eastern Navajo Nation) it can include non-trust parcels. Fee polygons are painted over it, so mapped federal and state parcels keep their owner, but private inholdings that PAD-US does not map are counted as Tribal.
- **Private:** PAD-US has no complete private class, so any 30 m cell not covered by a Fee or tribal polygon is Private. Tribal land is painted first, then Fee parcels, larger first so small inholdings win overlaps.

### Daily classification and rollup
- **Daily classification:** every pixel, every day: 1 if all enabled thresholds are met, 0 if not, NA if any input is missing (`R/classify.R`).
- **`rx_share`:** each unit's daily `rx_share` is the share of its treatable area that is in prescription. Cells are weighted by polygon coverage × treatable fraction × cell area (`R/rollup.R`).
- **`rx_acres`:** the same weighted sum expressed as treatable acres in prescription that day.
- **Burn day:** a unit burn day is `rx_share ≥ 0.5`: at least half of the unit's treatable area is in prescription (`rollup.burn_day_rule: share`, `burn_day_share`). The alternative `burn_day_rule: acres` uses `rx_acres ≥ burn_day_acres` (441), enough area to burn one minimum-size unit; under it a unit with less than 441 treatable acres never has a burn day, and a unit with a large treatable area can have a burn day when only a small share of it is in prescription. Switching from acres to share left the mean burn days per unit unchanged (25.0 vs 25.1) but narrowed the spread between units (coefficient of variation 0.88 to 0.37), because the acreage rule favored large units and excluded small ones.
- **Derived counts:** weeks are fixed 7-day day-of-year bins, with days 365/366 folded into week 52. `pixel_mean_days` is the treatable-area-weighted mean count of in-Rx days across pixels.

### Green-up screen
The Swain thresholds are all weather and dead fuel moisture. During the monsoon they pass on most days (afternoon RH 24-30%, light wind, moderate dead fuel moisture), although fine fuels are green and real burning is rare. The green-up screen removes those days (`R/green_up.R`, `green_up` in `config/pipeline.yml`).
- **Growing Season Index** (GSI; Jolly et al. 2005), per gridMET cell and day: the product of three 0-1 ramps, each linear between two bounds:
  - minimum temperature: 0 at -2 °C, 1 at 5 °C;
  - vapour pressure deficit: 1 at 0.9 kPa, 0 at 4.1 kPa;
  - day length: 0 at 10 h, 1 at 11 h.

  The index is averaged over a trailing 21 days, continuing across years. It needs gridMET `tmmn` and `vpd`, which are downloaded as separate targets (`gu_files`) and written to `data/processed/green_up/gsi_{year}.tif`.
- **Live fuel moisture** from GSI as in NFDRS 2016: herbaceous moisture is 30% below green-up (GSI 0.5), rising linearly to 250% at GSI 1; woody is 60-200%.
- **Screen:** a cell-day is out of prescription when herbaceous moisture is ≥ 120% (Scott & Burgan L4, uncured). That is GSI ≥ 0.70, which covers 68-94% of treatable cell-days in Jul-Sep and ~0% Nov-Apr. Set `green_up.enabled: false` to turn it off.
- **Why GSI:** it is physically based, it is the NFDRS 2016 live-fuel model, and it needs only gridMET, so it applies anywhere in the West. In NM it is low in May-June (high VPD, cured fuels) and high in the monsoon (warm nights, low VPD), which matches when fuels are green.

Effect on modelled burn days (share of burn days, need-weighted; observed = TWIGS burned acres 1990-2026):

| | Dec-Mar | Apr-Jun | Jul-Sep | Oct-Nov | Burn days / unit / yr | Trend |
|---|---|---|---|---|---|---|
| Without screen | 33% | 12% | 38% | 17% | 25 | +2.1 days/decade (p = 0.01) |
| With green-up screen | 59% | 18% | 2% | 21% | 15 | -0.2 days/decade (p = 0.65) |
| Observed | 10% | 54% | 9% | 27% | | |

The earlier upward trend in burn days came from more in-prescription monsoon days as summers warmed (Jul-Sep max temperature +0.27 °C/decade, 100-hr fuel moisture -0.44 points/decade). With green fuels screened out, the trend is flat.

Alternatives tested and not adopted (re-runs of the 1979-2025 classification):
- *Tighter hot-end bounds* (mid-flame wind ≤ 2.7 or 2.2 m/s; higher dead fuel moisture minimums; RH ≥ 20-25%; Tmax ≤ 26.7 °C): monsoon days are not limited by the hot end, so these remove spring days the model already lacks. Wind ≤ 2.7 m/s raised Jul-Sep to 46% and cut spring to 10%. Tighter dead fuel minimums cut total burn days from 25 to 2-9 per year.
- *Wetting-rain screen* (≥ 6.35 mm in 3 days): small effect, and slightly worse after the green-up screen.
- *Snowpack screen* (temperature-index snowpack from gridMET precipitation and temperature, SWE > 10 mm): it covers 40% of treatable cell-days in January but removed only ~2 points of winter burn days, because the days that pass the thresholds are mostly warm and snow-free.

**Seasonal live fuel moisture (option).** `fire_behavior.live_mode: seasonal` replaces the fixed L2 scenario with herbaceous and woody moisture on the modelled burn days, from the same GSI model and weighted by annual need (`results/tables/burn_day_live_fuel_moisture.csv`). With the screen on, that is herbaceous 34% and woody 63% overall, close to L1 (30% / 60%); Dec-Apr burn days are fully cured (30%) and October ~50%. The default stays `fixed` (L2) until this is reviewed. Switching reruns the fire behavior, patches and complexity (about 25 minutes) and raises hot-end rates of spread (L1 79 vs L2 54 chains/hr; see [Why L2](#why-l2-live-fuel-moisture)).

### Ventilation screen
New Mexico regulates prescribed fire smoke through the Smoke Management Program (SMP). Under SMP II, which covers large agency burns, Appendix E allows burning only when the ventilation index is "Good" or better. The screen applies that rule (`R/ventilation.R`, `ventilation` in `config/pipeline.yml`); set `ventilation.enabled: false` to turn it off.
- **Rule** ([NM SMP Appendix E](https://www.env.nm.gov/air-quality/wp-content/uploads/sites/2/2023/03/SMPAppxE_Evaluation-of-Smoke-Dispersion_052505.pdf)):
  - Ventilation index = mixing height (ft) × transport wind (kt). Transport wind is the average of the surface and ridgetop (~10,000 ft MSL) wind speeds.
  - Categories, in knot-feet: Poor < 40,000; Fair 40,000–59,999; Good 60,000–99,999; Very Good 100,000–149,999; Excellent ≥ 150,000.
  - Burning under Fair or Poor needs a waiver from the Air Quality Bureau. The model does not assume waivers.
- **Data:** the rule uses NWS fire-weather forecasts, which are not archived on a grid, so the screen uses the North American Regional Reanalysis (NARR, 32 km, NOAA PSL) at 21 UTC (14:00 MST).
  - Mixing height is the NARR planetary boundary layer height, above model terrain.
  - Transport wind is the mean of the 10 m and 700 hPa wind speeds.
  - Each gridMET cell takes its nearest NARR cell.
  - NARR is downloaded per year (`narr_files`, about 3–5 min a year, cached in `data/raw/narr/`) and written to `data/processed/ventilation/vent_{year}.tif`.
- **Screen:** a cell-day is out of prescription when its index is below 60,000 knot-feet. The screen is applied after the weather thresholds and the green-up screen. Days with no NARR value are left unchanged.

Ventilation by month (share of treatable cell-days, 1979-2025, `results/tables/ventilation_category_by_month.csv`):

| | Jan | Feb | Mar | Apr | May | Jun | Jul | Aug | Sep | Oct | Nov | Dec |
|---|---|---|---|---|---|---|---|---|---|---|---|---|
| Good or better | 45% | 58% | 71% | 84% | 88% | 83% | 58% | 53% | 65% | 65% | 56% | 48% |

Effect on modelled burn days (green-up screen on in both rows):

| | Dec-Mar | Apr-Jun | Jul-Sep | Oct-Nov | Burn days / unit / yr (median) | Median BFN |
|---|---|---|---|---|---|---|
| Without ventilation screen | 59% | 18% | 2% | 21% | 14 | 8.4 ac/burn day |
| With ventilation screen | 55% | 21% | 2% | 22% | 9 | 19.3 ac/burn day |

The screen is a real permitting constraint, so it belongs in the count of burnable days whatever its effect on the seasonal match.
- It removes about a third of burn days.
- It more than doubles the acres that must be burned on each remaining day.
- Winter loses the most days, but the seasonal split moves only a few points, because spring also loses burn days (mostly calm days after storms).

Limits:
- The 32 km reanalysis does not see valley inversions or cold-air drainage at burn sites, which are the main reason winter ventilation is poor locally.
- Reanalysis PBL height is not the forecast mixing height.
- Both of the above probably make the screen too permissive in winter.
- The NM rule adjusts mixing height to the burn elevation using a forecast-zone reference elevation. NARR PBL height is already above the local model terrain, so no adjustment is applied.
- A sensitivity run with the stagnation metric from Swain et al. 2023 gave a similar result: winter 59% → 56%, burn days -28%. That metric is daily-mean 10 m wind < 3.2 m/s and precipitation < 1 mm; Swain et al. use it only as a trend indicator, not to screen burn days.

### Predictability and synchrony
In `R/summaries.R`:
- **Weekly exceedance:** P(≥ k burn days in week w) for k = 1–6, across years.
- **Interannual variability:** mean, SD, CV and 25th/75th percentiles of annual burn days.
- **Pairwise synchrony:** between units, as Jaccard overlap of daily burn-day series and correlation of weekly counts.

### Annual Rx target
In `R/rx_target.R`:
- **AFN** = Σ over treatable 30 m pixels of pixel area / BPS `FRI_ALLFIR`. This is TA / MFRI_eff, where MFRI_eff is the area-weighted harmonic mean.
- **BFN** = AFN / burn days, for typical (mean), poor (25th percentile) and good (75th percentile) burn-day years.

### Rate of spread and flame length
- **Aspatial first:** Rothermel (1972) surface head fire spread is calculated once per fuel model, scenario, live-moisture scenario and slope (`R/rothermel.R`), giving a small lookup table (40 burnable Scott & Burgan models × 3 scenarios × 4 live scenarios × 6 slopes = 2,880 rows, `results/tables/rate_of_spread_lookup.csv`). It then joins to the 30 m fuel model (FBFM40) and slope maps (`R/fire_behavior.R`).
- **Engine:** the `Rothermel` R package (Rothermel 1972 with Albini 1976 and Andrews et al. 2013 corrections, Scott & Burgan 2005 fuel models). Flame length comes from Byram (1959) using the package's reaction intensity.
- **Scenarios** come straight from the burn-day thresholds (Forest Plans): *cool* = wettest dead fuels (1-hr 12%, 10-hr 14%, 100-hr 15%) and no wind; *hot* = driest fuels (4%, 6%, 7.5%) and the wind cap (4.5 m/s mid-flame, 16.2 km/h); *mid* = midpoints.
- **Live moisture** is a separate choice (`fire_behavior.live_scenarios`, Scott & Burgan L1 fully cured to L4 uncured) and is the dominant uncertainty. The default is **L2**; the reasoning and sensitivity are in [Why L2 live fuel moisture](#why-l2-live-fuel-moisture).
- **Slope:** slope and wind interact in Rothermel (slope adds to the wind term), so slope is not a separable multiplier. The lookup is therefore built at slope bins of 0–25% (the treatable area is limited to ≤ 25%) and interpolated linearly per pixel.
- **Validation:** against the SW Coordination Center reference tables for Anderson fuel model 1, rate of spread agrees within about 4–5% (flat and 30% slope) wherever the traditional wind limit does not bind, and flame length within about 3% (tests in `tests/testthat/test-rothermel.R`). Where that older limit binds, the package gives higher rates because it applies the Andrews et al. (2013) wind limit.
- **Outputs:** `data/processed/fire_behavior/rx_fire_behavior_30m.tif` (layers `ros_cool`, `ros_hot` in chains/hr and `fl_cool`, `fl_hot` in feet, treatable cells only) and, per treatable patch, the area-weighted means, modal fuel model, and acres by flame length class (0–4, 4–8, > 8 ft).
### Why L2 live fuel moisture
The Rothermel rate of spread for grass, grass-shrub and shrub fuel models depends strongly on how much of the herbaceous fuel is cured, which Scott & Burgan (2005) express as four live moisture scenarios. This matters here because grass or grass-shrub models are the dominant fuel model for about 55% of treatable area (by patch: GR2 28%, GS2 20%, GR1 5%, GS1 2%). The default is L2. The evidence behind that choice, and its limits:

| Scenario | Herbaceous moisture | Woody moisture | Meaning |
|---|---|---|---|
| L1 | 30% | 60% | herbaceous fully cured (dead) |
| **L2** | **60%** | **90%** | **two-thirds cured** |
| L3 | 90% | 120% | one-third cured |
| L4 | 120% | 150% | uncured, green |

(Values from Scott & Burgan 2005, as reproduced in the [IFTDSS fuel moisture tables](https://iftdss.firenet.gov/firenetHelp/help/pageHelp/content/00-concepts/fuelmoisturetables.htm).)

1. **No published convention.** A search of NWCG guidance (PMS 437), the IFTDSS tables and the Scott & Burgan report found no rule naming L1 or L2 as the standard for prescribed fire modeling. The NWCG guide notes only that herbaceous moisture below 120% signals load transfer from live to dead fuel. The closest published analogue found (a 2019 Fire Ecology study of prescribed fire weather windows in the northern Great Plains, which paired prescription windows with the Rothermel model) varied live herbaceous to dead fine fuel ratios by season rather than fixing one scenario. Its full text could not be accessed, so the specific values it used are not known.
2. **Observed timing of New Mexico burning.** Completed Forest Service broadcast burns in NM from the TWIGS Treatment Index (905 burns, 508,000 acres, 1990-2026, after the cleaning described under [Known discrepancies](#known-discrepancies-between-modelled-and-observed-burning)) are concentrated in two seasons: April-June holds 54% of burned acres and October-November 27%; December-March holds 10% and July-September (monsoon) only 9%. Burning therefore happens mostly when herbaceous fuels are partly to mostly cured, not green.
3. **Season-to-scenario reasoning (an assumption, not a cited NM source).** Spring burn windows come with last year's dormant growth plus some green-up, which fits partial curing (L2). Fall windows come after the growing season, which fits mostly cured fuels (L1 to L2). Winter windows fit fully cured fuels (L1). Only the monsoon, with 9% of burned acres, fits green fuels (L4). Weighting these by observed burned acres makes L2 the single scenario closest to the typical condition.
4. **Sensitivity.** The scenario changes results a lot, so the choice is not neutral. Acre-weighted by each patch's dominant fuel model on flat ground:

| Live scenario | Hot-end rate of spread (chains/hr) | Hot-end flame length (ft) | Mid-point rate of spread (chains/hr) | Mid-point flame length (ft) |
|---|---|---|---|---|
| L1 (cured) | 79 | 9.0 | 24 | 5.1 |
| **L2 (default)** | **54** | **7.8** | **17** | **4.4** |
| L3 | 30 | 6.0 | 6 | 2.7 |
| L4 (green) | 10 | 3.7 | 3 | 2.1 |

Timber litter and slash fuel models have no live fuel and do not change with the scenario. See `results/figures/rate_of_spread_live_moisture_sensitivity.png`.

**Limits of this choice.** L2 is an assumption informed by observed timing and general phenology, not a measured live moisture for New Mexico; it should be checked against local knowledge or field curing observations. TWIGS covers Forest Service broadcast burns only. A single scenario cannot represent the full year, so a season-dependent version (L1 Nov-Mar, L2 Apr-Jun and Oct, L4 Jul-Sep) is listed as a refinement. To change the default, set `fire_behavior.live_default` in `config/pipeline.yml` (about 20 minutes to rerun).
### Unit complexity
Follows the structure of the NWCG Prescribed Fire Complexity Rating System (PMS 424): each element is rated Low, Moderate or High, and the overall rating is set by the highest element (`complexity.rule: max`). Metrics are computed on blocks of 68 × 68 cells (2,040 m, ~1,000 ac, about burn unit size) in `R/complexity.R`; ratings are a separate target, so cutoffs can change without recomputing metrics. Each patch's treatable cells inherit their block's rating, and the burn-unit table gets the resulting low/medium/high share for its WUI and non-WUI pools.

| Element | Metric (per block) | Low | Moderate | High |
|---|---|---|---|---|
| Fuel | share of the most common fuel model | ≥ 0.75 | 0.5–0.75 | < 0.5 |
| Terrain | SD of slope (%) | ≤ 8 | 8–12 | > 12 (about NM tertiles) |
| Flame length | mean flame length, ft (mid; hot as sensitivity) | ≤ 4 | 4–8 | > 8 |
| Access | mean distance to nearest OSM road, m | ≤ 400 | 400–1,000 | > 1,000 |
| WUI | direct/indirect exposure share ≥ 0.05 → High; transmission zone share ≥ 0.25 → Moderate | | | |
| Escape / surrounding fuels | share of burnable area in the surrounding 3 × 3 blocks with flames > 8 ft | ≤ 0.10 | 0.10–0.30 | > 0.30 |

- **Roads:** OpenStreetMap vehicle roads and tracks from Geofabrik state extracts (NM, AZ, CO, TX, OK; `R/osm.R`). Tracks are counted as roads: excluding them would raise the median distance from 367 m to 844 m, and many Rx control lines use them. Distance is computed at 120 m.
- **Scenarios and rules:** `complexity.scenario` (mid or hot flame length) and `complexity.rule` (`max`, or `two`, where High needs at least two High elements) pick the class used downstream. All four combinations are kept in the patch table and reported.
- **Not used:** a weighted numeric score (the NWCG guide avoids it) and aspect (needs another LANDFIRE download).
- **Outputs:** `data/processed/complexity/`, `results/tables/complexity_*.csv`, `results/figures/complexity_map.png`, `complexity_shares.png`.

**NM results (share of treatable acres)**

| Element | Low | Moderate | High |
|---|---|---|---|
| Fuel | 12% | 40% | 48% |
| Terrain | 35% | 33% | 32% |
| Flame length, mid | 48% | 52% | 0.2% |
| Flame length, hot | 4% | 63% | 33% |
| Access | 54% | 34% | 12% |
| WUI | 51% | 32% | 17% |
| Escape, mid | 91% | 9% | 0.3% |
| Escape, hot | 15% | 30% | 55% |

| Overall | Low | Moderate | High |
|---|---|---|---|
| mid, `max` (default) | 1% | 26% | 73% |
| mid, `two` | 1% | 68% | 31% |
| hot, `max` | 0.1% | 16% | 84% |
| hot, `two` | 0.1% | 37% | 63% |

The `max` rule is dominated by fuel heterogeneity and slope variability at the 2 km scale, so almost everything rates High and the classes discriminate little. WUI units are more often High than non-WUI (mid, `max`: 74–86% vs 61–69% by owner group). Choosing between `max` and `two` is an open decision.

### Unit size distribution
Burn units are not mapped. The model predicts how a subfireshed's treatable acres divide among units of different sizes (`R/units.R`, `unit_size` in `config/downstream_params.yml`).
- **Distribution:** unit sizes are lognormal, fitted to the 905 cleaned TWIGS burns: median 124 ac, log10 SD 0.72, all NM forests pooled. There are no forest-level terms.
- **Pools:** treatable acres are pooled by subfireshed × owner × WUI. Each pool's distribution is truncated above at the largest unit it can hold: pool treatable acres ÷ `treat_frac`, at most 10,000 ac (`max_unit_ac`), and at most 441 ac in WUI (`wui_max`). Non-WUI units have no 2,000 ac cap, because 60% of TWIGS acres are in units larger than that.
- **Gross vs treatable acres:** TWIGS acres are gross unit area. Only 55% of it is treatable land (acre-weighted overlay of 893 TWIGS units on the 30 m treatable map), so a unit of x gross acres treats 0.55x acres (`treat_frac`). Unit sizes, firing days and firing method use gross acres. Treating the 420,000 ac/yr of need therefore means firing about 764,000 gross acres.
- **Output:** one row per pool × size bin (bins now run to 8,000 ac plus > 8,000), with treatable acres, annual need, mean gross unit size and number of units.

Fit to TWIGS (Forest Service non-WUI units in the model):

| Unit size | Model, share of units | TWIGS, share of units | Model, share of acres | TWIGS, share of acres |
|---|---|---|---|---|
| < 50 ac | 31% | 34% | 2% | 2% |
| 50–200 ac | 33% | 34% | 10% | 6% |
| 201–800 ac | 25% | 16% | 28% | 11% |
| 801–2,000 ac | 8% | 9% | 26% | 21% |
| > 2,000 ac | 3.5% | 8% | 34% | 60% |

Unit counts match well. Large units are under-predicted, because pools stop at subfireshed boundaries (~25,000 ac). Many Forest Service pools hold too little treatable land for a 4,000–8,000 ac unit, while real large units such as Indian Peaks span several subfiresheds.

**Gila National Forest.** Gila burns are larger (median 380 ac against 78 ac elsewhere; 84% of Gila acres are in units > 2,000 ac). Checks so far:
- *Real, not a recording artifact:* half of the TWIGS units ≥ 1,000 ac have an MTBS burn-severity perimeter, and MTBS acres match TWIGS acres (median ratio 1.01 for the Gila, 0.99 elsewhere). Exceptions are Eckleberger (TWIGS 17,128 ac, MTBS 3,430 ac) and L-T West.
- *Not misclassified wildfire:* see [TWIGS cleaning](#known-discrepancies-between-modelled-and-observed-burning).
- *Not explained by measured physical conditions:* regressing log unit size on subfireshed fuel type, slope variability, WUI share, road distance, flame length, treatable patch size, recent wildfire extent and Potential Control Location (PCL) suitability leaves Gila units 3–5 times larger than expected (R² ≤ 0.2). Most variation in unit size is within subfiresheds.
- *PCL does mark real unit edges:* median PCL is 23 on TWIGS edges against 17 inside and outside, and there is no difference for the same polygons shifted 2 km. But the signal is mostly roads, and it is much stronger for units burned since 2016, consistent with recent Rx burns appearing in PCL as control lines. PCL is therefore not used in the model.

The model applies one statewide distribution, so it under-predicts the Gila's large units and spreads part of that tail over other forests.

### Downstream stubs
In `R/downstream_stubs.R` and `R/state_rollup.R`, with **placeholder** parameters in `config/downstream_params.yml`:
- **Unit size:** a size distribution fitted to TWIGS, not mapped units (see [Unit size distribution](#unit-size-distribution)). Patch totals are checked against the LANDFIRE per-subfireshed totals. The earlier equal-split rule remains as `unit_size.method: equal`. The complexity split now comes from the [complexity model](#unit-complexity): each patch's WUI and non-WUI acres carry their own low/medium/high shares (the placeholder `complexity_share` remains only as a fallback).
- **Firing method:**
  - Units > 1,000 ac use helicopter ignition, which halves hand-firing time.
  - Drones are used for ≥ 200 ac units of low/medium complexity, but not where heavy fuels make up ≥ 50% of the unit.
  - Otherwise, hand ignition.
- **Line production:** chains/hr by complexity.
- **Resource mix:** resources per unit-day by complexity, plus aerial ignition resources.
- **State rollup:** each unit needs resource-days ÷ mean burn days on each of its burn days. Summing that across units by day avoids double counting when burn windows don't overlap. Results are summarized by week and by good/typical/poor years (terciles of statewide burn days).

## Current results (NM, 1979–2025)

The full report is in [`docs/report.md`](docs/report.md).

| Quantity | Value |
|---|---|
| Subfiresheds analysed | 3,157 |
| Units with daily rx_share (overlap treatable gridMET cells) | 1,306 |
| Units with treatable area inside their boundary | 1,140 |
| Treatable (target) area, designated wilderness excluded | 5.42 M ac (~284k ac of dry forest in wilderness removed) |
| Annual planned-Rx need (AFN) | ~420,000 ac/yr; median MFRI_eff 13 yr; median BFN 19.3 ac/burn day |
| Share of need in WUI | 42% statewide (41% of treatable area); per unit median 34%, IQR 4–72%, ranging 0–100% |
| Annual need by landowner (PAD-US 4.1 + BIA tribal) | Federal 51% (USFS 176k, BLM 32k ac/yr), Tribal 22% (~92k ac/yr; 0.95M treatable ac), Private 23% (~97k ac/yr), State/Local 4% |
| Burn units / yr | ~4,300 unit-burns/yr, firing ~764,000 gross acres to treat 420,000 treatable acres; median unit 286 gross ac (weighted by acres of need); 38% of unit-burns < 50 ac, 1% > 2,000 ac |
| Treatable fuels | Grass or grass-shrub models are the dominant fuel model for ~55% of treatable area, by patch (GR2 28%, GS2 20%, GR1 5%, GS1 2%); timber-understory TU5 21%, timber litter TL8 14% |
| Rate of spread, live scenario L2 (area-weighted) | cool 0.8 chains/hr (flames 1.0 ft); hot 53.6 chains/hr (flames 7.5 ft); mid-point about 17 chains/hr (flames about 4.4 ft, by patch modal fuel on flat ground) |
| Flame length under hot conditions (L2) | 16% of treatable area 0-4 ft, 46% 4-8 ft, 38% > 8 ft; under cool conditions all < 4 ft |
| Sensitivity of hot-end rate of spread to live moisture | L1 cured 79, L2 54, L3 30, L4 green 10 chains/hr (flames 9, 7.8, 6.0, 3.7 ft); see [Why L2](#why-l2-live-fuel-moisture) |
| Timing of burn days vs observed burns | with the green-up and ventilation screens, 2% of modelled burn days in Jul-Sep (observed 9% of burned acres); mismatch remains in winter (55% vs 10%) and spring (21% vs 54%); see [Known discrepancies](#known-discrepancies-between-modelled-and-observed-burning) |
| Units that can host a 441 ac burn unit | 881 (they carry 99.5% of AFN); under the share burn-day rule every unit with treatable area has burn days |
| Mean annual burn days per unit | median 9 (IQR 7–12), interannual CV median 0.51 (green-up and ventilation screens on; 14 without ventilation, 24 without either) |
| Trend in mean annual burn days | +0.45 days/decade (p = 0.14); +2.1 (p = 0.01) without the green-up screen, from added monsoon days |
| Median pairwise burn-day Jaccard | 0.09; south and north NM are largely out of sync |

Share of treatable-cell days within each threshold (5 sample years, before the green-up screen): 10-hr FM 37%, 1-hr FM 54%, 100-hr FM 57%, temperature 76%, 1000-hr FM 77%, RH 79%, mid-flame wind 95%. All thresholds together pass on about 10% of days, so fuel moisture limits burning the most.

## Outputs

| Output | Path | Schema / content |
|---|---|---|
| Units | `data/processed/firesheds.gpkg\|layername=projectAreas` | project_id, Fireshed_ID, Fireshed_Name, Fireshed_State, area_ac (EPSG:5070) |
| gridMET cache | `data/raw/gridmet/{var}_{year}.tif` | daily layers, EPSG:4326 |
| NFDRS FM | `data/processed/nfdrs/fm1_{year}.tif`, `fm10_{year}.tif` | daily % |
| Daily in-Rx | `data/processed/burn_days/inrx_{year}.tif` | INT1U: 1 in Rx, 0 out, 255 = NA |
| Fuels / WAF | `data/processed/landfire/waf_gridmet.tif`, `fuel_by_gridmet_cell.csv` | waf, modal fbfm40, canopy means, sheltered |
| Target area | `data/processed/landfire/treatable_30m.tif`, `treatable_frac_gridmet.tif`, `project_landfire_stats.csv`, `treatable_bps_codes.csv`, `treatable_evt_codes.csv` | 30 m mask; fraction per cell; per-unit treatable_ac, afn_ac, heavy_fuel_share, mean_slope_deg, wui_area_share, wui_share |
| Fire behavior | `data/processed/fire_behavior/rx_fire_behavior_30m.tif`; tables `rate_of_spread_lookup.csv`, `flame_length_class_acres.csv`, `burn_season_modeled_vs_observed_by_month.csv`, `burn_season_modeled_vs_observed_by_season.csv`; figure `burn_season_modeled_vs_observed.png` | 30 m ros_cool, ros_hot (chains/hr), fl_cool, fl_hot (ft); lookup by fuel model, scenario, live scenario, slope |
| Daily rollup | `data/processed/rx_share_daily.parquet` | project_id, date, rx_share, rx_acres |
| Synchrony | `data/processed/synchrony_pairs.parquet` | project_a, project_b, jaccard, weekly_cor |
| Tables | `results/tables/` | annual_burn_days, burn_day_variability, weekly_exceedance, rx_target_afn_bfn, thresholds_applied, and `*_STUB.csv` downstream tables |
| Figures | `results/figures/` | maps of inputs, burn-day climatology/CV/trend, exceedance, synchrony, AFN/BFN, state weekly need (stub) |
| Report | `docs/report.md` | knitr-rendered summary of the above |

## Status

| Stage | Status | Notes |
|---|---|---|
| Scaffolding (renv, targets, testthat) | Implemented | 443 test expectations |
| Swain ST1 thresholds → config | Implemented | verified against extracted ST1 |
| Study area + subfiresheds | Implemented | |
| gridMET sourcing | Implemented | OPeNDAP via ncdf4 (climateR not needed) |
| NFDRS 1-hr / 10-hr FM | Implemented | srad-based state-of-weather approximation |
| LANDFIRE sourcing + WAF grid | Implemented | LF2022 fuels/EVT, LF2020 BPS/SlpD |
| Daily in-Rx classification | Implemented | |
| Target-area mask | Implemented | BPS × EVT crosswalks; slope, minimum patch, designated wilderness excluded |
| Unit daily rollup | Implemented | |
| Predictability and synchrony | Implemented | |
| Full 1979–2025 run | Done | see docs/run_notes.md |
| Annual Rx target (AFN/BFN) | Implemented | |
| Unit size + landowner from patches | Implemented | PAD-US 4.1 + BIA tribal owners; lognormal unit sizes fitted to TWIGS; large units under-predicted |
| Rate of spread + flame length (Rothermel) | Implemented | aspatial lookup joined to FBFM40 and slope; validated against published tables; live moisture L2 |
| Ventilation screen (NM SMP Appendix E, NARR) | Implemented | ventilation index ≥ 60,000 knot-feet; reanalysis, not forecasts |
| Green-up screen (GSI, NFDRS 2016 live fuel moisture) | Implemented | removes monsoon burn days; seasonal live moisture available as `fire_behavior.live_mode: seasonal` |
| Modelled vs observed burn timing (TWIGS) | Implemented, **discrepancy logged** | monsoon fixed; winter over- and spring under-predicted |
| Unit complexity (NWCG PMS 424 elements, OSM roads) | Implemented | block-scale approximation; cutoffs provisional; no aspect |
| Firing, line production, resource mix | **Stub** | placeholder parameters |
| State rollup + report | **Stub** (logic implemented, inputs placeholder) | docs/report.md (knitr; Quarto not installed) |

## Known discrepancies between modelled and observed burning

**Timing of burn windows (logged 2026-11-05; monsoon part fixed 2026-12-10, winter and spring unresolved; ventilation screen added 2026-12-14).** The modelled burn days do not match when New Mexico Forest Service burns actually happened. Modelled burn days are unit burn days (at least half of the unit's treatable area in prescription, green-up and ventilation screens applied) weighted by each unit's annual need. Observed values are completed TWIGS broadcast burns (905 burns, 508,000 acres, 1990-2026), by burned acres, after the cleaning below.

| Season | Modelled share of burn days | Before green-up and ventilation screens | Observed share of burned acres | Observed share of burns (count) |
|---|---|---|---|---|
| Dec-Mar | 55% | 33% | 10% | 10% |
| Apr-Jun | 21% | 12% | 54% | 29% |
| Jul-Sep (monsoon) | 2% | 38% | 9% | 33% |
| Oct-Nov | 22% | 17% | 27% | 28% |

**What limits each season** (share of treatable cell-days failing each Forest Plans bound, 1979-2025, before the green-up screen):
- Spring (Apr-Jun): 1-hr < 4% (71-86% of cell-days), 10-hr < 6% (85-94%) and RH < 15% (39-60%). Wind rarely binds (6-12%).
- Monsoon (Jul-Sep): almost nothing binds; this is what the green-up screen fixes.
- Winter: only Tmax < 7.2 °C binds (43-58% in Dec-Feb); the warmer winter days pass.

**Observed timing by period** (share of TWIGS burned acres):

| Period | Dec-Mar | Apr-Jun | April only | Jul-Sep | Oct-Nov |
|---|---|---|---|---|---|
| 1990-2011 | 8% | 48% | 28% | 17% | 27% |
| 2012-2021 | 11% | 63% | 21% | 6% | 20% |
| 2022-2026 | 12% | 42% | 7% | 2% | 45% |

Since Hermits Peak / Calf Canyon (2022), April burning has largely stopped and fall has taken its place. There were no spring burns in 2022 (national prescribed fire pause) or 2025. May and June still hold 35% of acres after 2022, so spring remains a major season.

**TWIGS cleaning.** TWIGS acres are the polygon area, not acres burned, and the same polygon is often logged more than once. Before comparing, the pipeline keeps completed records from 1990 on, drops records the TWIGS `error` field flags as `DUPLICATE_DROP`, counts each named polygon once (same name and acres; unnamed records need the same acres and date), and excludes COPPERTAN RX 22 (114,581 ac, a 31 x 29 km polygon that is almost certainly a planning-area footprint, 2021, Zuni Mountains area; settings under `twigs` in the config). This takes the data from 959 records and 758,000 acres to 905 records and 508,000 acres. An overlay of the 62 polygons over 2,500 ac on NIFC fire perimeters found only 2 inside a wildfire perimeter (White Bull RX 2018 in the Kellar fire, Cloverdale RX 2009 in the Pasco fire), so misclassified wildfires are not what skews the data. The large units are mostly Gila NF burns (Indian Peaks, Area 74, Eckleberger).

Month-by-month values: `results/tables/burn_season_modeled_vs_observed_by_month.csv`; figure: `results/figures/burn_season_modeled_vs_observed.png`.

What it means and what it does not:
- The burn-day definition (Swain et al. ST1 thresholds plus the green-up screen) is weather, dead fuel moisture and live fuel greenness. It still puts most burn days in winter, and too few in spring. Actual burning is concentrated in spring and fall.
- Observed burning also reflects staffing, smoke management, closures, snow and fire-season restrictions, so the observed pattern is not a pure weather-window benchmark. The mismatch is a prompt to look for missing constraints, not proof that the windows are wrong.
- The count-based shares show a spike of small burns in September (27% of burns but 6% of acres), so acres are the better comparison.
- Consequence: the modelled timing of statewide resource demand (the weekly demand curve) is shifted toward winter relative to real burning; the modelled peak week for crews is week 11 (mid-March). Total annual need (acres per year) is not affected, but the timing of demand and the synchrony between units are.
- Related: because real burning is mostly in cured-fuel seasons, this mismatch is also part of why the live moisture default is L2 and not L4 (see above).

Applied: the green-up screen (monsoon) and the NM SMP ventilation screen (a real permitting constraint; it moves winter only from 59% to 55%). Candidates for the rest: NM-specific winter temperature and spring dead fuel moisture bounds from NM burn plans; a post-2022 April management scenario. Tracked in the [to-do list](#to-do).
## Known limitations

- No bias correction of gridMET against RAWS.
- The ignition component threshold isn't applied.
- The NFDRS state-of-weather adjustment is an approximation from daily srad; the breakpoints are in `nfdrs.sow_breaks`.
- Mid-flame wind uses Swain's flat 1.5 × 0.4 scaling, so it doesn't account for canopy sheltering. Fuel-based WAFs are available with `wind.method: andrews`.
- BPS fire regime group can vary by map zone for the same BPS_CODE. The crosswalk makes one decision per BPS_CODE; aspen (I-C/IV-B) and mesic mixed conifer (I-C/III-A) are included everywhere.
- This is a planned-Rx estimate only. Designated wilderness is excluded, and fire need met by managed wildfire isn't counted. Wilderness Study Areas aren't excluded.
- WUI uses the broad CWiRRZ definition (anything within 2,400 m of buildings), so it includes much dry forest near scattered structures. WUI is applied to unit sizes and complexity, not to patch delineation.
- Unit sizes come from one lognormal fitted to Forest Service burns only (TWIGS has no other NM agencies) and are applied to all owners. Large units are under-predicted (34% of acres in units > 2,000 ac against 60% in TWIGS), most of all on the Gila, whose larger units are real (MTBS) but not explained by any physical layer tested. The 55% treatable share of gross unit area is a single statewide value.
- Complexity is computed on ~2 km blocks, not on delineated burn units, so it is an approximation of unit complexity. Aspect is not used. OpenStreetMap coverage of unmapped two-tracks is uneven in remote areas, which would overstate access difficulty there. The cutoffs are recommendations from the NM distributions, not calibrated to real burn plans. Under the `max` rule most acres rate High (73%, mid scenario).
- The minimum-patch filter uses GDAL sieve (see run notes). Patches crossing LANDFIRE tile seams are handled on the mosaic.
- Rate of spread is Rothermel surface **head fire** spread. Prescribed fire is usually ignited as backing, flanking or strip head fires, so this measures fire potential and containment demand, not how fast a firing crew lays down fire. It ignores crown fire and spotting, and assumes wind blows upslope.
- Rate of spread depends strongly on the live moisture scenario. The default L2 (two-thirds cured) is an assumption supported by observed burn timing and general phenology, not a measured New Mexico value; green fuels (L4) would give rates about five times lower and fully cured fuels (L1) about 1.5 times higher at the hot end (see [Why L2](#why-l2-live-fuel-moisture)).
- The hot scenario combines the driest fuels and the highest wind in the prescription window at the same time, and with L2 it gives flame lengths over 8 ft on 38% of treatable area. It is a bracket, not a typical condition; the mid-point scenario (about 4.4 ft) is closer to a typical prescription. Check against real prescriptions before using the hot scenario for planning.
- Modelled burn days are concentrated in different months than real burning: too many in winter and too few in spring, even with the green-up and ventilation screens (see [Known discrepancies](#known-discrepancies-between-modelled-and-observed-burning)). The timing of statewide resource demand is therefore not yet realistic (modelled peak in mid-March).
- The ventilation screen uses 32 km reanalysis (NARR) at 14:00 MST in place of NWS forecasts. It misses local valley inversions, so it is probably too permissive in winter, and it does not apply the SMP elevation adjustment.
- The green-up screen uses GSI with the NFDRS 2016 defaults, not calibrated to NM live fuel moisture observations. It also removes most June burn days (observed 9-10% of acres).
- The Rothermel package applies the Andrews et al. (2013) wind limit, so for the fastest fuels at the hot end its rates can exceed BehavePlus results that use the traditional limit.
- All downstream parameters are placeholders. State need figures show only that the pipeline works.

## Data sources

| Input | Source |
|---|---|
| gridMET (Abatzoglou 2013) | https://www.climatologylab.org/gridmet.html |
| North American Regional Reanalysis (NARR; Mesinger et al. 2006), NOAA PSL THREDDS | https://psl.noaa.gov/data/gridded/data.narr.html |
| New Mexico Smoke Management Program, Appendix E: Evaluation of Smoke Dispersion (NMED Air Quality Bureau, 2005) | https://www.env.nm.gov/air-quality/wp-content/uploads/sites/2/2023/03/SMPAppxE_Evaluation-of-Smoke-Dispersion_052505.pdf |
| Growing Season Index (Jolly, Nemani & Running 2005, Global Change Biology 11: 619-632); GSI-based live fuel moisture as in NFDRS 2016 | https://doi.org/10.1111/j.1365-2486.2005.00930.x |
| LANDFIRE LF2022 FBFM40, CC, CH, CBH, EVT; LF2020 BPS, SlpD (LFPS v2 via `rlandfire`) | https://www.landfire.gov/ |
| Fireshed Registry 4th ed. (Evers et al. 2025), RDS-2020-0054-4 | https://doi.org/10.2737/RDS-2020-0054-4 |
| Community Wildfire Risk Reduction Zones (Dillon et al. 2024), RDS-2024-0030 | https://doi.org/10.2737/RDS-2024-0030 |
| PAD-US 4.1 Fee ownership (USGS GAP) | https://doi.org/10.5066/P96WBCHS |
| MTBS burned area boundaries (used to check TWIGS large units) | https://apps.fs.usda.gov/arcx/rest/services/EDW/EDW_MTBS_01/MapServer/63 |
| Potential Control Location suitability 2026, RMRS (tested, not used in the model) | https://research.fs.usda.gov/rmrs/products/dataandtools/potential-control-location-suitability-model |
| BIA American Indian and Alaska Native Land Area Representations (AIAN-LAR) | https://biamaps.geoplatform.gov/server/rest/services/DivLTR/BIA_AIAN_National_LAR/FeatureServer/0 |
| TWIGS Treatment Index (past burns, NM) | https://gis.reshapewildfire.org/arcgis/rest/services/Hosted/Treatment_Index_View/FeatureServer/0 |
| Designated wilderness (National Wilderness Preservation System, wilderness.net, Nov 2024) | https://www.wilderness.net/GIS/Wilderness_Areas.zip |
| Swain et al. 2023, Commun Earth Environ 4:340, Table ST1 | https://doi.org/10.1038/s43247-023-00993-1 |
| Andrews 2012, RMRS-GTR-266 (WAF) | https://www.fs.usda.gov/research/treesearch/40651 |
| Scott & Burgan 2005, RMRS-GTR-153 (fuel bed depths) | https://www.fs.usda.gov/research/treesearch/9521 |
| Rothermel 1972, INT-115 (surface fire spread), via the `Rothermel` R package (Vacchiano & Ascoli) | https://doi.org/10.2737/INT-RP-115 |
| SW Coordination Center fire behavior reference tables, fuel model 1 (validation) | https://gacc.nifc.gov/swcc/predictive/outlooks/fire_behavior/reference_tables/documents/fm_1.htm |
| Live fuel moisture scenarios, Scott & Burgan 2005 (as in IFTDSS fuel moisture tables) | https://iftdss.firenet.gov/firenetHelp/help/pageHelp/content/00-concepts/fuelmoisturetables.htm |
| NWCG Fire Behavior Field Reference Guide, PMS 437 (live fuel moisture) | https://nwcg.gov/publications/pms437/fuel-moisture/live-fuel-moisture-content |
| Seasonality of prescribed fire weather windows and predicted fire behavior, northern Great Plains (Fire Ecology 2019; only a search summary was reviewed, full text not accessed) | https://doi.org/10.1186/s42408-019-0027-y |
| Cohen & Deeming 1985, PSW-GTR-82 (NFDRS) | https://www.fs.usda.gov/research/treesearch/27315 |
| State boundary (Census cartographic, via `tigris`) | https://www.census.gov/geographies/mapping-files.html |
