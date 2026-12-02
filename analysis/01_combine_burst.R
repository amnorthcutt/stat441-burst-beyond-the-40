# 01_combine_burst.R
# Phase 1: build candidate acceleration ("burst") metrics from tracked combine 40s,
# score them on repeatability, and pick one by a rule fixed BEFORE looking at outcomes.
#
# Input : data/derived/wr_combine40.rds, data/derived/wr_players.rds  (from 00_build_cache.R)
# Output: data/derived/burst_attempts.rds   one row per player x attempt, all candidates
#         data/derived/burst_players.rds    one row per player: chosen Burst + 40 + top speed
#         data/derived/burst_candidates.rds candidate scorecard (reliability etc.)
# Run from the project root:  Rscript analysis/01_combine_burst.R
#
# Why speed-indexed metrics: each tracked 40 starts after the player is already moving
# (first-frame speed ~0.5 yd/s) and the true start moment is not recorded, so any
# "time from the start" carries start-detection noise. Measuring acceleration at a
# given speed, or the time to go from one speed to another, has no clock origin.

## ---- b1_load ----
suppressMessages(library(data.table))

c40 <- readRDS("data/derived/wr_combine40.rds")
wr  <- readRDS("data/derived/wr_players.rds")

c40[, t := as.numeric(time - min(time), units = "secs"), by = .(nfl_id, attempt)]
c40[, dist := cumsum(c(0, sqrt(diff(x)^2 + diff(y)^2))), by = .(nfl_id, attempt)]

## ---- b1_metrics ----
# Interpolate the time (or distance) at which a monotone-rising speed first reaches v.
cross <- function(speed, other, v) {
  sp <- cummax(speed)                      # rising envelope: ignores tiny dips
  j <- which(sp >= v)[1]
  if (is.na(j) || j < 2 || sp[j] == sp[j - 1]) return(NA_real_)
  other[j - 1] + (v - sp[j - 1]) / (sp[j] - sp[j - 1]) * (other[j] - other[j - 1])
}

attempt_metrics <- function(d) {
  vmax  <- max(d$s)
  ipk   <- which.max(d$a[d$t <= 1.5])      # peak acceleration happens in the first ~1 s
  rise  <- d[seq(ipk, which.max(d$s))]     # past the peak: acceleration falls as speed rises
  # acceleration at fixed speeds (interpolated on the falling-acceleration branch)
  a_at <- function(v) if (v < min(rise$s) || v > max(rise$s)) NA_real_ else
    approx(rise$s, rise$a, v, ties = mean)$y
  # linear acceleration-speed profile on the clean part of the rising branch
  fit_rows <- rise[s >= 4 & s <= 0.9 * vmax]
  AS <- if (nrow(fit_rows) >= 5) coef(lm(a ~ s, fit_rows)) else c(NA_real_, NA_real_)
  tc <- function(v) cross(d$s, d$t, v)
  dc <- function(v) cross(d$s, d$dist, v)
  t40 <- if (max(d$dist) >= 40) approx(d$dist, d$t, 40, ties = mean)$y else NA_real_
  data.table(
    vmax = vmax, peak_a = max(d$a[d$t <= 1.5]),
    a_at4 = a_at(4), a_at5 = a_at(5), a_at6 = a_at(6), a_at7 = a_at(7), a_at8 = a_at(8), a_at9 = a_at(9),
    A0_AS = AS[1], S0_AS = -AS[1] / AS[2],
    t_2_6 = tc(6) - tc(2), t_4_8 = tc(8) - tc(4), t_2_9 = tc(9) - tc(2),
    t_2_90pct = tc(0.9 * vmax) - tc(2),
    d_to_6 = dc(6), d_to_8 = dc(8), d_to_9 = dc(9),
    t40_clip = t40, lost_clip = t40 - 40 / vmax
  )
}

att <- c40[, attempt_metrics(.SD), by = .(nfl_id, attempt)]

## ---- b1_repeat ----
# Repeatability: correlation between a player's first two tracked attempts
cands <- setdiff(names(att), c("nfl_id", "attempt"))
two <- att[order(nfl_id, attempt)][, k := seq_len(.N), by = nfl_id][k <= 2]
player_mean <- att[, lapply(.SD, mean, na.rm = TRUE), by = nfl_id, .SDcols = cands] |>
  merge(wr[, .(nfl_id, display_name, forty, ten_yd_split, combine_weight, draft_overall_pick)],
        by = "nfl_id")

score <- rbindlist(lapply(cands, function(v) {
  w <- dcast(two[, .(nfl_id, k, val = get(v))], nfl_id ~ k, value.var = "val")
  w <- w[complete.cases(w)]
  r1 <- cor(w[["1"]], w[["2"]])
  data.table(metric = v, n_pairs = nrow(w),
             r_attempts = r1,
             rel_mean2 = 2 * r1 / (1 + r1),             # Spearman-Brown for the 2-attempt mean
             r_forty   = cor(player_mean[[v]], player_mean$forty, use = "complete.obs"),
             r_vmax    = cor(player_mean[[v]], player_mean$vmax,  use = "complete.obs"),
             r_10split = cor(player_mean[[v]], player_mean$ten_yd_split, use = "complete.obs"),
             r_weight  = cor(player_mean[[v]], player_mean$combine_weight, use = "complete.obs"),
             between_sd = sd(player_mean[[v]], na.rm = TRUE))
}))
score[, burst_eligible := !metric %in% c("vmax", "t40_clip", "S0_AS") & abs(r_forty) < 0.4]
setorder(score, -burst_eligible, -r_attempts)
print(score, digits = 2)

saveRDS(att, "data/derived/burst_attempts.rds")
saveRDS(score, "data/derived/burst_candidates.rds")

## ---- b1_choose ----
# =============================================================================
# Choose the burst metric. Rule fixed before any outcome data is opened:
#   1. not a top-speed measure, and |r| with the official 40 < 0.4 (must add new info)
#   2. defined for >= 90% of attempts (a_at4 fails: the acceleration peak often
#      comes after 4 yd/s, so it is missing for 36% of attempts)
#   3. highest attempt-to-attempt correlation among what remains
# =============================================================================
coverage <- sapply(cands, function(v) mean(!is.na(att[[v]])))
score[, coverage := coverage[metric]]
score[, chosen := FALSE]
score[burst_eligible & coverage >= 0.9, chosen := r_attempts == max(r_attempts)]
chosen <- score[chosen == TRUE, metric]
cat("\nChosen burst metric:", chosen, "\n")
saveRDS(score, "data/derived/burst_candidates.rds")

## ---- b1_players ----
# Player table: Burst, top speed, official 40
# time_to_top_gear: seconds from 2 yd/s to 90% of own top speed (lower = quicker)
# burst_score     : the same thing as a z-score, flipped so higher = better burst
# tau             : sprint-model time constant it implies (v(t) = vmax(1 - e^(-t/tau)))
att[, time_to_top_gear := get(chosen)]
att[, tau := time_to_top_gear / log((1 - 2 / vmax) / 0.1)]
bp <- att[, .(n_attempts = .N,
              time_to_top_gear = mean(time_to_top_gear),
              tau = mean(tau),
              top_speed = mean(vmax),            # yd/s, tracked
              top_speed_mph = mean(vmax) * 3600 / 1760),
          by = nfl_id] |>
  merge(wr[, .(nfl_id, display_name, draft_year, forty, ten_yd_split, combine_height,
               combine_weight, draft_round, draft_overall_pick)], by = "nfl_id")
bp[, burst_score := -(time_to_top_gear - mean(time_to_top_gear)) / sd(time_to_top_gear)]
# Brian Thomas (one attempt) sits ~4 SD out on this and on every whole-curve variant we
# tried (see analysis/probes/04_probe_robust_burst.R), so it looks real, not a threshold
# artifact. Models use a version capped at +/-3 SD so one attempt can't drive a result;
# sensitivity checks drop single-attempt players.
bp[, burst_score_w := pmin(pmax(burst_score, -3), 3)]
bp[, forty_z     := (forty - mean(forty, na.rm = TRUE)) / sd(forty, na.rm = TRUE)]
saveRDS(bp, "data/derived/burst_players.rds")
fwrite(bp[order(-burst_score)], "data/derived/burst_players.csv")

## ---- b1_decomp ----
# External check: does Burst explain part of the official 40?
# Sprint model: 40 time ~ 40 / top speed + tau. If Burst is real, it should explain
# official 40 times (timed independently of tracking) beyond top speed.
m_speed <- lm(forty ~ I(40 / top_speed), bp)
m_both  <- lm(forty ~ I(40 / top_speed) + time_to_top_gear, bp)
decomp <- data.table(
  model = c("Top speed only", "Top speed + time to top gear"),
  r2    = c(summary(m_speed)$r.squared, summary(m_both)$r.squared),
  n     = c(nobs(m_speed), nobs(m_both)))
print(decomp, digits = 3)
print(anova(m_speed, m_both))
fwrite(decomp, "data/derived/forty_decomposition.csv")

## ---- b1_figs ----
# =============================================================================
# Figures (static, for the report and slides)
# =============================================================================
suppressMessages(library(ggplot2))
dir.create("plots/phase1", recursive = TRUE, showWarnings = FALSE)
col_a <- "#257de0"; col_b <- "#f47230"; col_ctx <- "grey65"
theme_set(theme_minimal(base_size = 12) +
            theme(panel.grid.minor = element_blank(),
                  panel.grid.major = element_line(color = "grey92"),
                  plot.title.position = "plot"))

# Case-study pair: near-identical 40 (within 0.02 s), largest Burst gap, both with
# a real NFL sample (>= 200 routes), and two tracked attempts each. Uses route COUNTS
# only, not outcomes.
routes <- readRDS("data/derived/wr_routes.rds")[, .(routes = .N), by = nfl_id]
pool <- merge(bp[!is.na(forty) & n_attempts >= 2], routes, by = "nfl_id")[routes >= 200]
pairs <- CJ(i = pool$nfl_id, j = pool$nfl_id)[i < j]
pairs <- merge(pairs, pool[, .(i = nfl_id, fi = forty, bi = time_to_top_gear)], by = "i")
pairs <- merge(pairs, pool[, .(j = nfl_id, fj = forty, bj = time_to_top_gear)], by = "j")
pairs <- pairs[abs(fi - fj) <= 0.02][order(-abs(bi - bj))]
pair_ids <- unlist(pairs[1, .(i, j)])
pair <- bp[nfl_id %in% pair_ids][order(time_to_top_gear)]
pair[, label := sprintf("%s (40: %.2f s)", display_name, forty)]
cat("\nCase-study pair:\n"); print(pair[, .(display_name, forty, time_to_top_gear, top_speed_mph, burst_score)])
fwrite(pairs[1:10], "data/derived/case_pairs_top10.csv")

# Fig 1: speed curves for the pair, aligned at the moment they pass 2 yd/s
cur <- c40[nfl_id %in% pair_ids]
cur[, t2 := t - cross(s, t, 2), by = .(nfl_id, attempt)]
cur <- merge(cur, pair[, .(nfl_id, label)], by = "nfl_id")
mk <- att[nfl_id %in% pair_ids, .(nfl_id, attempt, ttg = time_to_top_gear, v90 = 0.9 * vmax)] |>
  merge(pair[, .(nfl_id, label)], by = "nfl_id")
pal <- setNames(c(col_a, col_b), pair$label)
f1 <- ggplot(cur[t2 >= -0.3], aes(t2, s, color = label, group = interaction(nfl_id, attempt))) +
  geom_line(linewidth = 0.9) +
  geom_point(data = mk, aes(ttg, v90), size = 3, shape = 21, fill = "white", stroke = 1.4) +
  scale_color_manual(values = pal, name = NULL) +
  labs(title = "Same 40 time, different way of getting there",
       subtitle = "Combine 40 speed curves (each attempt), aligned at 2 yd/s. Circles: 90% of own top speed",
       x = "Seconds after passing 2 yd/s", y = "Speed (yd/s)") +
  theme(legend.position = "top", legend.justification = "left")
ggsave("plots/phase1/fig1_pair_speed_curves.png", f1, width = 8, height = 5, dpi = 200, bg = "white")

# Fig 2: Burst vs the 40 for every WR
lab <- unique(rbind(bp[order(time_to_top_gear)][1:3], bp[order(-time_to_top_gear)][1:3],
                    pair[, -"label"]))
r_bf <- cor(bp$forty, bp$time_to_top_gear, use = "complete.obs")
f2 <- ggplot(bp[!is.na(forty)], aes(forty, time_to_top_gear)) +
  geom_point(color = col_ctx, size = 2.4) +
  geom_point(data = pair, aes(color = label), size = 3.4) +
  geom_text(data = lab[!is.na(forty)], aes(label = display_name), size = 3, vjust = -0.9, color = "grey20") +
  scale_color_manual(values = pal, name = NULL) +
  scale_y_reverse() +
  labs(title = "Burst is a different trait from the 40",
       subtitle = sprintf("Each dot is a WR (2023-25 drafts). Correlation r = %.2f. Up = quicker to top gear", r_bf),
       x = "Official 40-yard dash (s)", y = "Time to top gear (s, from 2 yd/s to 90% of top speed)") +
  theme(legend.position = "none")
ggsave("plots/phase1/fig2_burst_vs_forty.png", f2, width = 8, height = 5.5, dpi = 200, bg = "white")

# Fig 3: repeatability scorecard of every candidate
sc <- copy(score)
sc[, group := fifelse(chosen, "Chosen burst metric",
              fifelse(burst_eligible, "Burst candidates", "Top-speed measures (overlap the 40)"))]
nice <- c(vmax = "Top speed", S0_AS = "Top speed from accel-speed line",
          a_at4 = "Accel at 4 yd/s (missing for 36%)", a_at5 = "Accel at 5 yd/s", a_at6 = "Accel at 6 yd/s",
          a_at7 = "Accel at 7 yd/s", a_at8 = "Accel at 8 yd/s", a_at9 = "Accel at 9 yd/s",
          d_to_6 = "Distance to reach 6 yd/s", d_to_8 = "Distance to reach 8 yd/s", d_to_9 = "Distance to reach 9 yd/s",
          t_2_6 = "Time 2 to 6 yd/s", t_4_8 = "Time 4 to 8 yd/s", t_2_9 = "Time 2 to 9 yd/s",
          t_2_90pct = "Time to top gear (2 yd/s to 90% top speed)",
          A0_AS = "Max accel from accel-speed line", peak_a = "Peak acceleration",
          t40_clip = "Tracked 40 time (from clip start)", lost_clip = "Time lost vs. top speed (from clip start)")
sc[, label := factor(nice[metric], levels = nice[sc[order(r_attempts), metric]])]
f3 <- ggplot(sc, aes(r_attempts, label, color = group)) +
  geom_vline(xintercept = 0, color = "grey70") +
  geom_segment(aes(x = 0, xend = r_attempts, yend = label), linewidth = 0.6) +
  geom_point(size = 3) +
  scale_color_manual(values = c("Chosen burst metric" = col_b, "Burst candidates" = col_a,
                                "Top-speed measures (overlap the 40)" = col_ctx), name = NULL) +
  labs(title = "Which acceleration measures repeat from one 40 attempt to the next?",
       subtitle = "Correlation between a player's two tracked attempts (82 WRs)",
       x = "Attempt-to-attempt correlation", y = NULL) +
  guides(color = guide_legend(nrow = 1)) + theme(legend.location = "plot") +
  theme(legend.position = "top", legend.justification = "left")
ggsave("plots/phase1/fig3_reliability_scorecard.png", f3, width = 8, height = 6, dpi = 200, bg = "white")
cat("\nFigures written to plots/phase1/\n")
