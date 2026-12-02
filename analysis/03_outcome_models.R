# 03_outcome_models.R
# Phase 3: does combine Burst explain WR success beyond the 40?
#
# Primary outcome: separation over expected (SOE). Play-level mixed model of
#   separation_at_pass_forward ~ context + (1 | player)
# with the player-level predictors added rung by rung (the "model ladder").
# Primary test (fixed in advance, H1): combine Burst -> separation on short/breaking
# routes, beyond the 40 (M3 vs. M1, and the Burst slope within short routes in M4).
# Secondary (H3): Burst -> production (targets, yards, YAC over expected, EPA).
#
# Input : data/derived/{wr_routes, wr_game_tracking, burst_players, game_halves_key}.rds
# Output: data/derived/phase3_*.csv, data/derived/player_soe.rds, plots/phase3/*.png
# Run from the project root:  Rscript analysis/03_outcome_models.R

## ---- b3_load ----
suppressMessages({library(data.table); library(lme4); library(splines)})
set.seed(441)

routes <- readRDS("data/derived/wr_routes.rds")
g      <- readRDS("data/derived/wr_game_tracking.rds")
bp     <- readRDS("data/derived/burst_players.rds")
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
lad <- merge(d, pl, by = "nfl_id")[!is.na(forty) & !is.na(burst)]
pz  <- unique(lad[, .(nfl_id, forty, burst)])
pz[, `:=`(forty_z = z(forty), burst_z = z(burst))]
lad <- merge(lad, pz[, .(nfl_id, forty_z, burst_z)], by = "nfl_id")
cat("Ladder sample: rows", nrow(lad), " WRs", uniqueN(lad$nfl_id), "\n")

fit <- function(rhs, data = lad) lmer(as.formula(paste(ctx, rhs, "+ (1 | nfl_id_f)")), data = data, REML = FALSE)
ladder <- list(
  M0 = fit(""),                                   # context only
  M1 = fit("+ forty_z"),                          # the 40
  M3 = fit("+ forty_z + burst_z"),                # Burst beyond the 40 (main test)
  M4 = fit("+ route_group:(forty_z + burst_z)"))  # separate slopes for short and deep (H1, H2)
v0 <- as.data.frame(VarCorr(ladder$M0))$vcov[1]
lad_tab <- rbindlist(lapply(names(ladder), function(m) {
  f <- ladder[[m]]; vc <- as.data.frame(VarCorr(f))
  data.table(model = m, logLik = as.numeric(logLik(f)), df = attr(logLik(f), "df"), AIC = AIC(f),
             player_sd = sqrt(vc$vcov[1]), share_player_var_explained = 1 - vc$vcov[1] / v0)
}))
lrt <- function(a, b) { x <- anova(ladder[[a]], ladder[[b]]); data.table(comparison = paste(b, "vs", a),
  chisq = x$Chisq[2], df = x$Df[2], p = x$`Pr(>Chisq)`[2]) }
lrt_tab <- rbindlist(list(lrt("M0", "M1"), lrt("M1", "M3"), lrt("M3", "M4")))
cat("\n== Model ladder (separation, yards) ==\n"); print(lad_tab, digits = 3); print(lrt_tab, digits = 3)

coefs <- function(f, terms) { s <- summary(f)$coefficients; s <- s[rownames(s) %in% terms, , drop = FALSE]
  data.table(term = rownames(s), est = s[, 1], se = s[, 2], lo = s[, 1] - 1.96 * s[, 2], hi = s[, 1] + 1.96 * s[, 2]) }
coef_tab <- rbind(
  cbind(model = "M3", coefs(ladder$M3, c("forty_z", "burst_z"))),
  cbind(model = "M4", coefs(ladder$M4, grep(":", rownames(summary(ladder$M4)$coefficients), value = TRUE))))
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

ps <- soe[!is.na(forty) & !is.na(burst)]
ps[, `:=`(forty_z = z(forty), burst_z = z(burst))]
sets <- list(none = "1", forty = "forty_z", burst = "burst_z", forty_burst = "forty_z + burst_z")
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

## ---- b3_secondary ----
# =============================================================================
# 6. Secondary outcomes (H3) (player level, regular + postseason, all route types)
# =============================================================================
rs <- routes[season_type != "PRE"]
sec <- rs[, .(routes = .N, targets = sum(target, na.rm = TRUE), rec_yards = sum(rec_yards, na.rm = TRUE),
              receptions = sum(pass_result == "C" & target, na.rm = TRUE),
              yacoe = mean((yards_after_catch - expected_yards_after_catch)[target & pass_result == "C"], na.rm = TRUE),
              epa_per_target = mean(expected_points_added[target], na.rm = TRUE)), by = nfl_id]
sec[, `:=`(tprr = targets / routes, yprr = rec_yards / routes)]
sec <- merge(sec, pl, by = "nfl_id")
sec <- sec[routes >= 100 & !is.na(forty) & !is.na(burst)]
sec[, `:=`(forty_z = z(forty), burst_z = z(burst), pick_z = z(log(pick_filled)))]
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
  sec_fit("epa_per_target", "forty_z + burst_z + pick_z + undrafted", "targets")))
cat("\n== Secondary outcomes (TPRR on logit scale; others in their units per 1 SD) ==\n")
print(sec_tab[!term %in% c("pick_z", "undrafted")], digits = 2)
fwrite(sec_tab, "data/derived/phase3_secondary.csv")

## ---- b3_robust ----
# =============================================================================
# 7. Robustness of the primary Burst estimates (M3 overall, M4 short-route slope)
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

## ---- b3_figs ----
# =============================================================================
# Figures
# =============================================================================
suppressMessages(library(ggplot2))
dir.create("plots/phase3", recursive = TRUE, showWarnings = FALSE)
theme_set(theme_minimal(base_size = 12) +
            theme(panel.grid.minor = element_blank(), panel.grid.major.y = element_blank(),
                  panel.grid.major.x = element_line(color = "grey92"), plot.title.position = "plot"))
col_pre <- "#257de0"

# Fig 5: the main result. Per-SD effects of the 40 and Burst on separation, overall (M3)
# and by route type (M4). Signs flipped so that "right = better athlete gets more separation".
fp <- rbind(
  coef_tab[model == "M3"][, .(lab = c("40 time (faster)", "Burst (quicker to top gear)")[match(term, c("forty_z", "burst_z"))],
                               routes = "All routes", flip = c(-1, 1)[match(term, c("forty_z", "burst_z"))], est, lo, hi)],
  coef_tab[model == "M4"][, .(lab = fifelse(grepl("forty", term), "40 time (faster)", "Burst (quicker to top gear)"),
                               routes = fifelse(grepl("short", term), "Short / breaking", "Deep"),
                               flip = fifelse(grepl("forty", term), -1, 1), est, lo, hi)])
fp[, `:=`(e = est * flip, l = pmin(lo * flip, hi * flip), h = pmax(lo * flip, hi * flip))]
fp[, routes := factor(routes, levels = c("All routes", "Short / breaking", "Deep"))]
fp[, lab := factor(lab, levels = rev(c("40 time (faster)", "Burst (quicker to top gear)")))]
f5 <- ggplot(fp, aes(e, lab)) +
  geom_vline(xintercept = 0, color = "grey50") +
  geom_errorbar(aes(xmin = l, xmax = h), width = 0, linewidth = 0.9, orientation = "y", color = col_pre) +
  geom_point(size = 2.8, color = col_pre) +
  facet_wrap(~ routes, nrow = 1) +
  labs(title = "Burst adds nothing to the 40, even on short routes",
       subtitle = "Change in separation at the throw (yards) per 1 SD better on each combine trait, with 95% CI. Context-adjusted mixed models, 74 WRs.\nReceivers differ by only ~0.17 yd in separation over expected, so effects are small in absolute terms.",
       x = "Yards of separation per 1 SD", y = NULL)
ggsave("plots/phase3/fig5_effects_forest.png", f5, width = 12, height = 3.4, dpi = 200, bg = "white")
cat("\nFigures written to plots/phase3/\n")
