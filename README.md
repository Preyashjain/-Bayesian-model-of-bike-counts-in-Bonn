<h1 align="center">🚲 Bike counts in Bonn: a Bayesian model.</h1>

<p align="center">
  <img src="https://img.shields.io/badge/R-%E2%89%A5%204.1-276DC3?style=flat-square&logo=r&logoColor=white" alt="R 4.1 or newer">
  <img src="https://img.shields.io/badge/brms%20%2B%20Stan-Bayesian%20workflow-B2001D?style=flat-square" alt="brms and Stan">
  <img src="https://img.shields.io/badge/data-CC0%20open%20data-2EA44F?style=flat-square" alt="Open data, CC0">
  <img src="https://img.shields.io/badge/status-data%20ready%2C%20models%20in%20progress-F59E0B?style=flat-square" alt="Status: data ready, models in progress">
</p>

<p align="center">
  <b>ABDA course project, TU Dortmund.</b><br>
  How much do temperature, rain and weekends change cycling in Bonn, and do the city's counting stations react differently?
</p>

<p align="center">
  <b>14</b> counting stations &nbsp;·&nbsp; <b>1,461</b> days (2022 to 2025) &nbsp;·&nbsp; <b>18,445</b> usable station-days &nbsp;·&nbsp; <b>29.8 million</b> cyclists counted
</p>

<p align="center">
  <img src="figures/03_station_map.png" alt="Map of Bonn's 14 bicycle counters, sized by median cyclists per day" width="640">
</p>

---

## ⚡ Run it

From this folder:

```bash
Rscript R/00_setup.R   # once per computer: installs packages and CmdStan
Rscript R/run_all.R    # downloads, builds, checks and plots, stopping at the first error
```

Or one step at a time:

```bash
Rscript R/01_download.R     # raw data (skips files that are already there)
Rscript R/02_build_data.R   # writes data/processed/bike_daily.csv
Rscript R/03_check_data.R   # must end with "All checks passed."
Rscript R/04_figures.R      # writes figures/
```

```mermaid
flowchart LR
  A["City of Bonn<br/>bike counts"] --> D
  B["DWD<br/>daily weather"] --> D
  C["Holidays and<br/>lecture periods"] --> D
  D["01 download<br/>02 build"] --> E["bike_daily.csv<br/>one row per station-day"]
  E --> F["03 checks<br/>against the city's own totals"]
  E --> G["04 figures"]
  E --> H["brms models<br/>(next)"]
```

## 🗂️ Project structure

```
.
├── R/
│   ├── 00_setup.R          packages and CmdStan
│   ├── 01_download.R       raw data into data/raw
│   ├── 02_build_data.R     one row per station and day
│   ├── 03_check_data.R     stops if anything is wrong
│   ├── 04_figures.R        descriptive figures
│   └── run_all.R           runs 01 to 04 in order
├── data/
│   ├── raw/                as downloaded, never edited
│   ├── external/           calendar.csv (holidays, lecture periods)
│   └── processed/          bike_daily.csv, stations.csv
└── figures/
```

## 📋 The table: `data/processed/bike_daily.csv`

One row per station and day, 14 stations x 1461 days (2022 to 2025).

| Column | Meaning |
|---|---|
| `station`, `name` | S01 to S15. S10 is the city's 5.10. S12 never delivered data and is left out. |
| `count` | **Use this in the models.** Daily total. Zeros are kept, unusable days are `NA`. |
| `status` | `ok`, `zero`, `no data`, `partial day`, `sensor fault` |
| `zero_run` | Length in days of the block of zeros this day belongs to |
| `count_raw` | Total before anything was excluded. For checking only. |
| `temp_mean`, `temp_max` | Degrees C |
| `rain_mm`, `rainy_day` | Daily rain; `rainy_day` is 1 from 1 mm. `rain_filled` marks days taken from the airport. |
| `sun_hours`, `wind_mean` | Sunshine in hours, mean wind in m/s |
| `weekend`, `public_holiday`, `school_holiday`, `lecture_period` | 0 or 1 |
| `year`, `weekday`, `day_of_year` | Calendar helpers |

`data/processed/stations.csv` has the coordinates, also in km (`x_km`, `y_km`) for the Gaussian process.

## 🧹 Cleaning rules

1. All channels of a station are added up. This matches the city's own bridge totals exactly.
2. Zeros stay in. Blank days become `NA`.
3. S14 from 1 June to 28 August 2025 is excluded: the sensor recorded up to 52,101 bikes a day
   (normal: about 1,000), with thousands per hour at night.
4. Days with less than 95 % of their readings are excluded, because the total would be too low (18 station-days).
   The missing hour when the clocks go forward does not count.
5. Weather comes from DWD station 00603 (Königswinter-Heiderhof). It has no sunshine data, so sunshine
   comes from Köln/Bonn airport (02667), which also fills 12 days without a rain value.

<p align="center">
  <img src="figures/01_data_status.png" alt="Status of every station-day from 2022 to 2025" width="820">
</p>

## ✅ How we know the table is right

`03_check_data.R` stops with an error if any check fails. The strongest checks compare our sums with totals the city calculated itself:

- every station's 2024 total equals the city's `Summe` row
- the Kennedybrücke, Nordbrücke and Südbrücke totals for 2022, 2023 and 2025 equal the city's bridge columns
- every station and day appears exactly once, and all stations lie inside Bonn
- no gaps in weather or calendar, all weather values plausible, 11 public holidays a year, and spot checks on known dates

## ⚠️ Known problems (for the limitations section)

- Six stations (S03, S04, S05, S06, S07, S15) drop to zero on different days in autumn 2024 and all return on
  1 January 2025. This looks like an export problem, not like closed paths. We could not confirm it.
- The city records some outages as zeros and others as blanks. S09 has both.
- Station coordinates come from an archived copy of the city's map service, which has been offline since July 2025.
- One weather record is used for all stations.

<details>
<summary><b>📈 Daily counts at every station</b></summary>
<br>
<img src="figures/02_daily_counts.png" alt="Daily cyclists at each of the 14 counting stations, 2022 to 2025">
</details>

## 🧠 Notes for the models

- All stations share the same weather on a given day. Consider `(1 | date)`, otherwise intervals may be too narrow.
- Temperature and season move together. Decide on a day-of-year term before interpreting the temperature effect.
- `gp()` rescales distances by default. Use `scale = FALSE` if the length-scale should be in km.
  Stations are 0.05 to 13.7 km apart; only S03 and S04 are practically in the same place (50 m).
- Run `get_prior()` on every model. Easy to miss: the station SD in the `zi` part and the GP's own `sdgp`.

## 🗳️ Decisions we still have to make

- [ ] Years for fitting and testing (suggestion: fit 2023 and 2024, test on 2025)
- [ ] Minimum data per station (all 14 have at least 521 usable days in 2023 to 2025)
- [ ] Rain as `rainy_day`, `rain_mm` or both
- [ ] What to do with the autumn 2024 zeros
- [ ] Who owns which part

## 📚 Sources

- Bike counts and station locations: Bundesstadt Bonn, opendata.bonn.de, CC0
- Weather: Deutscher Wetterdienst, Climate Data Center
- Public and school holidays in NRW: openholidaysapi.org
- Lecture periods: University of Bonn semester dates, archived pages
