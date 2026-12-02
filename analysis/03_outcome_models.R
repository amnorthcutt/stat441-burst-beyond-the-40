# 03_outcome_models.R
# Phase 3: does Burst (combine) or in-game acceleration explain WR success?
#
# Primary outcome: separation over expected (SOE). Play-level mixed model of
#   separation_at_pass_forward ~ context + (1 | player)
# with the player-level predictors added rung by rung (the "model ladder").
# Primary test (fixed in advance, H1): combine Burst -> separation on short/breaking
# routes, beyond the 40 (M4 vs. M3 and the Burst slope within short routes).
#
# Secondary (labeled as NOT pre-draft): in-game acceleration measures, cross-fitted:
# a play in a player's odd games gets his game measures from his even games and
# vice versa, so a play never helps measure the predictor it is tested against.
#
# Input : data/derived/{wr_routes, wr_game_tracking, burst_players, game_profiles,
#                       game_profiles_halves, game_halves_key}.rds
# Output: data/derived/phase3_*.csv, data/derived/player_soe.rds, plots/phase3/*.png
# Run from the project root:  Rscript analysis/03_outcome_models.R

## ---- b3_load ----
suppressMessages({library(data.table); library(lme4); library(splines)})
set.seed(441)

routes <- readRDS("data/derived/wr_routes.rds")
g      <- readRDS("data/derived/wr_game_tracking.rds")
bp     <- readRDS("data/derived/burst_players.rds")
gp     <- readRDS("data/derived/game_profiles.rds")
halves <- readRDS("data/derived/game_profiles_halves.rds")
ghkey  <- readRDS("data/derived/game_halves_key.rds")

## ---- b3_data ----
# =============================================================================
# 1. Play-level data
# =============================================================================
# Time from snap to throw, from the tracking events (not in player_play)
ev  <- g[event %in% c("ball_snap", "pass_forward"), .(t = t[1]), by = .(game_id, play_id, nfl_id, event)]
ttt <- dcast(ev, game_id + play_id + nfl_id ~ event, value.var = "t")[
  , .(game_id, play_id, nfl_id, time_to_throw = pass_forward - ball_snap)]

short_routes <- c("SLANT", "HITCH", "IN", "OUT", "FLAT", "CROSS")
deep_routes  <- c("GO", "POST", "CORNER")

d <- merge(routes, ttt, by = c("game_id", "play_id", "nfl_id"))
d <- d[season_type != "PRE" &                       # starters' effort, real game plans
       route_ran %in% c(short_routes, deep_routes) & # screens/wheels/angles: separation means something else
       !is.na(separation_at_pass_forward) & !is.na(cushion) &
       between(time_to_throw, 1, 8)]
d[, route_group := factor(fifelse(route_ran %in% short_routes, "short", "deep"), levels = c("short", "deep"))]
d[, align := fifelse(lined_up_position %in% c("WR", "SLOT_WR"), lined_up_position, "OTHER")]
d[, coverage := fifelse(is.na(team_coverage_man_zone), "UNKNOWN", team_coverage_man_zone)]
d[, `:=`(down = factor(down), log_ytg = log(pmax(yards_to_go, 1)), season = factor(season),
         route_ran = factor(route_ran), nfl_id_f = factor(nfl_id))]
d <- merge(d, ghkey, by = c("nfl_id", "game_id"))
cat("Play-level rows:", nrow(d), " WRs:", uniqueN(d$nfl_id), "\n")

ctx <- "separation_at_pass_forward ~ route_ran + ns(time_to_throw, 4) + cushion + coverage + align + down + log_ytg + season"

## ---- b3_predictors ----
# =============================================================================
# 2. Player-level predictors (z-scores across the receivers in the model)
# =============================================================================
pl <- bp[, .(nfl_id, display_name, n_attempts, forty, ten_yd_split, time_to_top_gear,
             burst_raw = burst_score, burst = burst_score_w, draft_overall_pick)]
# 24 of 94 WRs went undrafted: give them pick 260 (just past the last pick) plus a flag,
# rather than dropping them
pl[, undrafted := as.integer(is.na(draft_overall_pick))]
pl[, pick_filled := fifelse(is.na(draft_overall_pick), 260, draft_overall_pick)]
z <- function(x) (x - mean(x, na.rm = TRUE)) / sd(x, na.rm = TRUE)

## ---- b3_soe_rel ----
# =============================================================================
# 3. Is SOE itself a stable receiver trait? (split-half, odd vs. even games)
# =============================================================================
# Context-only model on all receivers: its random effects are each receiver's SOE
m_all <- lmer(as.formula(paste(ctx, "+ (1 | nfl_id_f)")), data = d, REML = TRUE)
d[, pid_half := factor(paste(nfl_id, half))]
m_half <- lmer(as.formula(paste(ctx, "+ (1 | pid_half)")), data = d, REML = TRUE)
reh <- data.table(pid = rownames(ranef(m_half)$pid_half), soe = ranef(m_half)$pid_half[, 1])
reh[, c("nfl_id", "half") := tstrsplit(pid, " ")]
wh <- dcast(reh, nfl_id ~ half, value.var = "soe")[complete.cases(A, B)]
r_soe <- cor(wh$A, wh$B)
# also: raw mean residual separation per half (no shrinkage), for players with >= 100 plays per half
d[, resid_ctx := residuals(lm(as.formula(ctx), d))]
rr <- d[, .(res = mean(resid_ctx), n = .N), by = .(nfl_id, half)][n >= 100]
wr2 <- dcast(rr, nfl_id ~ half, value.var = "res")[complete.cases(A, B)]
soe_rel <- data.table(measure = c("SOE (shrunk random effect)", "Mean context residual (>=100 plays/half)"),
                      n = c(nrow(wh), nrow(wr2)), r_half = c(r_soe, cor(wr2$A, wr2$B)))
soe_rel[, rel_full := 2 * r_half / (1 + r_half)]
cat("\n== Split-half reliability of separation over expected ==\n"); print(soe_rel, digits = 2)
re_test <- anova(lmer(as.formula(paste(ctx, "+ (1 | nfl_id_f)")), data = d, REML = FALSE), lm(as.formula(ctx), d))
cat("LRT: is there any receiver-level variation at all? chisq =", round(re_test$Chisq[2], 1), " p =", signif(re_test$`Pr(>Chisq)`[2], 2), "\n")
vc_all <- as.data.frame(VarCorr(m_all))
cat(sprintf("Receiver SD %.2f yd vs. play-to-play SD %.2f yd (receivers = %.1f%% of unexplained variance)\n",
            sqrt(vc_all$vcov[1]), sqrt(vc_all$vcov[2]), 100 * vc_all$vcov[1] / sum(vc_all$vcov)))
fwrite(soe_rel, "data/derived/phase3_soe_reliability.csv")

## ---- b3_ladder ----
# =============================================================================
# 4. Combine model ladder (primary)
# =============================================================================
lad <- merge(d, pl, by = "nfl_id")[!is.na(forty) & !is.na(ten_yd_split) & !is.na(burst)]
pz  <- unique(lad[, .(nfl_id, forty, ten_yd_split, burst, pick_filled)])
pz[, `:=`(forty_z = z(forty), ten_z = z(ten_yd_split), burst_z = z(burst),
          pick_z = z(log(pick_filled)))]
lad <- merge(lad, pz[, .(nfl_id, forty_z, ten_z, burst_z, pick_z)], by = "nfl_id")
cat("Ladder sample: rows", nrow(lad), " WRs", uniqueN(lad$nfl_id), "\n")

fit <- function(rhs, data = lad) lmer(as.formula(paste(ctx, rhs, "+ (1 | nfl_id_f)")), data = data, REML = FALSE)
ladder <- list(
  M0  = fit(""),
  M1  = fit("+ forty_z"),
  M1b = fit("+ forty_z + ten_z"),
  M2  = fit("+ burst_z"),
  M3  = fit("+ forty_z + burst_z"),
  M4  = fit("+ route_group:(forty_z + burst_z)"),       # separate slopes for short and deep
  M5  = fit("+ forty_z + burst_z + pick_z + undrafted"))
v0 <- as.data.frame(VarCorr(ladder$M0))$vcov[1]
lad_tab <- rbindlist(lapply(names(ladder), function(m) {
  f <- ladder[[m]]; vc <- as.data.frame(VarCorr(f))
  data.table(model = m, logLik = as.numeric(logLik(f)), df = attr(logLik(f), "df"), AIC = AIC(f),
             player_sd = sqrt(vc$vcov[1]), share_player_var_explained = 1 - vc$vcov[1] / v0)
}))
lrt <- function(a, b) { x <- anova(ladder[[a]], ladder[[b]]); data.table(comparison = paste(b, "vs", a),
  chisq = x$Chisq[2], df = x$Df[2], p = x$`Pr(>Chisq)`[2]) }
lrt_tab <- rbindlist(list(lrt("M0", "M1"), lrt("M1", "M1b"), lrt("M0", "M2"), lrt("M1", "M3"),
                          lrt("M3", "M4"), lrt("M3", "M5")))
cat("\n== Model ladder (separation, yards) ==\n"); print(lad_tab, digits = 3); print(lrt_tab, digits = 3)

coefs <- function(f, terms) { s <- summary(f)$coefficients; s <- s[rownames(s) %in% terms, , drop = FALSE]
  data.table(term = rownames(s), est = s[, 1], se = s[, 2], lo = s[, 1] - 1.96 * s[, 2], hi = s[, 1] + 1.96 * s[, 2]) }
coef_tab <- rbind(
  cbind(model = "M3", coefs(ladder$M3, c("forty_z", "burst_z"))),
  cbind(model = "M4", coefs(ladder$M4, grep(":", rownames(summary(ladder$M4)$coefficients), value = TRUE))),
  cbind(model = "M5", coefs(ladder$M5, c("forty_z", "burst_z", "pick_z", "undrafted"))))
cat("\n== Effects per 1 SD (yards of separation) ==\n"); print(coef_tab, digits = 2)
fwrite(lad_tab, "data/derived/phase3_ladder.csv"); fwrite(lrt_tab, "data/derived/phase3_lrt.csv")
fwrite(coef_tab, "data/derived/phase3_coefs.csv")

## ---- b3_cv_boot ----
# =============================================================================
# 5. Player SOE (two-stage), leave-one-receiver-out CV and receiver bootstrap
# =============================================================================
# SOE = player's random effect from the context-only model fit on ALL receivers;
# separate SOEs for short and deep routes come from a model with route-group
# random slopes.
m_rg  <- lmer(as.formula(paste(ctx, "+ (0 + route_group | nfl_id_f)")), data = d, REML = TRUE)
re1 <- ranef(m_all)$nfl_id_f; re2 <- ranef(m_rg)$nfl_id_f
soe <- data.table(nfl_id = as.integer(rownames(re1)), soe = re1[, 1])
soe <- merge(soe, data.table(nfl_id = as.integer(rownames(re2)), soe_short = re2[, "route_groupshort"],
                             soe_deep = re2[, "route_groupdeep"]), by = "nfl_id")
soe <- merge(soe, d[, .(routes = .N, routes_short = sum(route_group == "short")), by = nfl_id], by = "nfl_id")
soe <- merge(soe, pl, by = "nfl_id", all.x = TRUE)
saveRDS(soe, "data/derived/player_soe.rds")

ps <- soe[!is.na(forty) & !is.na(ten_yd_split) & !is.na(burst)]
ps[, `:=`(forty_z = z(forty), ten_z = z(ten_yd_split), burst_z = z(burst), pick_z = z(log(pick_filled)))]
sets <- list(none = "1", forty = "forty_z", forty_10yd = "forty_z + ten_z", burst = "burst_z",
             forty_burst = "forty_z + burst_z", forty_burst_pick = "forty_z + burst_z + pick_z + undrafted")
loo <- function(y, rhs) { e <- sapply(seq_len(nrow(ps)), function(i) {
  f <- lm(as.formula(paste(y, "~", rhs)), ps[-i]); ps[[y]][i] - predict(f, ps[i]) }); sqrt(mean(e^2)) }
cv_tab <- rbindlist(lapply(c("soe", "soe_short", "soe_deep"), function(y)
  data.table(outcome = y, predictors = names(sets), loo_rmse = sapply(sets, function(s) loo(y, s)))))
cv_tab[, pct_better_than_none := 100 * (1 - loo_rmse / loo_rmse[predictors == "none"]), by = outcome]
cat("\n== Leave-one-receiver-out CV (player SOE) ==\n"); print(cv_tab, digits = 3)
fwrite(cv_tab, "data/derived/phase3_loo_cv.csv")

boot <- rbindlist(lapply(c("soe", "soe_short", "soe_deep"), function(y) {
  b <- replicate(2000, { i <- sample(nrow(ps), replace = TRUE)
    coef(lm(as.formula(paste(y, "~ forty_z + burst_z")), ps[i]))[c("forty_z", "burst_z")] })
  data.table(outcome = y, term = c("forty_z", "burst_z"),
             est = coef(lm(as.formula(paste(y, "~ forty_z + burst_z")), ps))[c("forty_z", "burst_z")],
             lo = apply(b, 1, quantile, 0.025), hi = apply(b, 1, quantile, 0.975))
}))
cat("\n== Receiver bootstrap, SOE ~ forty_z + burst_z (2000 reps) ==\n"); print(boot, digits = 2)
fwrite(boot, "data/derived/phase3_bootstrap.csv")

## ---- b3_ingame ----
# =============================================================================
# 6. In-game measures (secondary, not pre-draft), CROSS-FITTED by game half
# =============================================================================
gm <- halves[, .(nfl_id, other_half = half, release_10, tau_game, top_speed_game)]
gm <- gm[complete.cases(gm)]
gm[, `:=`(release_z = z(release_10), tau_z = z(tau_game), tspeed_z = z(top_speed_game))]
dg <- copy(d)[, other_half := fifelse(half == "A", "B", "A")]
dg <- merge(dg, gm[, .(nfl_id, other_half, release_z, tau_z, tspeed_z)], by = c("nfl_id", "other_half"))
cat("\nIn-game sample: rows", nrow(dg), " WRs", uniqueN(dg$nfl_id), "\n")
fitg <- function(rhs, data = dg) lmer(as.formula(paste(ctx, rhs, "+ (1 | nfl_id_f)")), data = data, REML = FALSE)
G <- list(G0 = fitg(""),
          G1 = fitg("+ release_z + tau_z + tspeed_z"),
          G2 = fitg("+ route_group:(release_z + tau_z + tspeed_z)"))
g_lrt <- rbind(data.table(comparison = "G1 vs G0", chisq = anova(G$G0, G$G1)$Chisq[2], df = 3, p = anova(G$G0, G$G1)$`Pr(>Chisq)`[2]),
               data.table(comparison = "G2 vs G1", chisq = anova(G$G1, G$G2)$Chisq[2], df = 3, p = anova(G$G1, G$G2)$`Pr(>Chisq)`[2]))
g_coef <- rbind(cbind(model = "G1", coefs(G$G1, c("release_z", "tau_z", "tspeed_z"))),
                cbind(model = "G2", coefs(G$G2, grep(":", rownames(summary(G$G2)$coefficients), value = TRUE))))
cat("== In-game measures -> separation (cross-fitted) ==\n"); print(g_lrt, digits = 3); print(g_coef, digits = 2)
# Combined: combine + in-game on the receivers who have both
dgc <- merge(dg, pz[, .(nfl_id, forty_z, burst_z)], by = "nfl_id")
C1 <- fitg("+ forty_z + burst_z", dgc); C2 <- fitg("+ forty_z + burst_z + release_z + tau_z + tspeed_z", dgc)
c_lrt <- data.table(comparison = "combine+game vs combine", chisq = anova(C1, C2)$Chisq[2], df = 3, p = anova(C1, C2)$`Pr(>Chisq)`[2],
                    n_wr = uniqueN(dgc$nfl_id))
print(c_lrt, digits = 3)
fwrite(rbind(g_lrt, c_lrt, fill = TRUE), "data/derived/phase3_game_lrt.csv"); fwrite(g_coef, "data/derived/phase3_game_coefs.csv")

## ---- b3_secondary ----
# =============================================================================
# 7. Secondary outcomes (player level, regular + postseason, all route types)
# =============================================================================
rs <- routes[season_type != "PRE"]
sec <- rs[, .(routes = .N, targets = sum(target, na.rm = TRUE), rec_yards = sum(rec_yards, na.rm = TRUE),
              receptions = sum(pass_result == "C" & target, na.rm = TRUE),
              yacoe = mean((yards_after_catch - expected_yards_after_catch)[target & pass_result == "C"], na.rm = TRUE),
              epa_per_target = mean(expected_points_added[target], na.rm = TRUE)), by = nfl_id]
sec[, `:=`(tprr = targets / routes, yprr = rec_yards / routes)]
sec <- merge(sec, pl, by = "nfl_id")
sec <- merge(sec, gp[, .(nfl_id, release_10, tau_game, top_speed_game, ok_profile, ok_release)], by = "nfl_id", all.x = TRUE)
sec <- sec[routes >= 100 & !is.na(forty) & !is.na(burst)]
sec[, `:=`(forty_z = z(forty), burst_z = z(burst), pick_z = z(log(pick_filled)),
           release_z = z(release_10), tau_z = z(tau_game), tspeed_z = z(top_speed_game))]
sec_fit <- function(y, rhs, w, family = NULL) {
  dd <- sec[!is.na(get(y)) & get(w) > 0]
  f <- if (is.null(family)) lm(as.formula(paste(y, "~", rhs)), dd, weights = dd[[w]])
       else glm(as.formula(paste("cbind(targets, routes - targets) ~", rhs)), dd, family = family)
  s <- summary(f)$coefficients[-1, , drop = FALSE]
  data.table(outcome = y, predictors = rhs, term = rownames(s), est = s[, 1], se = s[, 2], p = s[, 4], n_wr = nrow(dd))
}
sec_tab <- rbindlist(list(
  sec_fit("tprr", "forty_z + burst_z + pick_z + undrafted", "routes", quasibinomial()),
  sec_fit("yprr", "forty_z + burst_z + pick_z + undrafted", "routes"),
  sec_fit("yacoe", "forty_z + burst_z + pick_z + undrafted", "receptions"),
  sec_fit("epa_per_target", "forty_z + burst_z + pick_z + undrafted", "targets"),
  sec_fit("tprr", "release_z + tau_z + tspeed_z + pick_z + undrafted", "routes", quasibinomial()),
  sec_fit("yprr", "release_z + tau_z + tspeed_z + pick_z + undrafted", "routes"),
  sec_fit("yacoe", "release_z + tau_z + tspeed_z + pick_z + undrafted", "receptions"),
  sec_fit("epa_per_target", "release_z + tau_z + tspeed_z + pick_z + undrafted", "targets")))
cat("\n== Secondary outcomes (TPRR on logit scale; others in their units per 1 SD) ==\n")
print(sec_tab[!term %in% c("pick_z", "undrafted")], digits = 2)
fwrite(sec_tab, "data/derived/phase3_secondary.csv")

## ---- b3_robust ----
# =============================================================================
# 8. Robustness of the primary Burst estimates (M3 overall, M4 short-route slope)
# =============================================================================
rob <- function(label, data, burst_col = "burst_z") {
  dd <- copy(data); dd[, bz := get(burst_col)]
  f3 <- fit("+ forty_z + bz", dd); f4 <- fit("+ route_group:(forty_z + bz)", dd)
  rbind(cbind(check = label, model = "M3", coefs(f3, "bz")),
        cbind(check = label, model = "M4 short", coefs(f4, "route_groupshort:bz")))[, n_wr := uniqueN(dd$nfl_id)][]
}
lad[, burst_raw_z := (burst_raw - mean(unique(lad[, .(nfl_id, burst_raw)])$burst_raw)) / sd(unique(lad[, .(nfl_id, burst_raw)])$burst_raw)]
rob_tab <- rbindlist(list(
  rob("Primary", lad),
  rob("Two-attempt players only", lad[n_attempts >= 2]),
  rob("Uncapped Burst", lad, "burst_raw_z"),
  rob("Regular season only", lad[season_type == "REG"]),
  rob("Targeted routes only", lad[target == TRUE])))
cat("\n== Robustness: Burst effect (yards of separation per 1 SD) ==\n"); print(rob_tab, digits = 2)
fwrite(rob_tab, "data/derived/phase3_robustness.csv")

## ---- b3_topspeed ----
# =============================================================================
# 9. Is the in-game top-speed effect athletic or role? Two checks
# =============================================================================
# (a) add each receiver's deep-route share (role) to the cross-fitted model
role <- routes[season_type != "PRE", .(share_deep = mean(route_ran %in% deep_routes)), by = nfl_id]
dg <- merge(dg, role, by = "nfl_id"); dg[, deep_z := (share_deep - mean(share_deep)) / sd(share_deep)]
G1r <- fitg("+ release_z + tau_z + tspeed_z + deep_z")
# (b) pre-draft top speed (tracked at the combine) instead of the 40: no in-game feedback possible
tsz <- unique(lad[, .(nfl_id)])[bp[, .(nfl_id, top_speed)], on = "nfl_id", nomatch = 0]
tsz[, cts_z := z(top_speed)]
lad2 <- merge(lad, tsz[, .(nfl_id, cts_z)], by = "nfl_id")
Mts <- fit("+ cts_z + burst_z", lad2)
chk <- rbind(cbind(check = "Game top speed, + deep-route share", coefs(G1r, c("tspeed_z", "deep_z"))),
             cbind(check = "Combine top speed (pre-draft) + Burst", coefs(Mts, c("cts_z", "burst_z"))))
cat("\n== Top speed: role vs. athletic checks ==\n"); print(chk, digits = 2)
fwrite(chk, "data/derived/phase3_topspeed_checks.csv")

## ---- b3_figs ----
# =============================================================================
# Figures
# =============================================================================
suppressMessages(library(ggplot2))
dir.create("plots/phase3", recursive = TRUE, showWarnings = FALSE)
theme_set(theme_minimal(base_size = 12) +
            theme(panel.grid.minor = element_blank(), panel.grid.major.y = element_blank(),
                  panel.grid.major.x = element_line(color = "grey92"), plot.title.position = "plot"))
col_pre <- "#257de0"; col_game <- "#f47230"

# Fig 5: forest plot of every per-SD effect on separation. Signs flipped where needed
# so that "right = better athlete gets more separation" for every row.
fp <- rbind(
  coef_tab[model == "M3"][, .(lab = c("40 time (faster)", "Burst (quicker to top gear)")[match(term, c("forty_z", "burst_z"))],
                               routes = "All routes", src = "Combine (pre-draft)", flip = c(-1, 1)[match(term, c("forty_z", "burst_z"))], est, lo, hi)],
  coef_tab[model == "M4"][, .(lab = fifelse(grepl("forty", term), "40 time (faster)", "Burst (quicker to top gear)"),
                               routes = fifelse(grepl("short", term), "Short / breaking", "Deep"),
                               src = "Combine (pre-draft)", flip = fifelse(grepl("forty", term), -1, 1), est, lo, hi)],
  g_coef[model == "G1"][, .(lab = c("Release speed at 1 s", "Game time to top gear (quicker)", "Game top speed")[match(term, c("release_z", "tau_z", "tspeed_z"))],
                             routes = "All routes", src = "In-game (other half of games)",
                             flip = c(1, -1, 1)[match(term, c("release_z", "tau_z", "tspeed_z"))], est, lo, hi)],
  g_coef[model == "G2"][, .(lab = fifelse(grepl("release", term), "Release speed at 1 s",
                                   fifelse(grepl("tau", term), "Game time to top gear (quicker)", "Game top speed")),
                             routes = fifelse(grepl("short", term), "Short / breaking", "Deep"),
                             src = "In-game (other half of games)",
                             flip = fifelse(grepl("tau", term), -1, 1), est, lo, hi)])
fp[, `:=`(e = est * flip, l = pmin(lo * flip, hi * flip), h = pmax(lo * flip, hi * flip))]
fp[, routes := factor(routes, levels = c("All routes", "Short / breaking", "Deep"))]
fp[, lab := factor(lab, levels = rev(c("40 time (faster)", "Burst (quicker to top gear)", "Release speed at 1 s",
                                       "Game time to top gear (quicker)", "Game top speed")))]
f5 <- ggplot(fp, aes(e, lab, color = src)) +
  geom_vline(xintercept = 0, color = "grey50") +
  geom_errorbar(aes(xmin = l, xmax = h), width = 0, linewidth = 0.9, orientation = "y") +
  geom_point(size = 2.8) +
  facet_wrap(~ routes, nrow = 1) +
  scale_color_manual(values = c("Combine (pre-draft)" = col_pre, "In-game (other half of games)" = col_game), name = NULL) +
  labs(title = "What predicts a receiver getting open?",
       subtitle = "Change in separation at the throw (yards) per 1 SD better on each trait, with 95% CI. Context-adjusted mixed models.\nReceivers differ by only ~0.17 yd in separation over expected, so effects are small in absolute terms.",
       x = "Yards of separation per 1 SD", y = NULL) +
  theme(legend.position = "top", legend.justification = "left", legend.location = "plot")
ggsave("plots/phase3/fig5_effects_forest.png", f5, width = 12, height = 4.6, dpi = 200, bg = "white")

# Fig 6: how much of the between-receiver differences each rung explains
lt <- copy(lad_tab)[model != "M0"]
lt[, lab := c(M1 = "40", M1b = "40 + official 10-yd split", M2 = "Burst alone", M3 = "40 + Burst",
              M4 = "40 + Burst, by route type", M5 = "40 + Burst + draft pick")[model]]
lt <- merge(lt, rbind(lrt_tab[, .(model = sub(" vs.*", "", comparison), comparison, p)]), by = "model", all.x = TRUE)
lt[, lab := factor(lab, levels = rev(lab[order(match(model, c("M1", "M1b", "M2", "M3", "M4", "M5")))]))]
f6 <- ggplot(lt, aes(100 * share_player_var_explained, lab)) +
  geom_col(fill = col_pre, width = 0.6) +
  geom_text(aes(label = sprintf("%s: p = %.2f", comparison, p)), hjust = -0.05, size = 3.3, color = "grey25") +
  scale_x_continuous(limits = c(0, 25), expand = expansion(mult = c(0, 0.02))) +
  labs(title = "The model ladder: how much of the receiver-to-receiver spread does each step explain?",
       subtitle = "Share of between-receiver variance in separation over expected (vs. context-only model), 74 WRs. Labels: likelihood-ratio test vs. previous rung",
       x = "% of between-receiver variance explained", y = NULL)
ggsave("plots/phase3/fig6_ladder_variance.png", f6, width = 11, height = 4.2, dpi = 200, bg = "white")
cat("\nFigures written to plots/phase3/\n")
