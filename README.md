# Burst Beyond the 40

STAT 441 Project 3 (2027 NFL Big Data Bowl). Does a combine acceleration ("Burst") metric, built from combine tracking data, explain NFL wide receiver success beyond the 40-yard dash?

- `XX_report.qmd` / `XX_report.pdf`: the report (executive summary plus technical report with code)
- `analysis/00_build_cache.R`: reduces the raw Big Data Bowl CSVs to the receiver-only files in `data/derived/`
- `analysis/01`–`04`: Burst metric, game profiles, outcome models, case studies (run by the report)
- `plots/`: figures written by the scripts
- `HANDOFF.md`: **start here**: the agreed conclusion and what to cut
- `PROJECT_PLAN.md`: plan and progress log

## Reproduce

`data/derived/` is included, so the raw data is optional:

```bash
quarto render XX_report.qmd
```

To rebuild the cache, put the raw 2027 Big Data Bowl CSVs in the project root and run `Rscript analysis/00_build_cache.R`.

R packages: data.table, lme4, splines, ggplot2, knitr.
