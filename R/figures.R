# Figures. Each function writes a PNG and returns its path.

save_fig <- function(p, file, width = 8, height = 6) {
  ensure_dir(dirname(file))
  ggplot2::ggsave(file, p, width = width, height = height, dpi = 150, bg = "white")
  file
}

rast_df <- function(r, name = "value") {
  d <- terra::as.data.frame(r, xy = TRUE, na.rm = TRUE)
  names(d)[3] <- name
  d
}

fig_project_areas <- function(projects, state, file) {
  p <- ggplot2::ggplot() +
    ggplot2::geom_sf(data = projects, fill = "grey90", color = "grey50", linewidth = 0.1) +
    ggplot2::geom_sf(data = state, fill = NA, color = "black", linewidth = 0.6) +
    ggplot2::labs(title = sprintf("Fireshed Registry subfiresheds intersecting %s (n = %d)",
                                  state$STUSPS, nrow(projects))) +
    ggplot2::theme_minimal()
  save_fig(p, file)
}

fig_raster_map <- function(r, state, title, fill_lab, file, option = "viridis",
                           limits = NULL) {
  d <- rast_df(r)
  st <- sf::st_transform(state, terra::crs(r))
  p <- ggplot2::ggplot() +
    ggplot2::geom_raster(data = d, ggplot2::aes(.data$x, .data$y, fill = .data$value)) +
    ggplot2::geom_sf(data = st, fill = NA, color = "black", linewidth = 0.4) +
    ggplot2::scale_fill_viridis_c(option = option, limits = limits) +
    ggplot2::labs(title = title, fill = fill_lab, x = NULL, y = NULL) +
    ggplot2::theme_minimal()
  save_fig(p, file)
}

fig_weather_day <- function(gm_files, date, state, out_dir) {
  i <- function(f) which(terra::time(terra::rast(f)) == as.Date(date))
  tx <- terra::rast(gm_files$tmmx); tx <- k_to_c(tx[[i(gm_files$tmmx)]])
  rh <- terra::rast(gm_files$rmin); rh <- rh[[i(gm_files$rmin)]]
  c(fig_raster_map(tx, state, paste("gridMET Tmax", date), "degC",
                   file.path(out_dir, "gridmet_tmax_demo.png"), "inferno"),
    fig_raster_map(rh, state, paste("gridMET RHmin", date), "%",
                   file.path(out_dir, "gridmet_rhmin_demo.png"), "mako"))
}

fig_fm1 <- function(fm1_file, gm_files, date, state, out_dir) {
  f1 <- terra::rast(fm1_file)
  m <- fig_raster_map(f1[[which(terra::time(f1) == as.Date(date))]], state,
                      paste("NFDRS 1-hr fuel moisture", date), "%",
                      file.path(out_dir, "nfdrs_fm1_demo.png"), "cividis")
  # time series at the cell with the median FM1 on the demo date
  f100 <- terra::rast(gm_files$fm100)
  v <- terra::values(f1[[which(terra::time(f1) == as.Date(date))]])[, 1]
  cell <- which(!is.na(v))[which.min(abs(v[!is.na(v)] - stats::median(v, na.rm = TRUE)))]
  d <- data.frame(date = terra::time(f1),
                  FM1 = as.numeric(terra::values(f1)[cell, ]),
                  FM100 = as.numeric(terra::values(f100)[cell, ]))
  d <- tidyr::pivot_longer(d, -date, names_to = "var", values_to = "pct")
  xy <- terra::xyFromCell(f1, cell)
  p <- ggplot2::ggplot(d, ggplot2::aes(.data$date, .data$pct, color = .data$var)) +
    ggplot2::geom_line(linewidth = 0.4) +
    ggplot2::labs(title = sprintf("FM1 (NFDRS) vs gridMET FM100 at %.2f, %.2f", xy[1], xy[2]),
                  x = NULL, y = "fuel moisture (%)", color = NULL) +
    ggplot2::theme_minimal()
  c(m, save_fig(p, file.path(out_dir, "nfdrs_fm1_vs_fm100.png"), 9, 4))
}

fig_waf <- function(waf_file, state, out_dir) {
  w <- terra::rast(waf_file, lyrs = "waf")
  m <- fig_raster_map(w, state, "Wind adjustment factor (Andrews 2012), modal FBFM40",
                      "WAF", file.path(out_dir, "waf_map.png"), "plasma")
  d <- rast_df(w, "waf")
  p <- ggplot2::ggplot(d, ggplot2::aes(.data$waf)) +
    ggplot2::geom_histogram(bins = 50, fill = "steelblue") +
    ggplot2::labs(title = "WAF per gridMET cell", x = "WAF", y = "cells") +
    ggplot2::theme_minimal()
  c(m, save_fig(p, file.path(out_dir, "waf_hist.png"), 6, 4))
}

fig_inrx_days <- function(inrx_file, state, out_dir) {
  r <- terra::rast(inrx_file)
  yr <- format(terra::time(r)[1], "%Y")
  s <- terra::app(r, sum)
  fig_raster_map(s, state, paste("In-prescription days per pixel,", yr), "days",
                 file.path(out_dir, sprintf("inrx_days_%s.png", yr)))
}

fig_treatable <- function(frac_file, state, out_dir) {
  fig_raster_map(terra::rast(frac_file), state, "Treatable (target) fraction per gridMET cell",
                 "fraction", file.path(out_dir, "treatable_fraction.png"), "viridis", c(0, 1))
}

fig_project_choropleth <- function(projects, values, col, title, lab, file,
                                   trans = "identity") {
  x <- merge(projects, values[, c("project_id", col)], by = "project_id", all.x = TRUE)
  p <- ggplot2::ggplot(x) +
    ggplot2::geom_sf(ggplot2::aes(fill = .data[[col]]), color = NA) +
    ggplot2::scale_fill_viridis_c(trans = trans, na.value = "grey85") +
    ggplot2::labs(title = title, fill = lab) +
    ggplot2::theme_minimal()
  save_fig(p, file)
}

fig_rx_share_ts <- function(daily, annual, project_id, out_dir, rule = 0.5) {
  d <- daily[daily$project_id == project_id, ]
  r <- burn_day_rule(rule)
  if (r$rule == "acres") {
    d$y <- d$rx_acres; cut <- r$acres
    ttl <- "Daily in-Rx treatable acres"; ylab <- "acres in prescription"
  } else {
    d$y <- d$rx_share; cut <- r$share
    ttl <- "Daily rx_share"; ylab <- "share of target area in Rx"
  }
  p1 <- ggplot2::ggplot(d, ggplot2::aes(.data$date, .data$y)) +
    ggplot2::geom_line(linewidth = 0.3) +
    ggplot2::geom_hline(yintercept = cut, linetype = 2, color = "red") +
    ggplot2::labs(title = paste0(ttl, ", unit ", project_id), x = NULL,
                  y = ylab, subtitle = paste("dashed line = burn-day cutoff", cut)) +
    ggplot2::theme_minimal()
  a <- annual[annual$project_id == project_id, ]
  p2 <- ggplot2::ggplot(a, ggplot2::aes(factor(.data$year), .data$burn_days)) +
    ggplot2::geom_col(fill = "darkorange") +
    ggplot2::labs(title = paste("Annual burn days, project", project_id), x = NULL,
                  y = "burn days") +
    ggplot2::theme_minimal()
  c(save_fig(p1, file.path(out_dir, "rx_share_timeseries.png"), 9, 4),
    save_fig(p2, file.path(out_dir, "annual_burn_days_example.png"), 6, 4))
}

fig_exceedance <- function(exc, project_id, out_dir) {
  d <- exc[exc$project_id == project_id, ]
  p <- ggplot2::ggplot(d, ggplot2::aes(.data$week, factor(.data$k), fill = .data$p)) +
    ggplot2::geom_tile() +
    ggplot2::scale_fill_viridis_c(limits = c(0, 1)) +
    ggplot2::labs(title = paste("P(>= k burn days in week), project", project_id),
                  x = "week of year", y = "k", fill = "probability") +
    ggplot2::theme_minimal()
  save_fig(p, file.path(out_dir, "weekly_exceedance_example.png"), 9, 3.5)
}

#' Fireshed-level mean pairwise Jaccard, ordered by fireshed centroid latitude
fig_synchrony <- function(sync, projects, out_dir) {
  cen <- suppressWarnings(sf::st_coordinates(sf::st_centroid(
    sf::st_transform(projects, 4326))))
  pr <- data.frame(project_id = projects$project_id, fs = projects$Fireshed_ID,
                   lat = cen[, 2])
  s <- sync
  s$fa <- pr$fs[match(s$project_a, pr$project_id)]
  s$fb <- pr$fs[match(s$project_b, pr$project_id)]
  a <- pmin(s$fa, s$fb); b <- pmax(s$fa, s$fb)
  agg <- stats::aggregate(jaccard ~ a + b, data.frame(a, b, jaccard = s$jaccard), mean)
  agg <- rbind(agg, data.frame(a = agg$b, b = agg$a, jaccard = agg$jaccard))
  fl <- stats::aggregate(lat ~ fs, pr, mean)
  lv <- as.character(fl$fs[order(fl$lat)])
  agg$a <- factor(agg$a, lv); agg$b <- factor(agg$b, lv)
  p <- ggplot2::ggplot(agg, ggplot2::aes(.data$a, .data$b, fill = .data$jaccard)) +
    ggplot2::geom_raster() +
    ggplot2::scale_fill_viridis_c(limits = c(0, 1)) +
    ggplot2::labs(title = "Burn-day synchrony between firesheds (mean subfireshed Jaccard)",
                  subtitle = "Firesheds ordered south to north", x = NULL, y = NULL,
                  fill = "Jaccard") +
    ggplot2::theme_minimal() +
    ggplot2::theme(axis.text = ggplot2::element_blank(), panel.grid = ggplot2::element_blank())
  save_fig(p, file.path(out_dir, "synchrony_firesheds.png"), 8, 7)
}

fig_state_weekly <- function(weekly, out_dir) {
  p <- ggplot2::ggplot(weekly, ggplot2::aes(.data$week)) +
    ggplot2::geom_ribbon(ggplot2::aes(ymin = 0, ymax = .data$p90), fill = "grey80") +
    ggplot2::geom_line(ggplot2::aes(y = .data$mean)) +
    ggplot2::facet_wrap(~resource, scales = "free_y") +
    ggplot2::labs(title = "Statewide daily resource need by week (PLACEHOLDER parameters)",
                  subtitle = "line = mean daily need; band = 90th percentile",
                  x = "week of year", y = "resources per day") +
    ggplot2::theme_minimal()
  save_fig(p, file.path(out_dir, "state_weekly_resource_need.png"), 10, 6)
}

#' Pixel climatology: mean and CV of annual in-Rx days across years
fig_inrx_climatology <- function(inrx_files, state, out_dir) {
  ann <- terra::rast(lapply(inrx_files, function(f) terra::app(terra::rast(f), sum)))
  m <- terra::app(ann, mean)
  cv <- terra::app(ann, function(x) {
    m <- mean(x)
    if (is.na(m) || m <= 0) NA_real_ else stats::sd(x) / m
  })
  yrs <- range(as.integer(sub("\\D*(\\d{4})\\.tif$", "\\1", basename(inrx_files))))
  lab <- sprintf("%d-%d", yrs[1], yrs[2])
  c(fig_raster_map(m, state, paste("Mean annual in-prescription days per pixel,", lab),
                   "days", file.path(out_dir, "inrx_days_mean.png")),
    fig_raster_map(cv, state, paste("Interannual CV of in-prescription days,", lab),
                   "CV", file.path(out_dir, "inrx_days_cv.png"), "magma"))
}

#' Trend in annual burn days (mean across units with target area)
fig_burn_day_trend <- function(annual, out_dir) {
  d <- stats::aggregate(cbind(burn_days, pixel_mean_days) ~ year, annual, mean)
  p <- ggplot2::ggplot(d, ggplot2::aes(.data$year, .data$burn_days)) +
    ggplot2::geom_line() + ggplot2::geom_point(size = 1) +
    ggplot2::geom_smooth(method = "lm", formula = y ~ x, se = TRUE, color = "firebrick") +
    ggplot2::labs(title = "Annual burn days, mean across subfiresheds with target area",
                  x = NULL, y = "burn days") +
    ggplot2::theme_minimal()
  save_fig(p, file.path(out_dir, "burn_days_trend.png"), 8, 4)
}

#' Treatable acres and annual need by landowner group, split WUI / non-WUI
fig_landowner_bars <- function(burn_units, out_dir) {
  d <- stats::aggregate(cbind(area_ac, afn_ac) ~ owner + wui, burn_units, sum)
  d$owner <- factor(d$owner, levels = owner_levels)
  d$wui <- ifelse(d$wui, "WUI", "non-WUI")
  p <- ggplot2::ggplot(d, ggplot2::aes(.data$owner, .data$afn_ac / 1000, fill = .data$wui)) +
    ggplot2::geom_col() +
    ggplot2::scale_fill_manual(values = c(`non-WUI` = "darkgreen", WUI = "darkorange")) +
    ggplot2::labs(title = "Annual planned-Rx need by landowner (PAD-US 4.1)",
                  x = NULL, y = "thousand acres / yr", fill = NULL) +
    ggplot2::theme_minimal()
  save_fig(p, file.path(out_dir, "need_by_landowner.png"), 9, 4.5)
}

#' Modelled vs TWIGS (USFS completed broadcast burns) size distribution
fig_unit_size_compare <- function(cmp, out_dir) {
  d <- rbind(data.frame(size_bin = cmp$size_bin, share = cmp$model_share, source = "model (USFS non-WUI)"),
             data.frame(size_bin = cmp$size_bin, share = cmp$twigs_share, source = "TWIGS completed burns"))
  p <- ggplot2::ggplot(d, ggplot2::aes(.data$size_bin, .data$share, fill = .data$source)) +
    ggplot2::geom_col(position = "dodge") +
    ggplot2::labs(title = "Burn unit sizes: modelled vs past Forest Service burns in NM",
                  subtitle = "share of acres in each size bin", x = "unit size (ac)",
                  y = "share of acres", fill = NULL) +
    ggplot2::theme_minimal() +
    ggplot2::theme(axis.text.x = ggplot2::element_text(angle = 30, hjust = 1))
  save_fig(p, file.path(out_dir, "unit_size_vs_twigs.png"), 9, 4.5)
}

#' Rate of spread by fuel model under cool / mid / hot prescription conditions
fig_fb_lookup <- function(lookup, live, out_dir) {
  d <- lookup[lookup$live == live & lookup$slope_pct == 0, ]
  d$model <- factor(d$model, levels = unique(d$model[order(d$code)]))
  d$scenario <- factor(d$scenario, levels = c("cool", "mid", "hot"))
  p <- ggplot2::ggplot(d, ggplot2::aes(.data$model, .data$ros_chhr, fill = .data$scenario)) +
    ggplot2::geom_col(position = "dodge") +
    ggplot2::scale_y_continuous(trans = scales::pseudo_log_trans(base = 10),
                                breaks = c(0, 1, 10, 100, 1000)) +
    ggplot2::scale_fill_manual(values = c(cool = "steelblue", mid = "goldenrod", hot = "firebrick")) +
    ggplot2::labs(title = sprintf("Rate of spread under prescription conditions (flat, live moisture %s)", live),
                  subtitle = "cool = wettest fuels, no wind; hot = driest fuels, highest wind in the prescription window",
                  x = "fuel model", y = "chains / hr (pseudo-log scale)", fill = NULL) +
    ggplot2::theme_minimal() +
    ggplot2::theme(axis.text.x = ggplot2::element_text(angle = 60, hjust = 1))
  save_fig(p, file.path(out_dir, "rate_of_spread_by_fuel_model.png"), 11, 5)
}

#' How much the live fuel moisture assumption changes hot-end rate of spread
fig_fb_live_sensitivity <- function(lookup, out_dir) {
  d <- lookup[lookup$scenario == "hot" & lookup$slope_pct == 0, ]
  d$model <- factor(d$model, levels = unique(d$model[order(d$code)]))
  d$herb <- c(L1 = "L1 herb cured (30 %)", L2 = "L2 (60 %)", L3 = "L3 (90 %)",
              L4 = "L4 herb green (120 %)")[d$live]
  p <- ggplot2::ggplot(d, ggplot2::aes(.data$model, .data$ros_chhr, color = .data$herb,
                                       group = .data$herb)) +
    ggplot2::geom_point(size = 2) + ggplot2::geom_line(linewidth = 0.3) +
    ggplot2::scale_y_continuous(trans = scales::pseudo_log_trans(base = 10),
                                breaks = c(0, 1, 10, 100, 1000)) +
    ggplot2::scale_color_viridis_d(direction = -1) +
    ggplot2::labs(title = "Hot-end rate of spread depends on live fuel moisture",
                  subtitle = "grass, grass-shrub and shrub models are most sensitive; timber litter and slash are not",
                  x = "fuel model", y = "chains / hr (pseudo-log scale)", color = "live herbaceous moisture") +
    ggplot2::theme_minimal() +
    ggplot2::theme(axis.text.x = ggplot2::element_text(angle = 60, hjust = 1))
  save_fig(p, file.path(out_dir, "rate_of_spread_live_moisture_sensitivity.png"), 11, 5)
}

#' Area-weighted mean of a patch column per subfireshed
project_patch_mean <- function(patches, col) {
  d <- patches[!is.na(patches[[col]]), ]
  num <- tapply(d[[col]] * d$area_ac, d$project_id, sum)
  den <- tapply(d$area_ac, d$project_id, sum)
  data.frame(project_id = as.integer(names(num)), value = as.numeric(num / den))
}

fig_ros_choropleth <- function(projects, patches, out_dir) {
  c(fig_project_choropleth(projects, setNames(project_patch_mean(patches, "ros_hot_chhr"),
                                              c("project_id", "ros_hot")), "ros_hot",
                           "Hot-end rate of spread (area-weighted, treatable area)", "chains/hr",
                           file.path(out_dir, "ros_hot_by_subfireshed.png"), "log10"),
    fig_project_choropleth(projects, setNames(project_patch_mean(patches, "ros_cool_chhr"),
                                              c("project_id", "ros_cool")), "ros_cool",
                           "Cool-end rate of spread (area-weighted, treatable area)", "chains/hr",
                           file.path(out_dir, "ros_cool_by_subfireshed.png"), "log10"))
}

fig_flame_classes <- function(summary, out_dir) {
  s <- stats::aggregate(acres ~ scenario + flame_class, summary, sum)
  s$scenario <- factor(s$scenario, levels = c("cool", "hot"))
  p <- ggplot2::ggplot(s, ggplot2::aes(.data$scenario, .data$acres / 1e6, fill = .data$flame_class)) +
    ggplot2::geom_col() +
    ggplot2::scale_fill_manual(values = c(`0-4 ft` = "#2c7bb6", `4-8 ft` = "#fdae61", `> 8 ft` = "#d7191c")) +
    ggplot2::labs(title = "Treatable area by flame length class under prescription conditions",
                  x = NULL, y = "million acres", fill = "flame length") +
    ggplot2::theme_minimal()
  save_fig(p, file.path(out_dir, "flame_length_classes.png"), 6, 4.5)
}

#' Modelled burn days vs observed (TWIGS) burned acres by month
fig_burn_season <- function(cmp, out_dir) {
  d <- rbind(
    data.frame(month = cmp$month, share = cmp$modeled_share,
               source = "modelled burn days (weighted by need)"),
    data.frame(month = cmp$month, share = cmp$observed_acre_share,
               source = "observed burned acres (TWIGS, Forest Service)"))
  p <- ggplot2::ggplot(d, ggplot2::aes(factor(.data$month, labels = month.abb), .data$share,
                                       fill = .data$source)) +
    ggplot2::geom_col(position = "dodge") +
    ggplot2::scale_y_continuous(labels = function(x) paste0(round(100 * x), "%")) +
    ggplot2::scale_fill_manual(values = c("steelblue", "darkorange")) +
    ggplot2::labs(title = "When burn windows occur in the model vs when New Mexico burns happened",
                  subtitle = "model puts many burn days in the monsoon (Jul-Sep); actual burning is concentrated in Apr-Jun and Oct-Nov",
                  x = NULL, y = "share of year", fill = NULL) +
    ggplot2::theme_minimal() + ggplot2::theme(legend.position = "bottom")
  save_fig(p, file.path(out_dir, "burn_season_modeled_vs_observed.png"), 9.5, 4.8)
}

#' Block complexity map (overall rating, configured scenario and rule) and the
#' share of treatable acres in each class for all four scenario x rule combinations
fig_complexity <- function(ratings_file, metrics_file, projects, class_acres, combo, state, out_dir) {
  ensure_dir(out_dir)
  r <- terra::rast(ratings_file)[[paste0("cx_", combo)]]
  # blocks with no treatable land carry no meaningful rating
  tcov <- terra::rast(metrics_file)[["treat_cells"]]
  terra::values(tcov) <- terra::values(tcov)[, 1] * project_block_cover(projects, metrics_file)
  keep <- terra::values(tcov)[, 1] > 0
  keep[is.na(keep)] <- FALSE
  v <- terra::values(r)[, 1]; v[!keep] <- NA
  terra::values(r) <- v
  f1 <- file.path(out_dir, "complexity_map.png")
  grDevices::png(f1, width = 1400, height = 1400, res = 150)
  terra::plot(r, type = "classes", levels = c("low", "medium", "high"),
              col = c("#4daf4a", "#ffcc00", "#e41a1c"),
              main = sprintf("Burn unit complexity (%s)", gsub("_", ", ", combo)))
  terra::plot(terra::vect(state), add = TRUE, border = "grey30")
  grDevices::dev.off()
  s <- stats::aggregate(acres ~ combo + complexity, class_acres, sum)
  s$share <- s$acres / stats::ave(s$acres, s$combo, FUN = sum)
  s$complexity <- factor(s$complexity, levels = c("low", "medium", "high"))
  p <- ggplot2::ggplot(s, ggplot2::aes(combo, share, fill = complexity)) +
    ggplot2::geom_col() +
    ggplot2::scale_fill_manual(values = c(low = "#4daf4a", medium = "#ffcc00", high = "#e41a1c")) +
    ggplot2::labs(x = NULL, y = "share of treatable acres", fill = NULL,
                  title = "Complexity class shares by scenario and rule") +
    ggplot2::theme_minimal()
  f2 <- file.path(out_dir, "complexity_shares.png")
  ggplot2::ggsave(f2, p, width = 7, height = 4.5, dpi = 150)
  c(f1, f2)
}
