# Handoff: narrowing the report

**Due Fri Dec 4, 12:00 pm.** Report PDF, 8–10 min video, code zip (`teamID_` file names).

The analysis is done and the draft (`XX_report.pdf`, 33 pages) renders. It answers our question, but it also runs five side analyses that blur the conclusion. This note says what the report should prove, what to cut, and who does what.

## The conclusion (decided Dec 2)

> **Burst is real and different from the 40, but it doesn't help receivers get open.**

Every section, table, figure and slide should support that sentence. If something doesn't, cut it or move it to the appendix.

The three findings that carry it:

1. **Burst is a valid metric.** Time to top gear repeats between a player's two 40 attempts (reliability 0.67), is nearly unrelated to the 40 (r = 0.08), and explains part of the official 40 that top speed doesn't (R² 0.69 → 0.78).
2. **Burst doesn't predict separation beyond the 40.** 40 + Burst vs. 40: p = 0.28. On short routes, where we expected it to matter most (H1), the effect is −0.038 yd per SD (CI −0.088 to 0.012). H1 is not supported.
3. **McConkey vs. Hyatt shows it.** Same 40, opposite burst. Hyatt (slow burst, higher top speed) gets more separation on both short and deep routes.

## Two lines that must stay

Cutting side analyses is fine, but a null result is only convincing with these two lines kept:

- **The metric was chosen before we looked at outcomes**, by a reliability rule (Section 3.2). Say this early.
- **The null holds up**: same result with two-attempt players only, without the ±3 SD cap, in the regular season only, and on targeted routes only. One sentence is enough.

## What to keep and what to cut

| Section | Keep | Cut (or one sentence / appendix) |
|---|---|---|
| Exec summary | Rewrite around the three findings (≤ 500 words, no figures or jargon) | The "receivers differ less", "top speed helps" and production bullets |
| 3. Building burst | Selection rule; Fig 1 (reliability scorecard); Table 2 + 40 decomposition text; Fig 2 (burst vs. 40); Fig 3 (McConkey/Hyatt curves) | Table 1 (19 candidates: Fig 1 covers it); mention of the probe scripts |
| 4. Combine vs. games | At most one paragraph: "burst doesn't carry over to game movement" (r = −0.15 with the game time constant, CI includes 0) | Tables 3 and 4, the in-situ method, confound checks, most of Fig 4 |
| 5. Getting open | Outcome and context model; SOE reliability (one sentence); a short ladder: **M0 → M1 (40) → M3 (40 + Burst) → M4 (by route type)**; Table 7 rows for M3/M4 | M1b (10-yd split), M2 (Burst alone), M5 (draft pick) → one sentence each at most; CV and bootstrap tables → one sentence; robustness table → one sentence |
| 5.6 In-game measures | — | All of it. One line in Future Work. |
| 5.7 Production | One sentence at most ("Burst didn't predict targets, yards, YAC or EPA either") | Table 14 |
| 6. Case studies | McConkey vs. Hyatt: Table 15 and Fig 7 (game speed curves) | Table 16 (top/bottom 5), Fig 8 (quadrants) |
| 7–9 | Discussion, limitations, future work, shortened to match | Anything about in-game top speed |

**Target:** about 12–15 pages, 4–5 figures, 4–5 tables (now 33 pages, 8 figures, 16 tables).

## Tasks

**Report editor** (`XX_report.qmd`)
- Rewrite the executive summary around the three findings.
- Remove the cut sections and their table chunks. Then search for `@tbl-` and `@fig-` and for inline `` `r ...` `` numbers that point at removed objects (e.g. `g_coef`, `chk`, `sec_tab`, `cv_tab`, `boot`).
- Shorten Discussion, Limitations and Future Work to match.

**Code owner** (`analysis/`)
- The assignment wants code shown with its output, so keep roughly six key chunks visible: `b1_metrics`, `b1_choose`, `b1_decomp`, `b3_data`, `b3_ladder`, `b4_pair`. For data-loading and plumbing chunks, set `#| echo: false` in the report.
- In `03_outcome_models.R`, delete `b3_ingame`, `b3_topspeed`, `b3_secondary` and `b3_cv_boot` (or keep `b3_cv_boot` hidden if the report keeps its one sentence).
- Trim the ladder in `b3_ladder` to M0, M1, M3, M4, and the `lrt_tab` rows to match.
- **Watch the dependencies:**
  - `b3_figs` builds Fig 5 from `g_coef` (in-game). Delete those rows, or it errors once `b3_ingame` is gone.
  - Fig 6 is built from `lad_tab`/`lrt_tab`, so it changes when the ladder is trimmed. Consider dropping Fig 6: Table 5 covers it.
  - `b3_robust` uses `fit()` and `lad` from `b3_ladder`. Keep it, but its output only feeds one sentence.
  - `04_case_studies.R` reads `game_profiles.rds` (from `02`) for the game top speed in the pair table and Fig 7. Keep `02` running, or keep its committed output in `data/derived/`, even if the report shows none of it.
- Re-render from scratch and confirm it runs: `quarto render XX_report.qmd` (~45 s).

**Figures**
- Rebuild the main result figure (Fig 5, `b3_figs`) with the combine rows only: 40 and Burst for all, short and deep routes. It becomes the one picture that carries finding 2.

**Presentation** (8–10 min, faces visible)
- Four beats, about 6–8 slides:
  1. The 40 bundles two traits.
  2. How we measured burst: McConkey/Hyatt combine curves, plus the 40 decomposition.
  3. The test: one result figure.
  4. Takeaway: trust the top-speed part of the 40; don't pay for a fast start.

## Gotchas when editing

- **Chunk labels go in the header**, `{r b3_ladder}`, not in `#| label:`. Otherwise `knitr::read_chunk` silently leaves the chunk empty. Don't write comments that look like `## ---- name ----` inside the scripts.
- **Keep table captions (`tbl-cap`) ASCII.** R renders in the C locale, so `→`, `–` and `≥` show up as `<U+2192>` and similar. Figure captions written in markdown are fine.
- `data/derived/` is in the repo, so you don't need the 2.3 GB raw CSVs. Only `00_build_cache.R` needs them.
- Before submitting: put the team ID and names in the title block, rename to `teamID_report.pdf`, and build `teamID_code.zip` (qmd + `analysis/` + `data/derived/` + `plots/`).
