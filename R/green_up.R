# Green-up screen and seasonal live fuel moisture from the Growing Season
# Index (GSI; Jolly et al. 2005), as used for live fuel moisture in NFDRS 2016.
#
# Daily GSI = iTmin x iVPD x iPhoto, each a 0-1 linear ramp, averaged over a
# trailing window (21 days). Herbaceous and woody live fuel moisture rise
# linearly from their dormant minimum at the green-up GSI (0.5) to their
# maximum at GSI 1. A day is out of prescription where herbaceous moisture is at
# or above `max_herb_lfm` (green, uncured herbaceous fuels).

#' Linear 0-1 ramp between lo and hi (keeps matrix dimensions)
gsi_ramp <- function(x, lo, hi) {
  out <- (x - lo) / (hi - lo)
  out[] <- pmin(1, pmax(0, out))
  out
}

#' Day length (hours) for latitudes (deg) x days of year; matrix [lat, doy]
day_length_h <- function(lat_deg, doy) {
  decl <- 23.44 * pi / 180 * sin(2 * pi * (284 + doy) / 365)
  x <- -tan(lat_deg * pi / 180) %o% tan(decl)
  x[] <- pmin(1, pmax(-1, x))
  24 / pi * acos(x)
}

#' Daily (unsmoothed) GSI; matrices [cell, day]
#'
#' @param tmin_c daily minimum temperature (deg C)
#' @param vpd_kpa daily mean vapour pressure deficit (kPa)
#' @param lat_deg cell latitudes; @param doy day of year per column
gsi_daily <- function(tmin_c, vpd_kpa, lat_deg, doy, gcfg) {
  i_t <- gsi_ramp(tmin_c, gcfg$tmin_c[1], gcfg$tmin_c[2])
  i_v <- 1 - gsi_ramp(vpd_kpa, gcfg$vpd_kpa[1], gcfg$vpd_kpa[2])
  i_p <- gsi_ramp(day_length_h(lat_deg, doy), gcfg$daylength_h[1], gcfg$daylength_h[2])
  g <- i_t * i_v * i_p
  g[is.na(g)] <- NA_real_
  g
}

#' Trailing mean over k columns, using `pad` (cells x k-1, the previous days)
#' so the window continues across the year boundary; the first days of the
#' record use however many days are available
trailing_mean <- function(M, k, pad = NULL) {
  if (k <= 1) return(M)
  X <- if (is.null(pad)) M else cbind(pad, M)
  X0 <- X; X0[is.na(X0)] <- 0
  cs <- t(apply(cbind(0, X0), 1, cumsum))
  cn <- t(apply(cbind(0, !is.na(X)), 1, cumsum))
  nc <- ncol(X); idx <- seq_len(nc); lo <- pmax(0, idx - k)
  s <- cs[, idx + 1, drop = FALSE] - cs[, lo + 1, drop = FALSE]
  n <- cn[, idx + 1, drop = FALSE] - cn[, lo + 1, drop = FALSE]
  out <- s / n
  out[n == 0] <- NA_real_
  if (!is.null(pad)) out <- out[, -(seq_len(ncol(pad))), drop = FALSE]
  out
}

#' Live fuel moisture (%) from GSI: `lfm$min` below green-up, rising linearly
#' to `lfm$max` at GSI 1
gsi_to_lfm <- function(gsi, greenup, lfm) {
  f <- (gsi - greenup) / (1 - greenup)
  f[] <- pmin(1, pmax(0, f))
  lfm$min + f * (lfm$max - lfm$min)
}

#' Smoothed GSI for one year, written as gsi_{year}.tif (one layer per day)
#'
#' @param files named list from gridmet_year_files() for this year (tmmn, vpd)
#' @param prev_files the same for the previous year, or NULL (pads the window)
compute_gsi_year <- function(files, prev_files, year, gcfg, out_dir) {
  ensure_dir(out_dir)
  f <- file.path(out_dir, sprintf("gsi_%d.tif", year))
  tn <- terra::rast(files$tmmn); vp <- terra::rast(files$vpd)
  lat <- terra::yFromCell(tn, seq_len(terra::ncell(tn)))
  doy_of <- function(r) as.integer(format(terra::time(r), "%j"))
  g <- gsi_daily(k_to_c(terra::values(tn)), terra::values(vp), lat, doy_of(tn), gcfg)
  k <- gcfg$window_days
  pad <- NULL
  if (!is.null(prev_files) && k > 1) {
    ptn <- terra::rast(prev_files$tmmn); pvp <- terra::rast(prev_files$vpd)
    keep <- seq(terra::nlyr(ptn) - k + 2, terra::nlyr(ptn))
    pad <- gsi_daily(k_to_c(terra::values(ptn[[keep]])), terra::values(pvp[[keep]]),
                     lat, doy_of(ptn)[keep], gcfg)
  }
  G <- trailing_mean(g, k, pad)
  r <- terra::rast(tn); terra::values(r) <- G
  names(r) <- names(tn); terra::time(r) <- terra::time(tn)
  terra::writeRaster(r, f, overwrite = TRUE, datatype = "FLT4S",
                     gdal = c("COMPRESS=DEFLATE", "PREDICTOR=3"))
  f
}

#' Zero out in-prescription cell-days where herbaceous fuels are green
#'
#' @param cls integer matrix [cell, day] from classify_rx()
#' @param gsi numeric matrix [cell, day] (smoothed GSI); NA leaves cls unchanged
apply_green_screen <- function(cls, gsi, gcfg) {
  if (!isTRUE(gcfg$enabled)) return(cls)
  herb <- gsi_to_lfm(gsi, gcfg$greenup_gsi, gcfg$herb_lfm)
  green <- !is.na(herb) & herb >= gcfg$max_herb_lfm - 1e-9
  cls[green & !is.na(cls)] <- 0L
  cls
}

#' Herbaceous / woody live fuel moisture on modelled burn days
#'
#' Treatable-weighted mean GSI over the cells of each unit on each of its burn
#' days, converted to live fuel moisture and weighted by the unit's annual need
#' (as in burn_season_compare). Returns the overall value and one row per month.
#' @param gsi_files one gsi_{year}.tif per year; @param W weights [unit, cell]
burn_day_live_moisture <- function(gsi_files, W, daily, rx_target, rollup_cfg, gcfg) {
  loadNamespace("Matrix")
  W <- W[Matrix::rowSums(W) > 0, , drop = FALSE]
  ids <- as.integer(rownames(W))
  afn <- rx_target$afn_ac[match(ids, rx_target$project_id)]; afn[is.na(afn)] <- 0
  daily$bd <- flag_burn_days(daily, rollup_cfg)
  num <- matrix(0, 12, 2); den <- numeric(12)
  for (f in gsi_files) {
    r <- terra::rast(f); dates <- terra::time(r)
    g <- weighted_share(W, terra::values(r))           # [unit, day] mean GSI
    d <- daily[daily$date %in% dates & daily$bd %in% 1, c("project_id", "date")]
    if (!nrow(d)) next
    i <- match(d$project_id, ids); j <- match(d$date, dates)
    ok <- !is.na(i) & !is.na(j) & !is.na(g[cbind(i, j)])
    gg <- g[cbind(i[ok], j[ok])]; w <- afn[i[ok]]; m <- as.integer(format(d$date[ok], "%m"))
    herb <- gsi_to_lfm(gg, gcfg$greenup_gsi, gcfg$herb_lfm)
    wood <- gsi_to_lfm(gg, gcfg$greenup_gsi, gcfg$woody_lfm)
    num[, 1] <- num[, 1] + as.vector(tapply(c(w * herb, rep(0, 12)), c(m, 1:12), sum))
    num[, 2] <- num[, 2] + as.vector(tapply(c(w * wood, rep(0, 12)), c(m, 1:12), sum))
    den <- den + as.vector(tapply(c(w, rep(0, 12)), c(m, 1:12), sum))
  }
  monthly <- data.frame(month = 1:12, burn_day_weight = den / sum(den),
                        herb_lfm = num[, 1] / den, woody_lfm = num[, 2] / den)
  overall <- data.frame(month = NA_integer_, burn_day_weight = 1,
                        herb_lfm = sum(num[, 1]) / sum(den), woody_lfm = sum(num[, 2]) / sum(den))
  rbind(overall, monthly)
}

#' fire_behavior config with the live moisture setting added as a scenario
#' (so rothermel_lookup() computes it alongside L1-L4)
fb_cfg_with_live <- function(fb_cfg, setting) {
  if (!setting$label %in% names(fb_cfg$live_scenarios)) {
    fb_cfg$live_scenarios[[setting$label]] <- list(herb = setting$herb, woody = setting$woody)
  }
  fb_cfg
}

#' Live fuel moisture used for fire behavior
#'
#' fb_cfg$live_mode "fixed" (default): the Scott & Burgan scenario
#' `live_default`. "seasonal": herbaceous and woody moisture on modelled burn
#' days (burn_day_live_moisture()), from the green-up model.
#' @return list(label, herb, woody)
live_moisture_setting <- function(fb_cfg, burn_day_lfm = NULL) {
  mode <- if (is.null(fb_cfg$live_mode)) "fixed" else fb_cfg$live_mode
  if (mode == "fixed") {
    s <- fb_cfg$live_scenarios[[fb_cfg$live_default]]
    return(list(label = fb_cfg$live_default, herb = s$herb, woody = s$woody))
  }
  if (mode != "seasonal") stop("fire_behavior$live_mode must be 'fixed' or 'seasonal'")
  if (is.null(burn_day_lfm)) stop("live_mode 'seasonal' needs burn-day live moisture")
  o <- burn_day_lfm[is.na(burn_day_lfm$month), ]
  list(label = "seasonal", herb = round(o$herb_lfm, 1), woody = round(o$woody_lfm, 1))
}
