suppressMessages(library(data.table))
cr <- fread("combine_results.csv"); wr <- cr[combine_position=="WR"]
ct <- fread("combine_tracking.csv")[drill_name=="FORTY_YARD_DASH" & entity_type=="PLAYER" & nfl_id %in% wr$nfl_id]
setorder(ct, nfl_id, attempt, time)
ct[, t := as.numeric(difftime(time, min(time), units="secs")), by=.(nfl_id, attempt)]
sp <- ct[, {
  ip <- which.max(s); ss <- s[1:ip]; tt <- t[1:ip]          # rising phase only
  ss <- cummax(ss)                                           # monotone speed-up curve
  tcross <- function(v) { j <- which(ss >= v)[1]; if (is.na(j) || j<2) NA_real_ else approx(ss[(j-1):j], tt[(j-1):j], v, ties="ordered")$y }
  at <- c(diff(s)/diff(t), NA)[1:ip]; sv <- s[1:ip]; keep <- sv >= 3 & sv <= 0.95*max(s)
  AS <- if (sum(keep) >= 5) coef(lm(at[keep] ~ sv[keep])) else c(NA, NA)
  .(t_3_to_8 = tcross(8) - tcross(3), t_2_to_9 = tcross(9) - tcross(2), t_to_90 = tcross(0.9*max(s)) - tcross(2),
    A0_AS = AS[1], S0_AS = -AS[1]/AS[2], maxs = max(s))
}, by=.(nfl_id, attempt)]
rel <- function(v) { w <- sp[, .(nfl_id, attempt, val=get(v))][order(nfl_id, attempt)][, k := seq_len(.N), by=nfl_id][k<=2]; w <- dcast(w, nfl_id ~ k, value.var="val"); w <- w[complete.cases(w)]; paste(round(cor(w[[2]], w[[3]]),2), "n=", nrow(w)) }
cat("attempt-to-attempt r:\n"); for (v in c("t_3_to_8","t_2_to_9","t_to_90","A0_AS","S0_AS","maxs")) cat(v, rel(v), "\n")
m <- merge(sp[, lapply(.SD, mean, na.rm=TRUE), by=nfl_id, .SDcols=-"attempt"], wr[, .(nfl_id, forty, ten_yd_split, combine_weight)], by="nfl_id")
print(round(cor(m[, -"nfl_id"], use="pairwise"), 2))
