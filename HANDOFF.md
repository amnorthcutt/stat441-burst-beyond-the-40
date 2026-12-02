# Handoff

**Due Fri Dec 4, 12:00 pm.** Report PDF, 8–10 min video, code zip (`teamID_` file names).

## The conclusion (decided Dec 2)

> **Burst is real and different from the 40, but it doesn't help receivers get open.**

The three findings that carry it:

1. **Burst is a valid metric.** Time to top gear repeats between a player's two 40 attempts (reliability 0.67), is nearly unrelated to the 40 (r = 0.08), and explains part of the official 40 that top speed doesn't (R² 0.69 → 0.78).
2. **Burst doesn't predict separation beyond the 40.** 40 + Burst vs. 40: p = 0.28. On short routes, where we expected it to matter most (H1), the effect is −0.038 yd per SD (CI −0.088 to 0.012). H1 is not supported.
3. **McConkey vs. Hyatt shows it.** Same 40, opposite burst. Hyatt (slow burst, higher top speed) gets more separation on both short and deep routes.

Two lines must stay in the report and the talk, because they make the null result believable:

- **The metric was chosen before we looked at outcomes**, by a reliability rule (Section 3.2).
- **The null holds up**: two-attempt players only, no ±3 SD cap, regular season only, targeted routes only (Appendix A).

## Status: the report is narrowed (done Dec 2)

`XX_report.pdf` is now a 13-page main body (was 30) plus appendices: 6 figures and 4 tables in the body.

| Section | Now |
|---|---|
| Exec summary | Rewritten around the three findings (416 words) |
| 3. Building burst | Selection rule, reliability figure, 40 decomposition, burst-vs-40 scatter, McConkey/Hyatt combine curves |
| 4. Combine vs. games | One paragraph and one figure: top speed carries over, burst doesn't |
| 5. Getting open | Short model ladder M0 → M1 (40) → M3 (40 + Burst) → M4 (by route type); main-result figure; checks and production (H3) in one paragraph each |
| 6. Case study | McConkey vs. Hyatt only |
| Appendix A | Robustness, bootstrap, cross-validation and production tables |
| Appendix B | All code not shown in the body, printed in run order |

**Removed** from the report and the code:
- The in-game cross-fitted models.
- The top-speed role checks.
- The 10-yard-split, Burst-alone and draft-pick models.
- The confound adjustments for the combine-vs-game comparison.
- The top/bottom separators table.
- The quadrant figure.

The full 33-page version is preserved at the git tag `full-version` (`git checkout full-version`).

**Verified:** every number the report kept matches the full version exactly (ladder, effects, robustness, bootstrap, cross-validation, production, case study; same 29,725 routes and 74 receivers).

## Still to do

- **Team ID and names** in the title block (`author:` in `XX_report.qmd`). Then rename the output to `teamID_report.pdf`.
- **Read-through** of the 13-page body by everyone. Main thing to check: does every section serve the conclusion?
- **Presentation** (8–10 min, faces visible), about 6–8 slides in four parts:
  1. The 40 bundles two traits.
  2. How we measured burst: Fig 3 (McConkey/Hyatt curves) and Table 1.
  3. The test: Fig 5, the main result.
  4. Takeaway: don't pay for a fast start in a straight-line sprint.
- **`teamID_code.zip`**: `XX_report.qmd`, `analysis/`, `data/derived/`, `plots/`.

## Gotchas when editing

- **Render** with `quarto render XX_report.qmd` (~45 s). It runs `analysis/01`–`04` in order. `data/derived/` is in the repo, so the 2.3 GB raw CSVs are only needed for `00_build_cache.R`.
- **Chunk labels go in the header**, `{r b3_ladder}`, not in `#| label:`. Otherwise `knitr::read_chunk` silently leaves the chunk empty. Don't write comments that look like `## ---- name ----` inside the scripts.
- **Keep table captions (`tbl-cap`) ASCII.** R renders in the C locale, so `→`, `–` and `≥` show up as `<U+2192>` and similar. Figure captions written in markdown are fine.
- **Script dependencies:**
  - `03` reads `game_halves_key.rds`, written by `02`, for the SOE split-half check.
  - `04` reads `player_soe.rds`, written by `03`'s `b3_cv_boot` chunk, and `game_profiles.rds` from `02`.
  - Keep the scripts in order.
- **Most code in the body is hidden** (`#| echo: false`) and reprinted in Appendix B through `ref.label` chunks. If you add or rename a chunk, update Appendix B too.
