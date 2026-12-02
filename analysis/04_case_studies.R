# 04_case_studies.R
# Phase 4: individual receivers that make the results concrete.
#   * McConkey vs. Hyatt: same 40, opposite Burst (chosen in Phase 1 from route counts only)
#   * 2x2 of fast/slow 40 x quick/slow Burst (descriptive version of model M4)
#   * Top and bottom separators with their combine and game traits
#
# Input : data/derived/{player_soe, game_profiles, burst_players, wr_players,
#                       wr_routes, wr_game_tracking}.rds
# Output: data/derived/case_*.csv, plots/phase4/*.png
# Run from the project root:  Rscript analysis/04_case_studies.R

## ---- b4_load ----
suppressMessages({library(data.table); library(ggplot2)})

soe    <- readRDS("data/derived/player_soe.rds")
gp     <- readRDS("data/derived/game_profiles.rds")
bp     <- readRDS("data/derived/burst_players.rds")
wr     <- readRDS("data/derived/wr_players.rds")
routes <- readRDS("data/derived/wr_routes.rds")
g      <- readRDS("data/derived/wr_game_tracking.rds")

prod <- routes[season_type != "PRE", .(targets = sum(target, na.rm = TRUE), all_routes = .N,
                                       rec_yards = sum(rec_yards, na.rm = TRUE)), by = nfl_id]
prod[, `:=`(tprr = targets / all_routes, yprr = rec_yards / all_routes)]

x <- Reduce(function(a, b) merge(a, b, by = "nfl_id", all.x = TRUE), list(
  soe[, .(nfl_id, routes, soe, soe_short, soe_deep)],
  wr[, .(nfl_id, name = display_name, draft_year, draft_overall_pick)],
  bp[, .(nfl_id, forty, time_to_top_gear, burst = burst_score, top_speed_mph)],
  gp[, .(nfl_id, game_top_mph = top_speed_game * 3600 / 1760, release_10)],
  prod[, .(nfl_id, tprr, yprr)]))

## ---- b4_pair ----
# Table: the case-study pair
pair_names <- c("Ladd McConkey", "Jalin Hyatt")
pair_tab <- x[name %in% pair_names][match(pair_names, name)]
print(pair_tab, digits = 3)
fwrite(pair_tab, "data/derived/case_pair.csv")

## ---- b4_topbottom ----
# Table: best and worst separators (>= 300 routes, with a combine Burst)
ranked <- x[routes >= 300 & !is.na(burst)][order(-soe)]
top_bottom <- rbind(ranked[1:5][, group := "Top 5"], ranked[(.N - 4):.N][, group := "Bottom 5"])
fwrite(top_bottom, "data/derived/case_top_bottom.csv")

## ---- b4_quadrants ----
# 2x2: fast/slow 40 x quick/slow Burst
q <- x[!is.na(forty) & !is.na(burst) & !is.na(soe)]
q[, speed := fifelse(forty <= median(forty), "Fast 40", "Slow 40")]
q[, bq    := fifelse(burst >= median(burst), "Quick burst", "Slow burst")]
ql <- melt(q, id.vars = c("nfl_id", "name", "speed", "bq", "routes"), measure.vars = c("soe_short", "soe_deep"),
           variable.name = "route_group", value.name = "soe_val")
ql[, route_group := factor(fifelse(route_group == "soe_short", "Short / breaking routes", "Deep routes"),
                           levels = c("Short / breaking routes", "Deep routes"))]
quad <- ql[, .(mean = mean(soe_val), se = sd(soe_val) / sqrt(.N), n = .N,
               examples = paste(head(name[order(-routes)], 3), collapse = ", ")), by = .(speed, bq, route_group)]
quad[, group := factor(paste(speed, "+", bq), levels = c("Fast 40 + Slow burst", "Fast 40 + Quick burst",
                                                          "Slow 40 + Quick burst", "Slow 40 + Slow burst"))]
print(quad[order(route_group, group)], digits = 2)
fwrite(quad, "data/derived/case_quadrants.csv")

dir.create("plots/phase4", recursive = TRUE, showWarnings = FALSE)
theme_set(theme_minimal(base_size = 12) +
            theme(panel.grid.minor = element_blank(), panel.grid.major = element_line(color = "grey92"),
                  plot.title.position = "plot"))
col_a <- "#257de0"; col_b <- "#f47230"

f7 <- ggplot(quad, aes(mean, group)) +
  geom_vline(xintercept = 0, color = "grey50") +
  geom_errorbar(aes(xmin = mean - 1.96 * se, xmax = mean + 1.96 * se), width = 0, linewidth = 0.9,
                orientation = "y", color = col_a) +
  geom_point(size = 3, color = col_a) +
  geom_text(aes(x = 0.2, label = paste0("n = ", n)), hjust = 1, size = 3.2, color = "grey35") +
  facet_wrap(~ route_group) +
  scale_y_discrete(limits = rev) +
  labs(title = "Fast-40 receivers separate slightly more; a quick burst adds nothing (CIs overlap)",
       subtitle = "Mean separation over expected (yards) by combine group, with 95% CI. Groups split at the median 40 and median Burst.",
       x = "Separation over expected (yards)", y = NULL)
ggsave("plots/phase4/fig7_quadrants.png", f7, width = 10, height = 4, dpi = 200, bg = "white")

## ---- b4_pair_game ----
# McConkey vs. Hyatt on Sundays: average speed after the snap
ids <- wr[display_name %in% pair_names, .(nfl_id, name = display_name)]
snap <- g[nfl_id %in% ids$nfl_id & event == "ball_snap", .(t_snap = t[1]), by = .(game_id, play_id, nfl_id)]
tr <- merge(g[nfl_id %in% ids$nfl_id, .(game_id, play_id, nfl_id, t, s)], snap, by = c("game_id", "play_id", "nfl_id"))
tr[, ts := round(t - t_snap, 1)]
tr <- merge(tr, routes[season_type != "PRE", .(game_id, play_id, nfl_id, route_ran)], by = c("game_id", "play_id", "nfl_id"))
tr[, route_group := fcase(route_ran %in% c("SLANT", "HITCH", "IN", "OUT", "FLAT", "CROSS"), "Short / breaking routes",
                          route_ran %in% c("GO", "POST", "CORNER"), "Deep routes", default = NA_character_)]
tr <- merge(tr[!is.na(route_group) & between(ts, -0.5, 3.5)], ids, by = "nfl_id")
curve <- tr[, .(s = mean(s), n = .N), by = .(name, route_group, ts)][n >= 30]
curve[, route_group := factor(route_group, levels = c("Short / breaking routes", "Deep routes"))]
lab <- pair_tab[, .(name, lbl = sprintf("%s: 40 = %.2f s, Burst %+.1f SD, SOE short %+.2f / deep %+.2f yd",
                                         name, forty, burst, soe_short, soe_deep))]
curve <- merge(curve, lab, by = "name")
pal <- setNames(c(col_a, col_b), lab$lbl[match(pair_names, lab$name)])
f8 <- ggplot(curve, aes(ts, s, color = lbl)) +
  geom_vline(xintercept = 0, color = "grey70", linetype = 2) +
  geom_line(linewidth = 1) +
  facet_wrap(~ route_group) +
  scale_color_manual(values = pal, name = NULL) +
  guides(color = guide_legend(ncol = 1)) +
  labs(title = "On Sundays they leave the line alike, then Hyatt keeps building speed",
       subtitle = "Average speed after the snap, 2023-25 regular + postseason routes (dashed line = snap).\nMcConkey is often already moving at the snap.",
       x = "Seconds after the snap", y = "Speed (yd/s)") +
  theme(legend.position = "top", legend.justification = "left", legend.location = "plot")
ggsave("plots/phase4/fig8_pair_game_speed.png", f8, width = 10, height = 4.8, dpi = 200, bg = "white")
cat("\nFigures written to plots/phase4/\n")
