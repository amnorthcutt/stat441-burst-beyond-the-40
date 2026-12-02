suppressMessages(library(data.table))
c40 <- readRDS("data/derived/wr_combine40.rds"); wr <- readRDS("data/derived/wr_players.rds")
c40[, t := as.numeric(time - min(time), units="secs"), by=.(nfl_id, attempt)]
c40[, dist := cumsum(c(0, sqrt(diff(x)^2+diff(y)^2))), by=.(nfl_id, attempt)]
cross <- function(speed, other, v) { sp <- cummax(speed); j <- which(sp >= v)[1]
  if (is.na(j) || j < 2 || sp[j]==sp[j-1]) return(NA_real_); other[j-1] + (v-sp[j-1])/(sp[j]-sp[j-1])*(other[j]-other[j-1]) }
m <- c40[, {
  vmax <- max(s); t2 <- cross(s, t, 2); d2 <- cross(s, dist, 2)
  t40 <- approx(dist, t, min(40, max(dist)), ties=mean)$y; d40 <- min(40, max(dist))
  # time lost vs. running at top speed, counted from the 2 yd/s crossing to the 40
  lost2 <- (t40 - t2) - (d40 - d2)/vmax
  # model fit with top speed fixed at observed max, frames from 2 yd/s on
  dd <- data.table(t=t, s=s)[t >= t2]
  f <- tryCatch(nls(s ~ vmax*(1-exp(-(t - t0)/tau)), data=dd, start=list(tau=1, t0=t2-0.3)), error=function(e) NULL)
  tau_fit <- if (is.null(f)) NA_real_ else coef(f)[["tau"]]
  rel <- function(p1, p2) cross(s, t, p2*vmax) - cross(s, t, p1*vmax)
  .(lost2 = lost2, tau_fit = tau_fit,
    r30_70 = rel(.3,.7), r30_80 = rel(.3,.8), r20_80 = rel(.2,.8), r40_80 = rel(.4,.8), r30_85 = rel(.3,.85), r20_90 = rel(2/vmax,.9),
    vmax = vmax)
}, by=.(nfl_id, attempt)]
cands <- setdiff(names(m), c("nfl_id","attempt"))
two <- m[order(nfl_id, attempt)][, k := seq_len(.N), by=nfl_id][k<=2]
pm <- m[, lapply(.SD, mean, na.rm=TRUE), by=nfl_id, .SDcols=cands] |> merge(wr[, .(nfl_id, forty)], by="nfl_id")
out <- rbindlist(lapply(cands, function(v) { w <- dcast(two[, .(nfl_id, k, val=get(v))], nfl_id ~ k, value.var="val"); w <- w[complete.cases(w)]
  r <- cor(w[["1"]], w[["2"]]); x <- pm[[v]]
  data.table(metric=v, r_attempts=r, rel_mean2=2*r/(1+r), r_forty=cor(x, pm$forty, use="c"), r_vmax=cor(x, pm$vmax),
             skew_z_min = (min(x,na.rm=T)-mean(x,na.rm=T))/sd(x,na.rm=T), skew_z_max=(max(x,na.rm=T)-mean(x,na.rm=T))/sd(x,na.rm=T), defined=mean(!is.na(m[[v]]))) }))
print(out[order(-r_attempts)], digits=2)
# Brian Thomas under each
print(pm[nfl_id==wr[display_name=="Brian Thomas", nfl_id]], digits=3)
fit <- lm(forty ~ I(40/vmax) + lost2, pm); cat("R2 forty ~ top speed + lost2:", round(summary(fit)$r.squared,3), "\n")
fit <- lm(forty ~ I(40/vmax) + tau_fit, pm); cat("R2 forty ~ top speed + tau_fit:", round(summary(fit)$r.squared,3), "\n")
