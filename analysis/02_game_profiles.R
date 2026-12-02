# 02_game_profiles.R
# Phase 2: does combine Burst show up in games?
# Builds in-game speed/acceleration measures per receiver, checks they repeat
# (odd vs. even games), and compares them with the combine measures.
#
# Input : data/derived/wr_game_tracking.rds, wr_routes.rds, burst_players.rds
# Output: data/derived/game_profiles.rds     one row per WR, all game measures
#         data/derived/game_reliability.csv  split-half reliability of each measure
#         data/derived/combine_vs_game.csv   correlations combine <-> game
#         plots/phase2/*.png
# Run from the project root:  Rscript analysis/02_game_profiles.R
#
# Game measures
#  * In-situ acceleration-speed profile (Morin et al. 2021, J Biomech 110524):
#    bin frames by speed, keep the two highest forward accelerations per bin (the
#    player's hardest efforts at that speed), fit a straight line a = A0 - (A0/S0) v,
#    drop points outside the 95% prediction band, refit.
#      A0_game  = max acceleration (intercept), S0_game = top speed (x-intercept),
#      tau_game = S0/A0, the in-game sprint time constant, i.e. the game analog of
#      combine "time to top gear".
#  * Game top speed: 95th percentile of per-play max speed (robust to glitches).
#  * Release burst: speed 1.0 s after the snap on routes that start from a standstill,
#    minus the league average for that route type (so route mix doesn't count),
#    averaged per player.

## ---- b2_load ----
suppressMessages(library(data.table))

g      <- readRDS("data/derived/wr_game_tracking.rds")
routes <- readRDS("data/derived/wr_routes.rds")
bp     <- readRDS("data/derived/burst_players.rds")

# Forward acceleration from the change in speed
# (the provided `a` is total acceleration magnitude and never negative)
setorder(g, nfl_id, game_id, play_id, t)
g[, a_fwd := (shift(s, -1) - shift(s, 1)) / (shift(t, -1) - shift(t, 1)),
  by = .(game_id, play_id, nfl_id)]

# Odd/even game halves for split-half reliability
gh <- unique(g[, .(nfl_id, game_id)])[order(nfl_id, game_id)]
gh[, half := ifelse(seq_len(.N) %% 2 == 1, "A", "B"), by = nfl_id]
g <- merge(g, gh, by = c("nfl_id", "game_id"))

## ---- b2_insitu ----
# In-situ acceleration-speed profile
insitu <- function(s, a, bin_w = 0.2, min_bin_n = 20, v_lo = 3) {
  d <- data.table(s = s, a = a)[!is.na(a) & s >= v_lo]
  if (nrow(d) < 1000) return(list(A0 = NA_real_, S0 = NA_real_, r2 = NA_real_, n_frames = nrow(d)))
  d[, bin := floor(s / bin_w) * bin_w]
  pk <- d[, if (.N >= min_bin_n) .(a = sort(a, decreasing = TRUE)[1:2]), by = bin]
  if (nrow(pk) < 10) return(list(A0 = NA_real_, S0 = NA_real_, r2 = NA_real_, n_frames = nrow(d)))
  f  <- lm(a ~ bin, pk)
  pi <- suppressWarnings(predict(f, pk, interval = "prediction", level = 0.95))
  f  <- lm(a ~ bin, pk[a >= pi[, "lwr"] & a <= pi[, "upr"]])
  A0 <- unname(coef(f)[1]); S0 <- unname(-A0 / coef(f)[2])
  list(A0 = A0, S0 = S0, r2 = summary(f)$r.squared, n_frames = nrow(d))
}
prof_all  <- g[, insitu(s, a_fwd), by = nfl_id]
prof_half <- g[, insitu(s, a_fwd), by = .(nfl_id, half)]
for (p in list(prof_all, prof_half)) p[, tau := S0 / A0]

## ---- b2_top_release ----
# Game top speed
play_max <- g[, .(vmax_play = max(s)), by = .(nfl_id, game_id, play_id, half)]
top_all  <- play_max[, .(top_speed_game = quantile(vmax_play, 0.95), n_plays = .N), by = nfl_id]
top_half <- play_max[, .(top_speed_game = quantile(vmax_play, 0.95)), by = .(nfl_id, half)]

# Release burst
snap <- g[event == "ball_snap", .(t_snap = t[1]), by = .(game_id, play_id, nfl_id)]
rel  <- merge(g[, .(game_id, play_id, nfl_id, half, t, s)], snap, by = c("game_id", "play_id", "nfl_id"))
rel[, dt := round(t - t_snap, 1)]
rel  <- dcast(rel[dt %in% c(0, 0.5, 1.0, 1.5)], game_id + play_id + nfl_id + half ~ dt, value.var = "s")
setnames(rel, c("0", "0.5", "1", "1.5"), c("s_snap", "s_05", "s_10", "s_15"))
rel  <- merge(rel, routes[, .(game_id, play_id, nfl_id, route_ran)], by = c("game_id", "play_id", "nfl_id"))
rel  <- rel[s_snap < 1 & !is.na(s_10) & !route_ran %in% c("SCREEN", "WHEEL", "ANGLE")]
rel[, `:=`(rel_10 = s_10 - mean(s_10), rel_15 = s_15 - mean(s_15, na.rm = TRUE)), by = route_ran]
rb_all  <- rel[, .(release_10 = mean(rel_10), release_15 = mean(rel_15, na.rm = TRUE), n_release = .N), by = nfl_id]
rb_half <- rel[, .(release_10 = mean(rel_10), release_15 = mean(rel_15, na.rm = TRUE)), by = .(nfl_id, half)]

## ---- b2_assemble ----
# Assemble
gp <- Reduce(function(a, b) merge(a, b, by = "nfl_id", all = TRUE),
             list(prof_all[, .(nfl_id, A0_game = A0, S0_game = S0, tau_game = tau, profile_r2 = r2, n_frames)],
                  top_all, rb_all))
# Minimum samples so a player's numbers mean something
gp[, ok_profile := n_frames >= 2000 & profile_r2 >= 0.8]
gp[, ok_release := n_release >= 30]
saveRDS(gp, "data/derived/game_profiles.rds")
cat("WRs with game profile:", sum(gp$ok_profile, na.rm = TRUE),
    " | with release burst:", sum(gp$ok_release, na.rm = TRUE), "\n")
print(summary(gp[ok_profile == TRUE, .(A0_game, S0_game, tau_game, profile_r2, top_speed_game)]))

## ---- b2_reliability ----
# Split-half reliability (odd vs. even games)
halves <- Reduce(function(a, b) merge(a, b, by = c("nfl_id", "half"), all = TRUE),
                 list(prof_half[, .(nfl_id, half, A0_game = A0, S0_game = S0, tau_game = tau, r2, n_frames)],
                      top_half, rb_half))
keep_ids <- gp[ok_profile == TRUE & ok_release == TRUE, nfl_id]
halves <- halves[nfl_id %in% keep_ids]
saveRDS(halves, "data/derived/game_profiles_halves.rds")   # used for cross-fitting in Phase 3
saveRDS(gh, "data/derived/game_halves_key.rds")            # which half each player-game is in
game_vars <- c("A0_game", "S0_game", "tau_game", "top_speed_game", "release_10", "release_15")
relia <- rbindlist(lapply(game_vars, function(v) {
  w <- dcast(halves[, .(nfl_id, half, val = get(v))], nfl_id ~ half, value.var = "val")
  w <- w[complete.cases(w)]
  r <- cor(w$A, w$B)
  data.table(measure = v, n = nrow(w), r_half = r, rel_full = 2 * r / (1 + r))  # Spearman-Brown
}))
print(relia, digits = 2)
fwrite(relia, "data/derived/game_reliability.csv")

## ---- b2_compare ----
# Combine vs. game
cg <- merge(bp, gp[ok_profile == TRUE], by = "nfl_id")
combine_vars <- c("forty", "top_speed", "time_to_top_gear", "ten_yd_split")
rel_combine <- c(forty = NA, top_speed = 0.94, time_to_top_gear = 0.67, ten_yd_split = NA)  # from Phase 1
cmp <- CJ(combine = combine_vars, game = game_vars, sorted = FALSE)
cmp[, c("r", "n", "lo", "hi") := {
  out <- lapply(seq_len(.N), function(i) {
    x <- cg[[combine[i]]]; y <- cg[[game[i]]]; ok <- complete.cases(x, y)
    ct <- cor.test(x[ok], y[ok])
    list(unname(ct$estimate), sum(ok), ct$conf.int[1], ct$conf.int[2])
  })
  lapply(1:4, function(j) sapply(out, `[[`, j))
}]
cmp <- merge(cmp, relia[, .(game = measure, rel_game = rel_full)], by = "game")
cmp[, rel_comb := rel_combine[combine]]
# Correlation corrected for measurement noise in both measures (only where both
# reliabilities are known); an upper-bound style indication, not a test
cmp[, r_corrected := r / sqrt(rel_comb * pmax(rel_game, 0.05))]
setorder(cmp, combine, game)
print(cmp, digits = 2)
fwrite(cmp, "data/derived/combine_vs_game.csv")

## ---- b2_confound ----
# Confounding check: sample size and role
# Max-effort measures grow with the number of frames (more chances to hit a high
# value), and game top speed reflects how often a WR runs deep. Re-test Burst ->
# game measures holding frames, deep-route share and weight fixed.
mix <- routes[, .(share_deep = mean(route_ran %in% c("GO", "POST", "CORNER"))), by = nfl_id]
cg  <- merge(cg, mix, by = "nfl_id")
cg[, log_frames := log(n_frames)]
cat("\nGame measures vs. sample size and role:\n")
print(round(cor(cg[, .(A0_game, tau_game, S0_game, top_speed_game, release_10)],
                cg[, .(log_frames, share_deep, combine_weight)], use = "pairwise"), 2))
adj <- rbindlist(lapply(c("A0_game", "tau_game", "S0_game", "top_speed_game", "release_10"), function(v)
  rbindlist(lapply(c("time_to_top_gear", "top_speed"), function(x) {
    f <- lm(reformulate(c(x, "log_frames", "share_deep", "combine_weight"), v), cg)
    data.table(game = v, combine = x, t_adjusted = summary(f)$coef[x, "t value"],
               p_adjusted = summary(f)$coef[x, "Pr(>|t|)"])
  }))))
print(adj, digits = 2)
fwrite(adj, "data/derived/combine_vs_game_adjusted.csv")

## ---- b2_figs ----
# =============================================================================
# Figures
# =============================================================================
suppressMessages(library(ggplot2))
dir.create("plots/phase2", recursive = TRUE, showWarnings = FALSE)
col_a <- "#257de0"; col_ctx <- "grey60"
theme_set(theme_minimal(base_size = 11) +
            theme(panel.grid.minor = element_blank(), panel.grid.major = element_line(color = "grey92"),
                  plot.title.position = "plot", strip.text = element_text(hjust = 0, size = 10)))
rlab <- function(x, y) { ct <- cor.test(cg[[x]], cg[[y]])
  sprintf("r = %.2f (95%% CI %.2f to %.2f)", ct$estimate, ct$conf.int[1], ct$conf.int[2]) }
spec <- data.table(
  x = c("top_speed", "time_to_top_gear", "time_to_top_gear"),
  y = c("top_speed_game", "tau_game", "release_10"),
  panel = c("A. Top speed carries over\nx: combine top speed (yd/s)\ny: game top speed (yd/s)",
            "B. Burst does not\nx: combine time to top gear (s)\ny: game time constant (s)",
            "C. ...including off the line\nx: combine time to top gear (s)\ny: release speed at 1 s, vs. route avg"))
spec[, panel := paste0(panel, "\n", mapply(rlab, x, y))]
long <- rbindlist(lapply(seq_len(nrow(spec)), function(i)
  cg[, .(xv = get(spec$x[i]), yv = get(spec$y[i]), panel = spec$panel[i])]))
long[, panel := factor(panel, levels = spec$panel)]
f4 <- ggplot(long, aes(xv, yv)) +
  geom_smooth(method = "lm", formula = y ~ x, se = TRUE, color = col_a, fill = col_a, alpha = 0.12, linewidth = 0.8) +
  geom_point(color = col_ctx, size = 2) +
  facet_wrap(~ panel, scales = "free") +
  labs(title = "Do combine sprint traits show up in NFL games?",
       subtitle = sprintf("Each dot is a WR with enough game tracking (n = %d, 2023-25). Game measures repeat well between odd and even games (r = 0.76-0.92).", nrow(cg)),
       x = NULL, y = NULL)
ggsave("plots/phase2/fig4_combine_vs_game.png", f4, width = 14, height = 5, dpi = 200, bg = "white")
cat("\nFigures written to plots/phase2/\n")
