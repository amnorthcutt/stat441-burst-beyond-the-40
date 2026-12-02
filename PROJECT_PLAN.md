# STAT 441 Project 3 — Plan: "Burst Beyond the 40"

**Due: Friday Dec 4, 12:00 pm (noon).** Deliverables: `teamID_report.pdf`, `teamID_presentation.mp4` (8–10 min, face + slides), `teamID_code.zip`.
Plan written Wed Dec 2. That leaves about 1.5 working days, so the plan is scoped to fit that window, with clear points where we stop adding and start writing.

---

## 1. What we're trying to do

**Idea (ours):** Use combine 40-yard dash tracking to build an *acceleration* statistic that sits alongside the 40 time, then test whether it explains NFL wide receiver success.

**Who it's for:** A front-office or scouting audience (also the 2027 Big Data Bowl theme, which is about linking pre-draft data to NFL performance).

**Why it matters:** The 40 time is one number that mixes two different abilities: how fast you get going (burst) and how fast you can go (top speed). Two receivers can both run 4.45 with very different starts. If burst predicts something the 40 misses, such as getting open on short routes, that's information teams could use on draft day.

**Success looks like:**
1. An acceleration metric that is **repeatable** (agrees with itself across a player's two 40 attempts) and **not just the 40 in disguise**.
2. Evidence on whether it shows up in games and whether it predicts WR outcomes **after accounting for the 40**, with honest uncertainty given about 80–95 receivers.
3. Two or three player case studies that make it concrete (same 40, different burst: what happens on Sundays).

A null result on outcomes is still a valid project if the metric is sound and the test is fair. We should say that plainly rather than hunt for a positive result.

---

## 2. What the data actually contains (checked Dec 2)

| File | What's in it | Key facts for us |
|---|---|---|
| `combine_results.csv` | 510 players (2023–25 drafts) | 107 WRs; 97 have an official 40 and 10-yd split. The 10-yd split has very little spread (1.46–1.61 s). |
| `combine_tracking.csv` | 10 Hz tracking of combine drills | **94 WRs have tracked 40s**, usually 2 attempts. WR route drills (gauntlet, slant, out, curl, go…) are also tracked. |
| `game_tracking_2023/24/25.csv` | 10 Hz game tracking | **Only the 510 drafted players are tracked; no defenders, no ball.** We can't compute separation ourselves. The `a` column is total acceleration magnitude (never negative), so forward acceleration has to come from the change in speed. |
| `player_play.csv` | One row per player per play | 43,386 WR routes by 106 WRs; **`separation_at_pass_forward` is filled on ~38k routes (targeted or not)**; also `route_ran`, `target`, `rec_yards`, `yards_after_catch`, `expected_yards_after_catch`, `expected_points_added`, `cushion`, `team_coverage_man_zone`. |
| `player_career_successes.csv` | Career snaps, starts, Pro Bowls | Small samples and confounded by draft capital, so secondary use only. |
| `players.csv`, `games.csv` | Draft pick, college; 2023–25 seasons incl. pre/post | |

Sample sizes: 76 WRs have ≥100 routes and 62 have ≥200. The 2025 draft class has only one season of games.

### Probe results (rough, scripts in `analysis/probes/`)

These are early checks, not final results, but they change the plan:

- **Top speed from the tracked 40 is very repeatable** (r = 0.89 between attempts) and lines up with the official 40 (r = −0.83).
- **Anything timed from "the start" is not repeatable** (time to 5/10/20 yd, r ≈ 0.1–0.2 between attempts). The moment a player starts moving is fuzzy in tracking (rocking in the stance, onset threshold). A standard sprint-curve fit (`v(t) = vmax(1−e^(−t/τ))`) gave an A0 that didn't repeat at all (r = 0.08).
- **Measuring acceleration against speed instead of the clock fixes most of that.** "Time from 2 yd/s to 90% of own top speed" repeats at r = 0.50 (≈0.67 when averaging two attempts) and is almost uncorrelated with the 40 (r = 0.08). That's the shape we want: a separate, measurable trait.
- The **official 10-yd split barely correlates with any tracking measure** (|r| ≤ 0.35). That's worth one paragraph in the report: it suggests the official split is a weak acceleration measure.
- **In-game profiles** (the "in-situ acceleration–speed profile" from soccer GPS research, Morin et al. 2021) fit well per player (median R² ≈ 0.98). In-game top speed tracks the 40 (r = −0.42), but in-game max acceleration didn't track any combine measure (r ≈ 0). We haven't yet checked whether the in-game acceleration measure is itself repeatable.

---

## Progress log

### Phase 0: done (Dec 2)
`analysis/00_build_cache.R` → `data/derived/` is **~22 MB total** (game tracking 19.6 MB, routes 2.3 MB, combine 40 0.2 MB). 107 WRs, 176 tracked 40 attempts, 3.4 M game frames, 43,386 routes. Runtime ~1 min.

### Phase 1: done (Dec 2). `analysis/01_combine_burst.R`
- **Burst metric = "time to top gear":** seconds from 2 yd/s to 90% of the player's own top speed in the tracked 40, averaged over attempts. `burst_score` = the same value as a flipped z-score (higher = quicker); `burst_score_w` = capped at ±3 SD, **use this one in models**.
- **How it was chosen (rule fixed before opening any outcomes):** not a top-speed measure; |r| with the 40 < 0.4; defined for ≥ 90% of attempts; then the highest attempt-to-attempt r. Result: r = 0.50 between attempts (≈ 0.67 for the 2-attempt mean), r = 0.08 with the 40. "Accel at 4 yd/s" repeated better (0.60) but is missing for 36% of attempts.
- **Independent check:** official 40 ~ 40/top speed alone R² = 0.69 → + time to top gear R² = 0.78 (F = 36, p < 1e-7). So Burst explains part of the officially timed 40 beyond top speed.
- **What Burst means (say it this way in the report):** how early a player reaches his top gear, the time constant of his sprint curve. It is *not* simply first-step explosiveness. Holding the 40 fixed, a quicker Burst comes with a lower top speed: an early-plateau "short-area" profile vs. a "keeps building speed" deep-threat profile.
- **Measures that failed and why:** anything timed from the clip start or from very low speeds (peak accel, time 2→6 yd/s, max accel from the accel-speed line) repeats at r ≤ 0.18. Each clip starts after the player is already moving, and the smoothed early-phase acceleration varies attempt to attempt. Single-crossing thresholds near top speed are also sensitive where the curve is flat. Whole-curve alternatives (model-fit τ, time lost vs. top speed) repeated worse (0.28–0.34); see `analysis/probes/04_probe_robust_burst.R`.
- **Outlier:** Brian Thomas (one attempt) is about 4 SD quicker on every variant, so it's likely real but influential → models use the capped score, and the sensitivity checks drop single-attempt players.
- **The official 10-yd split is essentially unrelated to every tracking measure** (|r| ≤ 0.35; r = 0.03 with Burst). Worth one paragraph.
- **Case-study pair (chosen from route counts only, not outcomes):** Ladd McConkey (4.39, quick Burst, 22.4 mph top speed) vs. Jalin Hyatt (4.40, slow Burst, 23.7 mph). Ranked list of other pairs: `data/derived/case_pairs_top10.csv`.
- **Outputs:** `data/derived/burst_players.rds/.csv`, `burst_attempts.rds`, `burst_candidates.rds`, `forty_decomposition.csv`; figures in `plots/phase1/` (pair speed curves, Burst vs 40 scatter, repeatability scorecard).
- **Phase 2 tie-in:** the in-game analog of Burst is the in-situ profile's time constant (S0_game / A0_game). Compare it directly with combine time to top gear, along with release speed at 1 s after the snap.

### Phase 2: done (Dec 2). `analysis/02_game_profiles.R` (~10 s)
- **Game measures per WR:** in-situ accel-speed profile (A0_game, S0_game, tau_game = S0/A0, median fit R² 0.98), game top speed (95th pct of per-play max), release speed 1.0 s after the snap on standstill starts relative to the route-type average. 84 WRs pass the minimum for a profile (≥ 2,000 frames at ≥ 3 yd/s, R² ≥ 0.8), 97 for release (≥ 30 routes); 75 also have a combine Burst.
- **Game tracking facts:** about 1 s of pre-snap frames (snap ≈ frame 11); 92.5% of routes start from < 1 yd/s. Even go routes average only ~7.2 yd/s at 2.5–3 s, so no in-game "time to 90% of top speed" is possible. That's why the max-effort profile is used instead.
- **Game measures repeat very well** (odd vs. even games, Spearman-Brown): A0 0.91, S0 0.92, tau 0.89, top speed 0.90, release at 1 s 0.81, release at 1.5 s 0.76.
- **Top speed carries over:** combine top speed vs. game top speed r = 0.51 (0.33 to 0.66); the official 40 vs. game top speed r = −0.52. Still holds after adjusting for frames, deep-route share and weight (t = 3.5).
- **Burst does not carry over:** combine time to top gear vs. game tau r = −0.15 (−0.37 to 0.08), vs. A0_game 0.18, vs. release at 1 s 0.03. Adjusted for frames, deep-route share and weight: t = −1.6, 1.9 and 0.3, and the first two point the *wrong* way. Correcting for measurement noise in both measures only lifts these to |r| ≈ 0.2.
- **Confounds found in game measures:** A0_game rises with sample size (r = 0.36 with log frames); game top speed reflects role (r = 0.47 with deep-route share, −0.55 with weight). If game measures are used in Phase 3, adjust for these.
- **Possible explanations, not yet tested:** combine Burst is a straight-line, standing-start trait; route acceleration involves stance, release moves and leverage. The combine clip also misses the true start, so the first step isn't captured (Phase 1). Or Burst may simply not be a stable athletic trait at this level of measurement precision.
- **Outputs:** `data/derived/game_profiles.rds`, `game_reliability.csv`, `combine_vs_game.csv`, `combine_vs_game_adjusted.csv`; `plots/phase2/fig4_combine_vs_game.png`.
- **What this means for Phase 3:** H1 (combine Burst → short-route separation) stays the primary test as fixed in advance, but a null result is now the expected outcome. **Decided (user, Dec 2): include the in-game measures** as a clearly labeled secondary, non-pre-draft analysis.

### Phase 3: done (Dec 2). `analysis/03_outcome_models.R` (~10 s)
- **Sample:** regular season + postseason, 9 route types (screens, wheels and angles dropped), routes with separation, cushion and a snap-to-throw time of 1–8 s → 29,725 routes, 84 WRs; ladder sample (40, 10-yd split and Burst all present) 25,412 routes, 74 WRs. **24 of 94 WRs went undrafted:** pick set to 260 plus an undrafted flag rather than dropping them.
- **Context model:** route type, snap-to-throw time (spline; computed from tracking events since it isn't in `player_play`), cushion, man/zone, alignment (wide/slot), down, log yards to go, season.
- **SOE is a small but real trait:** receiver SD 0.17 yd vs. play SD 1.76 yd (receivers ≈ 0.9% of unexplained variance). Still clearly nonzero (LRT χ² = 103) and moderately stable (odd vs. even games r = 0.43, full-sample reliability ≈ 0.60). This is the ceiling on what any predictor can do.
- **Ladder (LRTs):** 40 vs. context p = 0.054 (explains 7% of the between-WR spread); + official 10-yd split p = 0.25; Burst alone p = 0.32; **40 + Burst vs. 40 p = 0.28 (main test: no)**; by route type p = 0.29; + draft pick p = 0.28.
- **Effects per 1 SD:** faster 40 → +0.048 yd (CI 0.001 to 0.094). Burst → −0.026 overall, **−0.038 on short routes (−0.088 to 0.012): H1 not supported, if anything the wrong sign**, and −0.007 on deep routes.
- **Leave-one-WR-out CV:** no predictor set beats the intercept-only model by more than ~1.6% RMSE. **Receiver bootstrap** (2,000 reps): the Burst CI includes 0 for overall, short and deep SOE.
- **Robustness of the Burst null:** two-attempt players only, uncapped Burst, regular season only, targeted routes only. All estimates fall between −0.04 and 0.00, and every CI includes 0.
- **In-game, cross-fitted** (game measures from a player's *other* half of games): adding release speed + game tau + game top speed improves fit (p = 0.0003). **Only game top speed matters: +0.095 yd/SD (0.050 to 0.140)**, on short (+0.115) and deep (+0.069) routes. Release speed and game tau ≈ 0. It adds beyond combine 40 + Burst (p = 0.019, 69 WRs).
- **Top-speed checks:** adjusting for deep-route share → +0.122 (0.071 to 0.172), so it isn't role. **Pre-draft combine top speed also predicts separation: +0.049 (0.002 to 0.096).** That can't be reverse-caused by getting open. Possible caveat (hypothesis): part of the in-game top-speed effect may run backwards (open receivers run unimpeded). The pre-draft effect is about half the size.
- **Secondary outcomes** (57 WRs with ≥ 100 routes; exploratory, many tests): Burst predicts none of targets/route, yards/route, YAC over expected or EPA/target (all p > 0.17). A slower 40 → *more* YAC over expected (+0.25 yd/SD, p = 0.02), likely noise or a size/strength effect. No in-game measure predicts them (all p > 0.08).
- **Headline story:** *The 40 mixes two traits. Its top-speed part shows up on Sundays (in-game speed and a little extra separation). Its acceleration part (Burst) can be measured and is distinct from the 40, but it doesn't carry over to games or predict getting open, production or YAC. The official 10-yd split doesn't either.*
- **Outputs:** `data/derived/phase3_*.csv`, `player_soe.rds`; `plots/phase3/fig5_effects_forest.png`, `fig6_ladder_variance.png`.

### Phase 4: done (Dec 2). `analysis/04_case_studies.R`
- **McConkey vs. Hyatt** (pair chosen in Phase 1 from route counts only): 40s of 4.39 and 4.40, Burst +1.49 vs. −1.97 SD, combine top speed 22.4 vs. 23.7 mph, game top speed 18.2 vs. 19.5 mph. Hyatt's SOE is higher on short routes (+0.16 vs. −0.13) and on deep routes (+0.07 vs. +0.04). McConkey produces far more (0.217 vs. 0.108 targets per route; 2.00 vs. 0.69 yards per route), so SOE is only part of a receiver's value.
- **Top 5 and bottom 5 separators (300+ routes):** both groups mix quick- and slow-burst receivers. Three of the top five, and none of the bottom five, are faster than the average receiver in games (18.4 mph).
- **2x2 split (median 40 × median Burst):** Fast 40 + slow Burst has the highest mean SOE (short +0.06, deep +0.05), but every group's CI overlaps. Descriptive only.
- **Outputs:** `case_pair.csv`, `case_top_bottom.csv`, `case_quadrants.csv`; `plots/phase4/fig7_quadrants.png`, `fig8_pair_game_speed.png`.

### Phase 5: report drafted (Dec 2). `XX_report.qmd` → `XX_report.pdf` (33 pages, renders in ~45 s)
- Quarto renders to Typst. `knitr::read_chunk` pulls the `## ---- label ----` sections of `analysis/01`–`04` into the report, so the report and the scripts share one copy of the code. Labels must go in the chunk header (`{r b1_load}`), not in `#| label:`.
- The executive summary is 497 words, with no figures or jargon. The technical report has 16 tables, 8 figures, references and a reproducibility appendix.
- The R session renders in the C locale, so non-ASCII text in `tbl-cap` turns into `<U+2192>`. Keep table captions ASCII (fig captions written in markdown are fine).
- **Still to do:** team ID and names (title block, then rename to `teamID_report.pdf`); slides and an 8–10 min recording; `teamID_code.zip` (qmd + `analysis/` + `data/derived/` + `plots/`).

---

## 3. Directions considered (ranked)

| # | Direction | Strength | Risk | Verdict |
|---|---|---|---|---|
| **1** | **Combine burst metric → WR success.** Build a reliable speed-indexed burst stat from the tracked 40 and test whether it predicts separation and production beyond the 40, especially on short/breaking routes vs. deep routes. | Matches the BDB 2027 theme exactly. Cleanest story. Pre-draft measure → pro outcome, so no circularity. | Only ~80 WRs with both, so power is limited. | **Core project** |
| 2 | **"Plays faster than he tests."** Per-player in-game acceleration–speed profile compared with the combine profile. | Shows whether the combine measure transfers to games. Good visuals. | In-game burst depends on usage (deep threats sprint from a standstill more often), so using it to predict in-game success is partly circular. | **Use as the validation step (Phase 2)**, not as the main predictor |
| 3 | **Break burst:** re-acceleration out of cuts in combine route drills and in games. | Most novel and closest to what actually creates separation. | Needs break detection per route type. Too much for 1.5 days. | **Future work** (name it in the conclusion) |
| 4 | **Career success model** (snaps, starts, Pro Bowl) from combine metrics. | Simple to explain. | Tiny n, dominated by draft pick, 2025 class has 1 season. | **One secondary table** at most |

**Main hypotheses (fix these before looking at outcomes):**
- **H1:** After controlling for the 40, more burst → more separation on **short/breaking routes** (slant, hitch, in, out, flat, cross).
- **H2:** On **vertical routes** (go, post, corner), top speed / the 40 matters more than burst.
- **H3:** More burst → more **yards after catch over expected** (`yards_after_catch − expected_yards_after_catch`).

---

## 4. Step-by-step plan

### Phase 0: Setup (≈1 hr, Wed)
- [ ] Confirm team ID, who's on the team, and who owns which phase (suggested split in §6).
- [ ] Create `analysis/` scripts and `report/teamID_report.qmd` (Quarto → PDF).
- [ ] Build one cached file per source so nobody re-reads the 2 GB of tracking:
      `data/derived/wr_combine40.rds`, `wr_game_tracking.rds` (WR rows only, columns `game_id, play_id, nfl_id, time, s, x, y, event`), `wr_routes.rds` (player_play WR route rows + season).

### Phase 1: Build the combine acceleration metric (Wed)
1. Clean each 40 attempt: keep the rising-speed phase, drop tracking glitches (speed jumps or > 12.5 yd/s).
2. Compute the candidate metrics. All are **speed-indexed**, so they don't depend on when the clock started:
   - time from 2 yd/s to 90% of own top speed (current front-runner),
   - time from 2 → 9 yd/s,
   - acceleration–speed line fit (A0, S0) on the rising phase,
   - top speed (the "speed" half).
3. **Selection rule, decided before touching outcomes:** pick the burst metric with the best attempt-to-attempt reliability among those with |r| < 0.4 against the 40. Average the player's attempts. Report the reliability and the Spearman–Brown two-attempt value.
4. Define **Burst** = that metric, flipped so higher is better and put on a 0–100 or z-score scale. Also report **Burst over expected**: residual after regressing on the 40 (how much better a player's start is than his 40 suggests).
5. Figures: speed-vs-time curves for two WRs with the same 40 and different Burst; scatter of Burst vs 40; reliability table including the official 10-yd split.

### Phase 2: Does combine burst show up in games? (Wed night → Thu morning)
1. WR-only game tracking: smooth speed (3-frame mean), compute forward acceleration from the change in speed.
2. Per player: in-situ acceleration–speed profile (A0_game, S0_game). The `shorts` R package has an implementation to cross-check against. Also compute **release burst**: speed 1.0 s after `ball_snap` on route plays, averaged by route type.
3. **Check the game metrics are repeatable first** (odd vs. even games, split-half r). Only interpret metrics that pass.
4. Correlate the combine metrics (Burst, top speed, 40, official 10-yd split) with the game metrics. Expected: top speed ↔ S0_game holds up. The open question is whether Burst ↔ release burst holds up.
- **Cut point:** if Phase 2 isn't done by Thu ~noon, keep the top-speed + release-burst result and move on.

### Phase 3: WR success models (Thu)
1. **Primary outcome: separation over expected (SOE).** Play-level mixed model with `lme4`:
   `separation_at_pass_forward ~ route_group + team_coverage_man_zone + cushion + receiver_alignment + down/distance + (1 | nfl_id)`
   Player SOE = the player's random effect (shrunk toward 0 when routes are few).
2. **Model ladder** (each rung adds one thing; all fit with ML so the likelihood-ratio tests are valid):

   | Model | Player-level predictors (on top of context) | Question |
   |---|---|---|
   | M0 | none | How much do receivers differ after context? (total to explain) |
   | M1 | 40 | What does the status-quo number explain? |
   | M1b | 40 + official 10-yd split | Does the existing combine acceleration number add anything? (baseline Burst must beat) |
   | M2 | Burst | Head to head: Burst vs. the 40 |
   | **M3** | **40 + Burst** | **Main test: does Burst add beyond the 40? (M3 vs M1)** |
   | M4 | M3 × route group (short/breaking vs. vertical) | Burst underneath, speed deep? (H1/H2) |
   | M5 (opt.) | M3 + draft pick | Does Burst survive what teams already knew? |

   Comparisons: likelihood-ratio test and AIC between nested rungs; **share of between-receiver variance explained** (drop in the player random-effect variance vs. M0); **leave-one-receiver-out CV** of player SOE; **bootstrap CIs resampling receivers, not plays** (the effective n for Burst is about 80 receivers, not 38k routes).
   Slide version: 2×2 of fast/slow 40 × high/low Burst, with mean SOE on short vs. deep routes (descriptive, not the test).
3. **Secondary outcomes** (player level, weighted by routes, controlling for draft pick and seasons played): targets per route run, yards per route run, YAC over expected (H3), EPA per target.
4. **Career table** (optional): career offensive snaps and starts ~ 40 + Burst + draft pick + draft year.
5. **Guardrails:** report effect sizes with CIs rather than only p-values; one primary test (H1) and treat the rest as exploratory; note that only drafted WRs who played are in the sample (selection), and that draft pick drives opportunity.

### Phase 4: Case studies (Thu afternoon)
- Pick 2–3 pairs of receivers with similar 40s and very different Burst. For each pair: combine speed curves, in-game release-burst distribution, SOE on short vs. deep routes. This mirrors the hockeyR example the assignment points to (results backed by specific players).

### Phase 5: Report, slides, recording, submission (Thu evening → Fri morning)
- **Thu evening:** write the report around the results that exist. Order: executive summary (≤500 words, no jargon, figures or tables) → background → data → metric construction → validation → outcome models → case studies → limitations and future work. Code chunks inline.
- **Thu evening:** slides. Background 2–4, analysis 2–4, results 2–3, conclusion 1 (future work: break burst from route drills; defender tracking to model separation directly; more draft classes).
- **Fri by 10:00:** record over Zoom (face visible), 8–10 min. Do one full run-through first.
- **Fri by 11:00:** render the final PDF, build the zip, check the file names, upload all three to Box (NetID sign-in required). Don't leave uploading for 11:55.

---

## 5. Report and code layout

```
analysis/
  probes/                    # Dec 2 feasibility checks (keep for the appendix)
  00_build_cache.R
  01_combine_burst.R
  02_game_profiles.R
  03_outcome_models.R
  04_case_studies.R
data/derived/                # small cached .rds files (go in the zip)
report/teamID_report.qmd     # sources the analysis scripts or reads data/derived
slides/
```

**Reproducibility zip (decided: option B):** the raw files are ~2.3 GB. The zip holds `data/derived/` (WR-only rows and only the columns used, compressed `.rds`), all scripts, and the `.qmd`, plus a note that the raw files come from the 2027 Big Data Bowl Kaggle download and `00_build_cache.R` rebuilds the cache from them. Every step from tracking to final models reruns from the zip. *Worth a one-line check with the instructor.*

---

## 6. Suggested split (adjust to team size)

- **Person A:** Phase 1 (combine metric) → Phase 4 case studies.
- **Person B:** Phase 0 cache → Phase 2 (game profiles) → Phase 3 secondary outcomes.
- **Person C / shared:** Phase 3 primary model → report skeleton and executive summary → slides.

Everyone should agree on the Phase 1 metric choice before Phase 3 starts.

---

## 7. Open questions

- Team ID and members?
- Does the instructor want the raw Kaggle data in the zip, or is a derived subset fine?
- Route groups: treat CROSS as short/breaking? (Proposed: yes. SCREEN and WHEEL are dropped or grouped as "other".)

## References to cite
- Morin et al. (2021), in-situ acceleration–speed profile, *J. Biomechanics*, doi:10.1016/j.jbiomech.2021.110524
- Miguens et al. (2024), automated in-situ A–S profiling in rugby, PMC10784250
- `shorts` R package (Jovanović), in-situ model implementation
- NFL Big Data Bowl 2027 overview (operations.nfl.com)

### Scope decision (user, Dec 2): narrow the report
The draft went too broad. The report will prove one sentence: **"Burst is real and different from the 40, but it doesn't help receivers get open."** The in-game measures, production outcomes, top/bottom and quadrant case studies, and most of the combine-vs-game section get cut. The work is handed to teammates. See `HANDOFF.md` for the keep/cut table and the task split.

### Phase 5b: report narrowed (Dec 2), branch `narrow-report`
- The cuts follow `HANDOFF.md`. Main body went from 30 to 13 pages; appendices hold the robustness, bootstrap, CV and production tables and all code not shown in the body (`ref.label` chunks).
- **Code removed:**
  - `03`: in-game cross-fitting (`b3_ingame`), top-speed checks (`b3_topspeed`), ladder rungs M1b/M2/M5, the in-game secondary models, Fig 6.
  - `02`: the confound check (`b2_confound`).
  - `04`: the top/bottom table and the quadrant figure.
  - Their output files are deleted (still in the `full-version` tag).
- **Fig 5** is now combine-only and serves as the main-result figure.
- **H2** is now addressed explicitly: the 40 beats burst on deep routes, but the 40's CI just includes 0, so H2 is only weakly supported.
- **Verified:** every kept result is identical to the full version (max abs diff 0 across 13 result files), with the same samples (29,725 routes / 84 WRs; ladder 25,412 / 74). The 10-yd split filter was dropped from the ladder sample after confirming all 74 WRs have one.
