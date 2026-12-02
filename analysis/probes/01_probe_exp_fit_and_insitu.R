suppressMessages(library(data.table))
cr <- fread("combine_results.csv"); pl <- fread("players.csv")
wr <- cr[combine_position=="WR"]
ct <- fread("combine_tracking.csv")[drill_name=="FORTY_YARD_DASH" & nfl_id %in% wr$nfl_id & entity_type=="PLAYER"]
setorder(ct, nfl_id, attempt, time)
ct[, t := as.numeric(difftime(time, min(time), units="secs")), by=.(nfl_id, attempt)]
# start = first frame speed > 0.3 ; fit v(t)=vmax(1-exp(-(t-t0)/tau))
fit1 <- function(d){
  i0 <- which(d$s > 0.3)[1]; if (is.na(i0)) return(NULL)
  d <- d[i0:.N]; d[, tt := t - t[1]]
  dist <- cumsum(c(0, sqrt(diff(d$x)^2+diff(d$y)^2)))
  d <- d[dist <= 42]
  f <- tryCatch(nls(s ~ vmax*(1-exp(-(tt+t0)/tau)), data=d, start=list(vmax=10.5, tau=1.2, t0=0.1), control=nls.control(warnOnly=TRUE)), error=function(e) NULL)
  if (is.null(f)) return(NULL); cf <- coef(f)
  data.table(vmax=cf["vmax"], tau=cf["tau"], A0=cf["vmax"]/cf["tau"], rmse=sqrt(mean(resid(f)^2)), peak_s=max(d$s))
}
cf <- ct[, fit1(.SD), by=.(nfl_id, attempt)]
cat("fits", nrow(cf), " median rmse", median(cf$rmse), "\n"); print(summary(cf[, .(vmax, tau, A0)]))
cb <- cf[, .SD[which.max(vmax)], by=nfl_id]   # best attempt
m <- merge(cb, wr[, .(nfl_id, forty, ten_yd_split, combine_weight)], by="nfl_id")
cat("\nCombine-fit correlations (n=", nrow(m), ")\n")
print(round(cor(m[, .(A0, tau, vmax, forty, ten_yd_split, combine_weight)], use="pairwise"), 2))
# between-attempt reliability
r2 <- cf[, if(.N>=2) .(A0a=A0[1], A0b=A0[2], va=vmax[1], vb=vmax[2]), by=nfl_id]
cat("\nattempt-to-attempt r: A0", round(cor(r2$A0a, r2$A0b),2), " vmax", round(cor(r2$va, r2$vb),2), " n=", nrow(r2), "\n")

# ---- in-game in-situ acceleration-speed profile
gl <- rbindlist(lapply(c("game_tracking_2023.csv","game_tracking_2024.csv","game_tracking_2025.csv"), function(f)
  fread(f, select=c("game_id","play_id","nfl_id","time","s"))[nfl_id %in% wr$nfl_id]))
setorder(gl, nfl_id, game_id, play_id, time)
gl[, s_sm := frollmean(s, 3, align="center"), by=.(game_id, play_id, nfl_id)]
gl[, a_t := (shift(s_sm, -1) - shift(s_sm, 1))/0.2, by=.(game_id, play_id, nfl_id)]
gl <- gl[!is.na(a_t)]
insitu <- function(d){
  d <- d[s_sm >= 2]; if (nrow(d) < 2000) return(NULL)
  d[, bin := floor(s_sm/0.2)*0.2]
  pk <- d[, .(a = sort(a_t, decreasing=TRUE)[1:2], n=.N), by=bin][n >= 20 & !is.na(a)]
  pk <- pk[bin >= 3]
  f <- lm(a ~ bin, pk); ci <- predict(f, pk, interval="prediction", level=.95)
  pk2 <- pk[a >= ci[,"lwr"] & a <= ci[,"upr"]]; f <- lm(a ~ bin, pk2)
  A0 <- coef(f)[1]; S0 <- -A0/coef(f)[2]
  data.table(A0_game=A0, S0_game=S0, r2=summary(f)$r.squared, max_s_game=quantile(d$s_sm, .999), frames=nrow(d))
}
gp <- gl[, insitu(.SD), by=nfl_id]
cat("\nin-game profiles", nrow(gp), "\n"); print(summary(gp))
mm <- merge(m, gp, by="nfl_id")
cat("\nCombine vs game (n=", nrow(mm), ")\n")
print(round(cor(mm[, .(A0, vmax, tau, forty, ten_yd_split, A0_game, S0_game, max_s_game)], use="pairwise"), 2))
