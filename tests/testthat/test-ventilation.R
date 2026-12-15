vcfg <- yaml::read_yaml(root_file("config/pipeline.yml"))$ventilation

test_that("shipped ventilation config follows the NM SMP Good category", {
  expect_true(isTRUE(vcfg$enabled))
  expect_equal(vcfg$min_vi_kt_ft, 60000)
  expect_equal(vcfg$ridgetop_hpa, 700)
  expect_true(vcfg$hour_utc %in% seq(0, 21, 3))      # NARR is 3-hourly
})

test_that("ventilation index reproduces the NM SMP worked example", {
  # Appendix E.2.3: burn-site mixing height 5,750 ft, transport wind 23 kt -> 132,250 kt-ft
  h_m <- 5750 / ft_per_m_vent; w_ms <- 23 / kt_per_m_s
  expect_equal(ventilation_index(h_m, w_ms, w_ms), 132250, tolerance = 1e-9)
  # transport wind is the mean of surface and ridgetop speeds
  expect_equal(ventilation_index(h_m, 10 / kt_per_m_s, 36 / kt_per_m_s), 5750 * 23, tolerance = 1e-9)
  expect_equal(as.character(ventilation_category(132250)), "Very Good")
})

test_that("ventilation categories use the NM SMP breaks", {
  vi <- c(39999, 40000, 59999, 60000, 99999, 1e5, 149999, 150000, NA)
  expect_equal(as.character(ventilation_category(vi)),
               c("Poor", "Fair", "Fair", "Good", "Good", "Very Good", "Very Good", "Excellent", NA))
})

test_that("screen removes only in-Rx cell-days below Good; NA leaves them", {
  cls <- matrix(c(1L, 1L, 1L, 0L, NA), 1)
  vi <- matrix(c(59999, 60000, NA, 10000, 10000), 1)
  expect_equal(as.vector(apply_ventilation_screen(cls, vi, vcfg)), c(0L, 1L, 1L, 0L, NA))
  off <- vcfg; off$enabled <- FALSE
  expect_identical(apply_ventilation_screen(cls, vi, off), cls)
})

test_that("nearest index uses latitude-scaled distance", {
  plon <- c(-106, -105, -106); plat <- c(35, 35, 35.6)
  expect_equal(nearest_index(c(-105.9, -105.2, -106), c(35.05, 35, 35.5), plon, plat), c(1L, 2L, 3L))
})

test_that("ventilation_year maps NARR to the gridMET grid by date", {
  d <- tempfile(); dir.create(d)
  tm <- terra::rast(nrows = 2, ncols = 2, xmin = -106, xmax = -105, ymin = 35, ymax = 36, crs = "EPSG:4326")
  terra::values(tm) <- 1; tf <- file.path(d, "t.tif"); terra::writeRaster(tm, tf)
  nd <- 365; dates <- seq(as.Date("2021-01-01"), by = "day", length.out = nd)
  lon <- matrix(c(-105.75, -105.25), 2, 1); lat <- matrix(35.5, 2, 1)
  hp <- array(c(1000, 2000), c(2, 1, nd)); ws <- array(5, c(2, 1, nd))
  z <- list(date = dates[-10], hpbl = hp[, , -10, drop = FALSE], ws10 = ws[, , -10, drop = FALSE],
            ws700 = ws[, , -10, drop = FALSE], lat = lat, lon = lon, box = list(x = c(1, 2), y = c(1, 1)))
  nf <- file.path(d, "n.rds"); saveRDS(z, nf)
  r <- terra::rast(ventilation_year(nf, tf, 2021, d))
  expect_equal(terra::nlyr(r), nd); expect_equal(terra::time(r), dates)
  v <- terra::values(r)
  expect_equal(v[, 1], ventilation_index(c(1000, 2000, 1000, 2000), 5, 5), tolerance = 1e-6)   # west column -> cell 1
  expect_true(all(is.na(v[, 10])))                                            # missing NARR day
})
