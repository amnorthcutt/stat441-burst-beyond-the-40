# 00_build_cache.R
# Builds the small, WR-only data files every later script reads.
# Input : the raw 2027 Big Data Bowl CSVs in the project root (Kaggle download).
# Output: data/derived/*.rds  (these files go in the reproducibility zip)
# Run from the project root:  Rscript analysis/00_build_cache.R

suppressMessages(library(data.table))
dir.create("data/derived", recursive = TRUE, showWarnings = FALSE)

combine_results <- fread("combine_results.csv")
players         <- fread("players.csv")
careers         <- fread("player_career_successes.csv")
games           <- fread("games.csv")

# ---- Receivers: everyone listed as WR at the combine -----------------------
wr_players <- combine_results[combine_position == "WR"] |>
  merge(players[, .(nfl_id, display_name, nfl_position, birth_date, college_name,
                    draft_round, draft_overall_pick)], by = "nfl_id", all.x = TRUE) |>
  merge(careers, by = "nfl_id", all.x = TRUE)
wr_ids <- wr_players$nfl_id
saveRDS(wr_players, "data/derived/wr_players.rds", compress = "xz")

# ---- Combine 40-yard dash tracking (receivers only) -------------------------
combine40 <- fread("combine_tracking.csv")[
  drill_name == "FORTY_YARD_DASH" & entity_type == "PLAYER" & nfl_id %in% wr_ids,
  .(draft_year, nfl_id, attempt, time, x, y, s, a, dis, dir)]
setorder(combine40, nfl_id, attempt, time)
saveRDS(combine40, "data/derived/wr_combine40.rds", compress = "xz")

# ---- Game tracking (receivers only, columns we use) -------------------------
game_files <- c("game_tracking_2023.csv", "game_tracking_2024.csv", "game_tracking_2025.csv")
wr_game <- rbindlist(lapply(game_files, function(f)
  fread(f, select = c("game_id", "play_id", "nfl_id", "time", "x", "y", "s", "dir", "event"))[
    nfl_id %in% wr_ids]))
setorder(wr_game, nfl_id, game_id, play_id, time)
# seconds since the first tracked frame of the play: smaller than a timestamp
wr_game[, t := round(as.numeric(time - min(time), units = "secs"), 1), by = .(game_id, play_id)]
wr_game[, time := NULL]
saveRDS(wr_game, "data/derived/wr_game_tracking.rds", compress = "xz")

# ---- Play-level outcomes: receiver route rows -------------------------------
pp <- fread("player_play.csv")
wr_routes <- pp[nfl_id %in% wr_ids & !is.na(route_ran) & route_ran != ""] |>
  merge(games[, .(game_id, season, season_type, week)], by = "game_id")
saveRDS(wr_routes, "data/derived/wr_routes.rds", compress = "xz")
saveRDS(games, "data/derived/games.rds", compress = "xz")

# ---- Report what was written --------------------------------------------------
info <- file.info(list.files("data/derived", full.names = TRUE))
print(data.frame(file = basename(rownames(info)), MB = round(info$size / 1e6, 1)))
cat("WRs:", length(wr_ids), " | 40 attempts:", uniqueN(combine40[, .(nfl_id, attempt)]),
    " | game frames:", nrow(wr_game), " | routes:", nrow(wr_routes), "\n")
