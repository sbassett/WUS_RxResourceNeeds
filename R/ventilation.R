# Ventilation (smoke dispersion) screen, following the New Mexico Smoke
# Management Program, Appendix E (SMP II): burning is allowed only when the
# ventilation index (mixing height in feet x transport wind in knots) is
# "Good" or better, >= 60,000 knot-feet. Transport wind is the average of the
# surface and ridgetop (~10,000 ft MSL) wind speeds.
#
# The rule uses NWS fire-weather forecasts, which are not archived as a gridded
# record, so the screen uses the North American Regional Reanalysis (NARR,
# 32 km, 3-hourly; NOAA PSL THREDDS) at one afternoon hour:
#   mixing height  = NARR planetary boundary layer height (m above model terrain)
#   transport wind = mean of 10 m and 700 hPa wind speeds
# Each gridMET cell takes its nearest NARR cell.

kt_per_m_s <- 1.943844
ft_per_m_vent <- 3.28084

#' NARR x / y index box covering a lon/lat bbox, widened by `margin` cells
narr_box <- function(bbox, vcfg, margin = 1L) {
  u <- paste0(vcfg$base_url, "monolevel/hpbl.2000.nc")
  nc <- with_retry(function() ncdf4::nc_open(u)); on.exit(ncdf4::nc_close(nc))
  lat <- ncdf4::ncvar_get(nc, "lat"); lon <- ncdf4::ncvar_get(nc, "lon")
  ix <- which(lon >= bbox[1] & lon <= bbox[3] & lat >= bbox[2] & lat <= bbox[4], arr.ind = TRUE)
  if (!nrow(ix)) stop("no NARR cells inside the study bbox")
  x <- range(ix[, 1]) + c(-margin, margin); y <- range(ix[, 2]) + c(-margin, margin)
  x <- pmin(pmax(x, 1), nrow(lat)); y <- pmin(pmax(y, 1), ncol(lat))
  core <- list(x = range(ix[, 1]), y = range(ix[, 2]))
  list(x = x, y = y, core = core)
}

#' Read one NARR variable for the box at `hour_utc` each day
#' @return list(a = array [x, y, day], date)
read_narr <- function(path, var, box, vcfg, level = NULL) {
  with_retry(function() {
    nc <- ncdf4::nc_open(paste0(vcfg$base_url, path)); on.exit(ncdf4::nc_close(nc))
    nt <- nc$dim$time$len
    hrs <- as.POSIXct(ncdf4::ncvar_get(nc, "time") * 3600, origin = "1800-01-01", tz = "UTC")
    it <- which(as.integer(format(hrs, "%H")) == vcfg$hour_utc)
    nx <- diff(box$x) + 1; ny <- diff(box$y) + 1
    a <- if (is.null(level)) {
      ncdf4::ncvar_get(nc, var, start = c(box$x[1], box$y[1], 1), count = c(nx, ny, nt), collapse_degen = FALSE)
    } else {
      li <- which(nc$dim$level$vals == level)
      if (length(li) != 1) stop("NARR level ", level, " not found in ", path)
      a4 <- ncdf4::ncvar_get(nc, var, start = c(box$x[1], box$y[1], li, 1), count = c(nx, ny, 1, nt),
                             collapse_degen = FALSE)
      array(a4, c(nx, ny, nt))
    }
    list(a = a[, , it, drop = FALSE], date = as.Date(hrs[it]))
  })
}

#' Fetch one year of NARR afternoon PBL height and wind speeds (cached RDS)
#'
#' A cached file is reused if its box covers the study bbox (`box$core`).
fetch_narr_year <- function(year, box, vcfg) {
  ensure_dir(vcfg$cache_dir)
  f <- file.path(vcfg$cache_dir, sprintf("narr%02dz_%d.rds", vcfg$hour_utc, year))
  if (file.exists(f)) {
    z <- try(readRDS(f), silent = TRUE)
    if (!inherits(z, "try-error") && !is.null(z$box) &&
        z$box$x[1] <= box$core$x[1] && z$box$x[2] >= box$core$x[2] &&
        z$box$y[1] <= box$core$y[1] && z$box$y[2] >= box$core$y[2] &&
        length(z$date) == days_in_year(year)) return(f)
  }
  h <- read_narr(sprintf("monolevel/hpbl.%d.nc", year), "hpbl", box, vcfg)
  u10 <- read_narr(sprintf("monolevel/uwnd.10m.%d.nc", year), "uwnd", box, vcfg)$a
  v10 <- read_narr(sprintf("monolevel/vwnd.10m.%d.nc", year), "vwnd", box, vcfg)$a
  lv <- vcfg$ridgetop_hpa
  u7 <- lapply(1:12, function(m) read_narr(sprintf("pressure/uwnd.%d%02d.nc", year, m), "uwnd", box, vcfg, lv)$a)
  v7 <- lapply(1:12, function(m) read_narr(sprintf("pressure/vwnd.%d%02d.nc", year, m), "vwnd", box, vcfg, lv)$a)
  cat3 <- function(l) array(unlist(l), c(dim(l[[1]])[1:2], sum(vapply(l, function(z) dim(z)[3], 1))))
  u7 <- cat3(u7); v7 <- cat3(v7)
  if (dim(u7)[3] != length(h$date)) stop("NARR ", year, ": pressure-level days do not match monolevel days")
  g <- narr_grid(box, vcfg)
  saveRDS(list(date = h$date, hpbl = h$a, ws10 = sqrt(u10^2 + v10^2), ws700 = sqrt(u7^2 + v7^2),
               box = box[c("x", "y")], lat = g$lat, lon = g$lon), f)
  f
}

#' NARR cell latitudes / longitudes for the box
narr_grid <- function(box, vcfg) {
  nc <- with_retry(function() ncdf4::nc_open(paste0(vcfg$base_url, "monolevel/hpbl.2000.nc")))
  on.exit(ncdf4::nc_close(nc))
  lat <- ncdf4::ncvar_get(nc, "lat"); lon <- ncdf4::ncvar_get(nc, "lon")
  list(lat = lat[box$x[1]:box$x[2], box$y[1]:box$y[2]], lon = lon[box$x[1]:box$x[2], box$y[1]:box$y[2]])
}

#' Ventilation index (knot-feet) from mixing height (m) and surface / ridgetop
#' wind speeds (m/s): mixing height (ft) x mean of the two wind speeds (kt)
ventilation_index <- function(hpbl_m, ws_surface, ws_ridgetop) {
  hpbl_m * ft_per_m_vent * (ws_surface + ws_ridgetop) / 2 * kt_per_m_s
}

#' NM SMP ventilation category for index values (knot-feet)
ventilation_category <- function(vi) {
  cut(vi, c(-Inf, 40000, 60000, 1e5, 1.5e5, Inf), right = FALSE,
      labels = c("Poor", "Fair", "Good", "Very Good", "Excellent"))
}

#' Index of the nearest point in (plon, plat) for each (lon, lat)
nearest_index <- function(lon, lat, plon, plat) {
  vapply(seq_along(lon), function(i) {
    which.min(((plon - lon[i]) * cos(lat[i] * pi / 180))^2 + (plat - lat[i])^2)
  }, 1L)
}

#' Daily ventilation index on the gridMET grid for one year, written as
#' vent_{year}.tif (knot-feet, one layer per day, dates as layer times)
ventilation_year <- function(narr_file, gm_template_file, year, out_dir) {
  ensure_dir(out_dir)
  f <- file.path(out_dir, sprintf("vent_%d.tif", year))
  z <- readRDS(narr_file)
  tm <- terra::rast(gm_template_file)
  xy <- terra::xyFromCell(tm, seq_len(terra::ncell(tm)))
  nn <- nearest_index(xy[, 1], xy[, 2], as.vector(z$lon), as.vector(z$lat))
  flat <- function(a) matrix(a, prod(dim(a)[1:2]), dim(a)[3])
  vi <- ventilation_index(flat(z$hpbl), flat(z$ws10), flat(z$ws700))[nn, , drop = FALSE]
  dates <- seq(as.Date(sprintf("%d-01-01", year)), as.Date(sprintf("%d-12-31", year)), by = "day")
  out <- matrix(NA_real_, nrow(vi), length(dates))
  j <- match(z$date, dates); out[, j[!is.na(j)]] <- vi[, !is.na(j)]
  r <- terra::rast(tm, nlyrs = length(dates)); terra::values(r) <- out
  names(r) <- format(dates); terra::time(r) <- dates
  terra::writeRaster(r, f, overwrite = TRUE, datatype = "FLT4S",
                     gdal = c("COMPRESS=DEFLATE", "PREDICTOR=3"))
  f
}

#' Share of treatable cell-days in each ventilation category, by month
#' (treatable-area weighted, all days)
ventilation_summary <- function(vent_files, W) {
  loadNamespace("Matrix")
  w <- Matrix::colSums(W); keep <- which(w > 0); w <- w[keep]
  levs <- levels(ventilation_category(0))
  acc <- matrix(0, 12, length(levs), dimnames = list(1:12, levs))
  for (f in vent_files) {
    r <- terra::rast(f); vi <- terra::values(r)[keep, , drop = FALSE]
    m <- as.integer(format(terra::time(r), "%m"))
    for (k in seq_along(levs)) {
      ck <- matrix(ventilation_category(vi) == levs[k], nrow(vi)); ck[is.na(ck)] <- FALSE
      acc[, k] <- acc[, k] + as.vector(tapply(c(as.vector(crossprod(w, ck * 1)), rep(0, 12)), c(m, 1:12), sum))
    }
  }
  out <- data.frame(month = 1:12, acc / rowSums(acc), check.names = FALSE)
  out$good_or_better <- rowSums(out[, c("Good", "Very Good", "Excellent")])
  out
}

#' Zero out in-prescription cell-days with ventilation below `min_vi`
#' (NA ventilation leaves the cell-day unchanged)
apply_ventilation_screen <- function(cls, vi, vcfg) {
  if (!isTRUE(vcfg$enabled)) return(cls)
  poor <- !is.na(vi) & vi < vcfg$min_vi_kt_ft
  cls[poor & !is.na(cls)] <- 0L
  cls
}
