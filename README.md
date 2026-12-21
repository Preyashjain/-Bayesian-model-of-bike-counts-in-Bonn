# Bike counts in Bonn: a Bayesian model

ABDA course project. We model daily cyclists at Bonn's 14 active counting stations with brms:
how much do temperature, rain and weekends change cycling, and do stations react differently?

## Run it

From this folder, in this order:

```
Rscript R/00_setup.R        # once per computer: installs packages and CmdStan
Rscript R/01_download.R     # raw data (skips files that are already there)
Rscript R/02_build_data.R   # writes data/processed/bike_daily.csv
Rscript R/03_check_data.R   # must end with "All checks passed."
Rscript R/04_figures.R      # writes figures/
```

## The table: `data/processed/bike_daily.csv`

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

## Cleaning rules

1. All channels of a station are added up. This matches the city's own bridge totals exactly.
2. Zeros stay in. Blank days become `NA`.
3. S14 from 1 June to 28 August 2025 is excluded: the sensor recorded up to 52,101 bikes a day
   (normal: about 1,000), with thousands per hour at night.
4. Days with less than 95 % of their readings are excluded, because the total would be too low (18 station-days).
   The missing hour when the clocks go forward does not count.
5. Weather comes from DWD station 00603 (Königswinter-Heiderhof). It has no sunshine data, so sunshine
   comes from Köln/Bonn airport (02667), which also fills 12 days without a rain value.

## Known problems (for the limitations section)

- Six stations (S03, S04, S05, S06, S07, S15) drop to zero on different days in autumn 2024 and all return on
  1 January 2025. This looks like an export problem, not like closed paths. We could not confirm it.
- The city records some outages as zeros and others as blanks. S09 has both.
- Station coordinates come from an archived copy of the city's map service, which has been offline since July 2025.
- One weather record is used for all stations.

## Notes for the models

- All stations share the same weather on a given day. Consider `(1 | date)`, otherwise intervals may be too narrow.
- Temperature and season move together. Decide on a day-of-year term before interpreting the temperature effect.
- `gp()` rescales distances by default. Use `scale = FALSE` if the length-scale should be in km.
  Stations are 0.05 to 13.7 km apart; only S03 and S04 are practically in the same place (50 m).
- Run `get_prior()` on every model. Easy to miss: the station SD in the `zi` part and the GP's own `sdgp`.

## Decisions we still have to make

- [ ] Years for fitting and testing (suggestion: fit 2023 and 2024, test on 2025)
- [ ] Minimum data per station (all 14 have at least 521 usable days in 2023 to 2025)
- [ ] Rain as `rainy_day`, `rain_mm` or both
- [ ] What to do with the autumn 2024 zeros
- [ ] Who owns which part

## Sources

- Bike counts and station locations: Bundesstadt Bonn, opendata.bonn.de, CC0
- Weather: Deutscher Wetterdienst, Climate Data Center
- Public and school holidays in NRW: openholidaysapi.org
- Lecture periods: University of Bonn semester dates, archived pages
