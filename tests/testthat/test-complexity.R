cx_cfg <- yaml::read_yaml(root_file("config/pipeline.yml"))$complexity

test_that("coarse template aligns to the top-left of the reference", {
  ref <- terra::rast(nrows = 10, ncols = 10, xmin = 100, xmax = 400, ymin = 0, ymax = 300, crs = "EPSG:5070")
  ct <- coarse_template(ref, 4)
  expect_equal(c(terra::nrow(ct), terra::ncol(ct)), c(3, 3))
  expect_equal(terra::res(ct), c(120, 120))
  e <- terra::ext(ct)
  expect_equal(unname(c(e$xmin, e$ymax)), c(100, 300))      # anchored top-left
})

test_that("dominant share", {
  expect_equal(dominant_share(c(1, 1, 1, 2)), 0.75)
  expect_equal(dominant_share(c(1, 2, NA, NA)), 0.5)
  expect_true(is.na(dominant_share(c(NA_real_, NA))))
})

test_that("ascending ratings use <= at the breaks", {
  expect_equal(rate_ascending(c(0, 400, 401, 1000, 1001, NA), c(400, 1000)),
               c(1L, 1L, 2L, 2L, 3L, NA))
  expect_equal(rate_ascending(c(3.9, 4, 8, 8.1), c(4, 8)), c(1L, 1L, 2L, 3L))
})

test_that("descending ratings: larger dominant share means lower complexity", {
  expect_equal(rate_descending(c(0.4, 0.5, 0.74, 0.75, 1, NA), c(0.5, 0.75)),
               c(3L, 2L, 2L, 1L, 1L, NA))
})

test_that("WUI rating", {
  expect_equal(rate_wui(c(0.06, 0.04, 0, NA), c(0, 0.3, 0.1, 0.2), 0.05, 0.25),
               c(3L, 2L, 1L, NA))
})

test_that("combination rules", {
  R <- rbind(c(1, 1, 1), c(1, 2, 1), c(1, 3, 1), c(3, 3, 1), c(NA, NA, NA), c(NA, 2, NA))
  expect_equal(combine_ratings(R, "max"), c(1L, 2L, 3L, 3L, NA, 2L))
  expect_equal(combine_ratings(R, "two"), c(1L, 2L, 2L, 3L, NA, 2L))
  expect_error(combine_ratings(R, "sum"))
})

test_that("overall ratings give the four scenario x rule columns", {
  r <- data.frame(r_fuel = c(1, 3), r_terrain = c(1, 1), r_access = c(1, 1), r_wui = c(1, 1),
                  r_flame_mid = c(1, 2), r_flame_hot = c(3, 3),
                  r_escape_mid = c(1, 1), r_escape_hot = c(1, 1))
  o <- overall_ratings(r)
  expect_equal(sort(names(o)), sort(paste0("cx_", complexity_combos)))
  expect_equal(o$cx_mid_max, c(1L, 3L))
  expect_equal(o$cx_hot_max, c(3L, 3L))      # hot flame length raises row 1
  expect_equal(o$cx_hot_two, c(2L, 3L))      # row 1: single High -> Moderate; row 2: fuel + flame
})

test_that("shipped cutoffs are ordered and complete", {
  cu <- cx_cfg$cutoffs
  for (k in c("fuel_dominant_share", "slope_sd_pct", "flame_ft", "road_dist_m", "escape_share_gt8ft")) {
    expect_length(cu[[k]], 2); expect_lt(cu[[k]][1], cu[[k]][2])
  }
  expect_true(cu$wui_direct_share > 0 && cu$wui_transmission_share > 0)
  expect_true(cx_cfg$scenario %in% c("mid", "hot")); expect_true(cx_cfg$rule %in% c("max", "two"))
  expect_equal(cx_cfg$block_cells * 30 / cx_cfg$road_cell_m, round(cx_cfg$block_cells * 30 / cx_cfg$road_cell_m))
})

# ---- end-to-end on a small synthetic landscape: 2 x 2 blocks of 68 x 68 cells ----
make_cx_inputs <- function(dir) {
  n <- 136; blk <- 68
  mk <- function(m, nm = "x", res = 30, ext_n = n) {
    r <- terra::rast(nrows = nrow(m), ncols = ncol(m), xmin = 0, xmax = ncol(m) * res,
                     ymin = 0, ymax = nrow(m) * res, crs = "EPSG:5070")
    terra::values(r) <- as.vector(t(m)); names(r) <- nm; r
  }
  fb <- matrix(101, n, n)
  fb[1:blk, (blk + 1):n][, 35:68] <- 102                       # block (1,2): half 101, half 102
  fb[(blk + 1):n, 1:blk][, 1:23] <- 102; fb[(blk + 1):n, 1:blk][, 24:46] <- 121   # block (2,1): three codes
  fb[(blk + 1):n, (blk + 1):n][, 1:34] <- 91                   # block (2,2): half non-burnable
  slope <- matrix(0, n, n)
  slope[1:blk, (blk + 1):n][, seq(1, 68, 2)] <- 10             # block (1,2): alternating 0 / 10 degrees
  wui <- matrix(0L, n, n); wui[1:blk, 1:blk] <- 1L; wui[1:blk, (blk + 1):n] <- 2L
  fl_mid <- matrix(3, n, n)
  fl_hot <- matrix(2, n, n); fl_hot[1:blk, 1:blk] <- 10
  stk <- c(mk(fb, "fbfm40"), mk(matrix(0, n, n), "cc"), mk(matrix(0, n, n), "ch"),
           mk(matrix(0, n, n), "cbh"), mk(slope, "slope"))
  f <- list(fuels = file.path(dir, "fuels.tif"), treat = file.path(dir, "treat.tif"),
            wui = file.path(dir, "wui.tif"), flame = file.path(dir, "flame.tif"),
            road = file.path(dir, "road.tif"))
  terra::writeRaster(stk, f$fuels, overwrite = TRUE)
  terra::writeRaster(mk(matrix(1L, n, n), "t"), f$treat, overwrite = TRUE)
  terra::writeRaster(mk(wui, "wui_class"), f$wui, overwrite = TRUE)
  terra::writeRaster(c(mk(fl_mid, "fl_mid"), mk(fl_hot, "fl_hot")), f$flame, overwrite = TRUE)
  terra::writeRaster(mk(matrix(500, n / 4, n / 4), "road_m", res = 120), f$road, overwrite = TRUE)
  f
}

test_that("block metrics reproduce known values on a synthetic landscape", {
  d <- tempfile(); dir.create(d); f <- make_cx_inputs(d)
  cfg <- list(block_cells = 68)
  out <- complexity_metrics(f$fuels, c("fbfm40", "cc", "ch", "cbh", "slope"), c(101, 102, 121),
                            f$treat, f$wui, f$flame, f$road, cfg, file.path(d, "m.tif"))
  m <- terra::rast(out)
  v <- function(nm) as.vector(t(matrix(terra::values(m[[nm]])[, 1], 2, 2, byrow = TRUE)))   # (1,1),(1,2),(2,1),(2,2)
  expect_equal(dim(m)[1:2], c(2, 2))
  expect_equal(v("dom_share")[1], 1)
  expect_equal(v("dom_share")[2], 0.5)
  expect_equal(v("dom_share")[3], max(c(23, 23, 22)) / 68)    # three roughly equal fuel models
  expect_equal(v("dom_share")[4], 1)                            # non-burnable cells ignored
  expect_equal(v("slope_sd")[1], 0)
  expect_gt(v("slope_sd")[2], 5)                                # alternating slopes vary
  expect_equal(v("wui_di"), c(1, 0, 0, 0)); expect_equal(v("wui_wtz"), c(0, 1, 0, 0))
  expect_equal(v("flame_mid"), rep(3, 4))
  expect_equal(v("flame_hot"), c(10, 2, 2, 2))
  expect_equal(v("road_m"), rep(500, 4))
  expect_equal(v("treat_cells"), rep(68 * 68, 4))
  # surrounding fuels: share of burnable cells > 8 ft, averaged over the 3 x 3 neighbourhood
  expect_equal(v("esc_hot"), rep(0.25, 4)); expect_equal(v("esc_mid"), rep(0, 4))

  rt <- complexity_ratings(out, cx_cfg, file.path(d, "r.tif"))
  r <- terra::rast(rt)
  rv <- function(nm) as.vector(t(matrix(terra::values(r[[nm]])[, 1], 2, 2, byrow = TRUE)))
  expect_equal(rv("r_fuel"), c(1, 2, 3, 1))                     # 1.0, 0.5, 0.34, 1.0
  expect_equal(rv("r_access"), rep(2, 4))                       # 500 m
  expect_equal(rv("r_wui"), c(3, 2, 1, 1))
  expect_equal(rv("r_flame_hot"), c(3, 1, 1, 1))
  expect_equal(rv("cx_mid_max"), c(3, 2, 3, 2))                 # (1,1) WUI; (1,2) all moderate; (2,1) fuel; (2,2) only access
  expect_true(all(c("cx_mid_max", "cx_hot_max", "cx_mid_two", "cx_hot_two") %in% names(r)))

  es <- complexity_element_summary(out, rt)
  a <- es[es$layer == "r_access", ]
  expect_equal(a$acres[a$rating == "medium"], 4 * 68 * 68 * pixel_acres(30))
  expect_equal(sum(a$share), 1)
})

test_that("patch complexity counts classes per pool", {
  cx <- cbind(cx_mid_max = c(1, 2, 3, 3, NA), cx_hot_max = c(3, 3, 3, 3, 3),
              cx_mid_two = c(1, 1, 1, 1, 1), cx_hot_two = c(2, 2, 2, 2, 2))
  wui <- c(0, 0, 1, 1, 0)
  ok <- rep(TRUE, 5); ids <- rep(1L, 5)
  p <- patch_complexity(cx, wui, ok, ids)
  expect_equal(p$cells_cx_mid_max_n_1, 1); expect_equal(p$cells_cx_mid_max_n_2, 1)
  expect_equal(p$cells_cx_mid_max_w_3, 2)
  expect_equal(p$cells_cx_mid_max_n_3, 0)
  expect_equal(sum(unlist(p[grep("^cells_cx_mid_max_", names(p))])), 4)   # NA cell not counted
})

test_that("burn units carry per-pool complexity shares and the unit table uses them", {
  params <- read_downstream_params(root_file("config/downstream_params.yml"))
  params$unit_size$method <- "equal"
  pa <- data.frame(project_id = 1L, patch_id = 1L, owner = "USFS", owner_group = "Federal",
                   area_ac = 1500, wui_ac = 500, afn_ac = 90)
  # WUI pool all high; non-WUI pool 75 % low / 25 % medium
  pa$ac_cx_mid_max_w_1 <- 0;   pa$ac_cx_mid_max_w_2 <- 0;   pa$ac_cx_mid_max_w_3 <- 500
  pa$ac_cx_mid_max_n_1 <- 750; pa$ac_cx_mid_max_n_2 <- 250; pa$ac_cx_mid_max_n_3 <- 0
  bu <- build_burn_units(pa, params, combo = "mid_max")
  w <- bu[bu$wui, ]; n <- bu[!bu$wui, ]
  expect_equal(c(w$cx_low, w$cx_medium, w$cx_high), c(0, 0, 1))
  expect_equal(c(n$cx_low, n$cx_medium, n$cx_high), c(0.75, 0.25, 0))
  u <- unit_size_complexity(bu, params)
  expect_equal(sum(u$acres), 90)
  # WUI pool carries 30 of the 90 acres of need and is all high
  expect_equal(sum(u$acres[u$wui & u$complexity == "high"]), 30)
  expect_equal(sum(u$acres[!u$wui & u$complexity == "low"]), 60 * 0.75)
  expect_error(build_burn_units(pa[, 1:7], params, combo = "mid_max"), "complexity columns")
})

test_that("unit table falls back to the placeholder where a pool has no rated area", {
  params <- read_downstream_params(root_file("config/downstream_params.yml"))
  bu <- data.frame(project_id = 1L, patch_id = 1L, owner = "USFS", owner_group = "Federal",
                   wui = FALSE, n_units = 1, unit_ac = 500, area_ac = 500, afn_ac = 10,
                   below_min = FALSE, size_bin = "401-800",
                   cx_low = NA_real_, cx_medium = NA_real_, cx_high = NA_real_)
  u <- unit_size_complexity(bu, params)
  cs <- unlist(params$complexity_share)
  expect_equal(sum(u$acres[u$complexity == "low"]) / 10, unname(cs["low"]))
})
