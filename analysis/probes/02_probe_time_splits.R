suppressMessages(library(data.table))
cr <- fread("combine_results.csv"); wr <- cr[combine_position=="WR"]
ct <- fread("combine_tracking.csv")[drill_name=="FORTY_YARD_DASH" & entity_type=="PLAYER" & nfl_id %in% wr$nfl_id]
setorder(ct, nfl_id, attempt, time)
ct[, t := as.numeric(difftime(time, min(time), units="secs")), by=.(nfl_id, attempt)]
dt <- ct[, .(hz = 1/median(diff(t))), by=.(nfl_id,attempt)]; cat("sample rate Hz:", round(median(dt$hz),1), "\n")
spl <- ct[, {
  i0 <- which(s > 0.5)[1]; t0 <- t[i0]
  # onset by back-extrapolating: first frame where s>0.5, minus distance moved so far is tiny
  d <- cumsum(c(0, sqrt(diff(x)^2+diff(y)^2))); d <- d - d[i0]
  tt <- function(D) { j <- which(d >= D)[1]; if (is.na(j) || j < 2) NA_real_ else approx(d[(j-1):j], t[(j-1):j], D)$y - t0 }
  .(t5=tt(5), t10=tt(10), t20=tt(20), t40=tt(40), s_at_1s = approx(t, s, t0+1)$y, peak_a_1s = max(a[t >= t0 & t <= t0+1]), maxs = max(s))
}, by=.(nfl_id, attempt)]
print(summary(spl))
rel <- function(v) { w <- spl[, .(nfl_id, attempt, val=get(v))][order(nfl_id, attempt)][, k := seq_len(.N), by=nfl_id][k<=2]; w <- dcast(w, nfl_id ~ k, value.var="val"); w <- w[complete.cases(w)]; paste(round(cor(w[[2]], w[[3]]),2), "n=", nrow(w)) }
cat("\nattempt-to-attempt r:\n"); for (v in c("t5","t10","t20","t40","s_at_1s","peak_a_1s","maxs")) cat(v, rel(v), "\n")
best <- spl[, lapply(.SD, mean, na.rm=TRUE), by=nfl_id, .SDcols=-"attempt"]
m <- merge(best, wr[, .(nfl_id, forty, ten_yd_split)], by="nfl_id")
cat("\ncorrelations, mean of attempts (n=", nrow(m), ")\n"); print(round(cor(m[, -"nfl_id"], use="pairwise"), 2))
