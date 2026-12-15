# Burn unit complexity model.
#
# Follows the logic of the NWCG Prescribed Fire Complexity Rating System
# (PMS 424): each element is rated Low / Moderate / High (1 / 2 / 3) and the
# overall rating is generally set by the highest element. Only elements that
# can be mapped from data are used:
#   fuel variability   share of the block in its dominant fuel model
#   terrain            spread (SD) of slope in the block
#   fire intensity     mean flame length under prescription conditions
#   access             mean distance to the nearest road (OpenStreetMap)
#   off-site values    WUI zone (CWiRRZ: direct/indirect exposure, transmission zone)
#   escape potential   share of surrounding burnable area with flames > 8 ft
# Metrics are computed on blocks of ~1,000 acres (the scale of a burn unit);
# every treatable pixel takes the rating of its block. Two intensity
# scenarios (mid, hot) and two combination rules ("max": highest element;
# "two": High needs two or more High elements) are produced; the configured
# pair feeds the unit table.

#' Empty raster whose cells are `fact` x `fact` cells of `ref`, aligned to the
#' top-left corner of `ref` (extended to whole cells on the right/bottom)
coarse_template <- function(ref, fact) {
  nc <- ceiling(terra::ncol(ref) / fact); nr <- ceiling(terra::nrow(ref) / fact)
  e <- terra::ext(ref); rs <- terra::res(ref)
  terra::rast(nrows = nr, ncols = nc, xmin = e$xmin, xmax = e$xmin + nc * fact * rs[1],
              ymax = e$ymax, ymin = e$ymax - nr * fact * rs[2], crs = terra::crs(ref))
}

# ---- inputs ------------------------------------------------------------------

#' 120 m distance (m) to the nearest vehicle road
build_road_distance <- function(roads_file, ref_file, ccfg, out_file) {
  ensure_dir(dirname(out_file))
  ref <- terra::rast(ref_file)
  r <- coarse_template(ref, ccfg$road_cell_m / terra::res(ref)[1])
  roads <- terra::vect(roads_file)
  roads <- terra::project(roads, terra::crs(r))
  rr <- terra::rasterize(roads, r, field = 1, touches = TRUE, background = NA)
  d <- terra::distance(rr)
  names(d) <- "road_m"
  terra::writeRaster(d, out_file, overwrite = TRUE, datatype = "FLT4S",
                     gdal = c("COMPRESS=DEFLATE", "PREDICTOR=3"))
  out_file
}

#' 30 m WUI class raster: 1 = direct or indirect exposure, 2 = wildfire
#' transmission zone, 0 = other (CWiRRZ values 1-2, 3-7, and 0/8/9)
build_wui_class_raster <- function(wui_cfg, treat_file, out_file, tmp_dir) {
  ensure_dir(dirname(out_file)); ensure_dir(tmp_dir)
  ref <- terra::rast(treat_file)
  if (!isTRUE(wui_cfg$enabled)) {
    z <- terra::ifel(is.na(ref), NA, 0L)
  } else {
    r <- terra::rast(wui_cfg$path)
    r <- terra::crop(r, terra::project(terra::as.polygons(terra::ext(ref), crs = terra::crs(ref)),
                                       terra::crs(r)), snap = "out")
    m <- terra::classify(r, cbind(c(1, 2, 3:7), c(1, 1, rep(2, 5))), others = 0L)
    z <- if (terra::compareGeom(m, ref, stopOnError = FALSE)) m else
      terra::project(m, ref, method = "near", filename = file.path(tmp_dir, "wui_cls_aligned.tif"),
                     overwrite = TRUE, datatype = "INT1U")
  }
  names(z) <- "wui_class"
  terra::writeRaster(z, out_file, overwrite = TRUE, datatype = "INT1U", gdal = "COMPRESS=DEFLATE")
  out_file
}

#' Flame length (ft) for ALL cells with a burnable fuel model, mid and hot
#' scenarios (not only treatable cells), for the surrounding-fuels element
rx_flame_all_raster <- function(fuels_vrt, band_names, lookup, fb_cfg, out_file,
                                live = fb_cfg$live_default) {
  ensure_dir(dirname(out_file))
  fu <- terra::rast(fuels_vrt); names(fu) <- band_names
  tabs <- list(fl_mid = fb_table(lookup, "mid", live, "flame_ft"),
               fl_hot = fb_table(lookup, "hot", live, "flame_ft"))
  fun <- function(f, s) {
    out <- matrix(NA_real_, length(f), length(tabs))
    ok <- which(!is.na(f))
    if (length(ok)) {
      sp <- slope_deg_to_pct(s[ok])
      for (k in seq_along(tabs)) out[ok, k] <- interp_fb(f[ok], sp, tabs[[k]])
    }
    out
  }
  terra::lapp(c(fu[["fbfm40"]], fu[["slope"]]), fun = fun, filename = out_file, overwrite = TRUE,
              wopt = list(datatype = "FLT4S", names = names(tabs),
                          gdal = c("COMPRESS=DEFLATE", "PREDICTOR=3")))
  out_file
}

# ---- block metrics -----------------------------------------------------------

#' Share of non-NA values taken by the most common value
dominant_share <- function(x, ...) {
  x <- x[!is.na(x)]
  if (!length(x)) return(NA_real_)
  max(tabulate(match(x, unique(x)))) / length(x)
}

#' Block-scale metrics for the complexity model
#'
#' Layers: dom_share, slope_sd (% slope), road_m, wui_di, wui_wtz, flame_mid,
#' flame_hot (ft), esc_mid, esc_hot (share of burnable cells with flames > 8 ft,
#' averaged over the 3 x 3 blocks around each block), treat_cells.
complexity_metrics <- function(fuels_vrt, band_names, burnable_codes, treat_file,
                               wui_class_file, flame_file, road_file, ccfg, out_file) {
  ensure_dir(dirname(out_file))
  fact <- ccfg$block_cells
  treat <- terra::rast(treat_file)
  fu <- terra::rast(fuels_vrt); names(fu) <- band_names
  wui <- terra::rast(wui_class_file); fl <- terra::rast(flame_file)
  if (!all(vapply(list(fu, wui, fl), terra::compareGeom, logical(1), y = treat,
                  stopOnError = FALSE))) stop("complexity inputs are on different grids")
  fbfm <- terra::classify(fu[["fbfm40"]], cbind(burnable_codes, burnable_codes), others = NA)
  slope_pct <- tan(fu[["slope"]] * pi / 180) * 100
  agg <- function(x, f) terra::aggregate(x, fact = fact, fun = f, na.rm = TRUE)
  m <- list(
    dom_share = terra::aggregate(fbfm, fact = fact, fun = dominant_share),
    slope_sd = agg(slope_pct, "sd"),
    wui_di = agg(wui == 1, "mean"),
    wui_wtz = agg(wui == 2, "mean"),
    flame_mid = agg(fl[["fl_mid"]], "mean"),
    flame_hot = agg(fl[["fl_hot"]], "mean"),
    esc_mid = agg(terra::ifel(is.na(fl[["fl_mid"]]), NA, fl[["fl_mid"]] > 8), "mean"),
    esc_hot = agg(terra::ifel(is.na(fl[["fl_hot"]]), NA, fl[["fl_hot"]] > 8), "mean"),
    treat_cells = agg(treat == 1, "sum"))
  blk <- m$dom_share
  rd <- terra::rast(road_file)
  rfact <- fact / (terra::res(rd)[1] / terra::res(treat)[1])
  if (abs(rfact - round(rfact)) > 1e-9) stop("block size must be a multiple of the road raster cell")
  m$road_m <- terra::aggregate(rd, fact = round(rfact), fun = "mean", na.rm = TRUE)
  if (!terra::compareGeom(m$road_m, blk, stopOnError = FALSE)) {
    m$road_m <- terra::resample(m$road_m, blk, method = "near")
  }
  for (k in c("esc_mid", "esc_hot")) {
    m[[k]] <- terra::focal(m[[k]], w = 3, fun = "mean", na.rm = TRUE)
  }
  s <- terra::rast(m[c("dom_share", "slope_sd", "road_m", "wui_di", "wui_wtz", "flame_mid",
                       "flame_hot", "esc_mid", "esc_hot", "treat_cells")])
  names(s) <- c("dom_share", "slope_sd", "road_m", "wui_di", "wui_wtz", "flame_mid",
                "flame_hot", "esc_mid", "esc_hot", "treat_cells")
  terra::writeRaster(s, out_file, overwrite = TRUE, datatype = "FLT4S",
                     gdal = c("COMPRESS=DEFLATE", "PREDICTOR=3"))
  out_file
}

# ---- ratings ------------------------------------------------------------------

#' Rating 1/2/3 from ascending breaks; a value equal to a break takes the lower
#' rating (<= semantics). NA stays NA.
rate_ascending <- function(x, breaks) {
  r <- findInterval(x, sort(breaks), left.open = TRUE) + 1L
  r[is.na(x)] <- NA_integer_
  r
}

#' Rating from a quantity where larger values mean LOWER complexity (e.g. the
#' dominant-fuel share): breaks c(0.5, 0.75) -> <0.5 High, 0.5-0.75 Moderate,
#' >= 0.75 Low
rate_descending <- function(x, breaks) {
  r <- 3L - findInterval(x, sort(breaks))
  r[is.na(x)] <- NA_integer_
  r
}

#' Off-site values rating: High where direct or indirect exposure covers at
#' least `di_min` of the block; Moderate where transmission zone covers at
#' least `wtz_min`; otherwise Low
rate_wui <- function(di, wtz, di_min, wtz_min) {
  r <- ifelse(di >= di_min, 3L, ifelse(wtz >= wtz_min, 2L, 1L))
  r[is.na(di) | is.na(wtz)] <- NA_integer_
  r
}

#' Element ratings for a metrics data.frame
rate_blocks <- function(m, cut) {
  data.frame(
    r_fuel = rate_descending(m$dom_share, cut$fuel_dominant_share),
    r_terrain = rate_ascending(m$slope_sd, cut$slope_sd_pct),
    r_access = rate_ascending(m$road_m, cut$road_dist_m),
    r_wui = rate_wui(m$wui_di, m$wui_wtz, cut$wui_direct_share, cut$wui_transmission_share),
    r_flame_mid = rate_ascending(m$flame_mid, cut$flame_ft),
    r_flame_hot = rate_ascending(m$flame_hot, cut$flame_ft),
    r_escape_mid = rate_ascending(m$esc_mid, cut$escape_share_gt8ft),
    r_escape_hot = rate_ascending(m$esc_hot, cut$escape_share_gt8ft))
}

#' Combine element ratings (rows = blocks, columns = elements)
#'
#' rule "max": the highest element sets the rating (NWCG logic).
#' rule "two": High needs two or more High elements; Moderate if exactly one
#' High or any Moderate; otherwise Low. All-NA rows stay NA.
combine_ratings <- function(R, rule = c("max", "two")) {
  rule <- match.arg(rule)
  R <- as.matrix(R)
  has <- rowSums(!is.na(R)) > 0
  out <- rep(NA_integer_, nrow(R))
  if (rule == "max") {
    out[has] <- as.integer(do.call(pmax, c(as.data.frame(R[has, , drop = FALSE]), na.rm = TRUE)))
  } else {
    nh <- rowSums(R == 3, na.rm = TRUE); nm <- rowSums(R == 2, na.rm = TRUE)
    v <- ifelse(nh >= 2, 3L, ifelse(nh == 1 | nm >= 1, 2L, 1L))
    out[has] <- v[has]
  }
  out
}

#' Overall ratings for the two scenarios and two rules from element ratings
overall_ratings <- function(r) {
  els <- function(s) cbind(r$r_fuel, r$r_terrain, r$r_access, r$r_wui,
                           r[[paste0("r_flame_", s)]], r[[paste0("r_escape_", s)]])
  out <- list()
  for (s in c("mid", "hot")) for (rule in c("max", "two")) {
    out[[paste0("cx_", s, "_", rule)]] <- combine_ratings(els(s), rule)
  }
  as.data.frame(out)
}

#' Ratings raster (blocks) from the metrics raster and the configured cutoffs
complexity_ratings <- function(metrics_file, ccfg, out_file) {
  ensure_dir(dirname(out_file))
  s <- terra::rast(metrics_file)
  v <- as.data.frame(terra::values(s))
  r <- rate_blocks(v, ccfg$cutoffs)
  o <- overall_ratings(r)
  all <- cbind(r, o)
  out <- terra::rast(s, nlyrs = ncol(all))
  terra::values(out) <- as.matrix(all)
  names(out) <- names(all)
  terra::writeRaster(out, out_file, overwrite = TRUE, datatype = "INT1U", NAflag = 255,
                     gdal = "COMPRESS=DEFLATE")
  out_file
}

# ---- summaries ----------------------------------------------------------------

complexity_labels <- c(`1` = "low", `2` = "medium", `3` = "high")

#' Share of each block covered by the analysis units (subfiresheds). The metrics
#' cover the whole treatable raster, so blocks outside the units are down-weighted.
project_block_cover <- function(projects, metrics_file) {
  tmpl <- terra::rast(metrics_file)[[1]]
  v <- terra::vect(sf::st_geometry(projects))
  cv <- terra::values(terra::rasterize(terra::project(v, terra::crs(tmpl)), tmpl, cover = TRUE,
                                       background = 0))[, 1]
  cv[is.na(cv)] <- 0
  cv
}

#' Treatable acres by element rating (blocks weighted by treatable cells)
complexity_element_summary <- function(metrics_file, ratings_file, projects = NULL) {
  tc <- terra::values(terra::rast(metrics_file)[["treat_cells"]])[, 1]
  if (!is.null(projects)) tc <- tc * project_block_cover(projects, metrics_file)
  r <- as.data.frame(terra::values(terra::rast(ratings_file)))
  w <- tc * pixel_acres(30)
  rows <- lapply(names(r), function(nm) {
    ok <- !is.na(r[[nm]]) & !is.na(w) & w > 0
    a <- tapply(w[ok], factor(r[[nm]][ok], levels = 1:3), sum); a[is.na(a)] <- 0
    data.frame(layer = nm, rating = unname(complexity_labels[as.character(1:3)]),
               acres = as.numeric(a), share = as.numeric(a) / sum(a))
  })
  do.call(rbind, rows)
}

#' Block metric distributions among blocks with treatable area (weighted
#' quantiles by treatable cells), used to choose cutoffs
complexity_metric_quantiles <- function(metrics_file, probs = c(.1, .25, .333, .5, .667, .75, .9)) {
  s <- terra::rast(metrics_file)
  v <- as.data.frame(terra::values(s))
  v <- v[!is.na(v$treat_cells) & v$treat_cells > 0, ]
  wq <- function(x, w, p) {
    ok <- !is.na(x); x <- x[ok]; w <- w[ok]
    o <- order(x); x <- x[o]; cw <- cumsum(w[o]) / sum(w)
    vapply(p, function(pp) x[which(cw >= pp)[1]], numeric(1))
  }
  cols <- setdiff(names(v), "treat_cells")
  out <- sapply(cols, function(cn) wq(v[[cn]], v$treat_cells, probs))
  out <- data.frame(quantile = probs, out, check.names = FALSE)
  out
}

# ---- patches -------------------------------------------------------------------

complexity_combos <- c("mid_max", "hot_max", "mid_two", "hot_two")

#' Per-patch cell counts by complexity class, split by WUI pool
#'
#' @param cx matrix [cells x combos] of ratings 1/2/3 (NA allowed), column names
#'   cx_<scenario>_<rule>
#' @param wui 0/1 vector; pool "w" = WUI cells, "n" = other cells
patch_complexity <- function(cx, wui, ok, ids) {
  out <- list()
  w1 <- ifelse(is.na(wui[ok]), 0, wui[ok] == 1)
  for (cb in complexity_combos) {
    x <- cx[ok, paste0("cx_", cb)]
    for (pool in c("w", "n")) {
      inpool <- if (pool == "w") w1 == 1 else w1 == 0
      for (k in 1:3) {
        out[[sprintf("cells_cx_%s_%s_%d", cb, pool, k)]] <-
          as.vector(rowsum(as.numeric(!is.na(x) & x == k & inpool), ids))
      }
    }
  }
  as.data.frame(out)
}

#' Treatable acres by complexity class, owner group, WUI pool and scenario/rule
#' combination, summed from the patch table's ac_cx_<combo>_<w|n>_<1..3> columns
complexity_class_acres <- function(patches) {
  cols <- grep("^ac_cx_", names(patches), value = TRUE)
  rows <- lapply(cols, function(cn) {
    m <- regmatches(cn, regexec("^ac_cx_(.+)_([wn])_([123])$", cn))[[1]]
    a <- tapply(patches[[cn]], patches$owner_group, sum, na.rm = TRUE)
    data.frame(combo = m[2], pool = ifelse(m[3] == "w", "WUI", "non-WUI"),
               complexity = unname(complexity_labels[m[4]]),
               owner_group = names(a), acres = as.numeric(a))
  })
  out <- do.call(rbind, rows)
  tot <- stats::aggregate(acres ~ combo + pool + owner_group, out, sum)
  names(tot)[4] <- "pool_acres"
  out <- merge(out, tot, by = c("combo", "pool", "owner_group"))
  out$share <- ifelse(out$pool_acres > 0, out$acres / out$pool_acres, NA_real_)
  out[order(out$combo, out$pool, out$owner_group, out$complexity), ]
}
