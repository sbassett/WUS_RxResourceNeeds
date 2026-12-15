gcfg <- yaml::read_yaml(root_file("config/pipeline.yml"))$green_up

test_that("shipped green-up config is complete and ordered", {
  expect_true(isTRUE(gcfg$enabled))
  for (k in c("tmin_c", "vpd_kpa", "daylength_h")) expect_lt(gcfg[[k]][1], gcfg[[k]][2])
  expect_true(gcfg$greenup_gsi > 0 && gcfg$greenup_gsi < 1)
  expect_lt(gcfg$herb_lfm$min, gcfg$max_herb_lfm); expect_lt(gcfg$max_herb_lfm, gcfg$herb_lfm$max)
  expect_true(all(c("tmmn", "vpd") %in% unlist(gcfg$vars)))
})

test_that("ramps clamp to 0-1 and keep matrix shape", {
  m <- matrix(c(-5, -2, 1.5, 5, 9, NA), 2)
  r <- gsi_ramp(m, -2, 5)
  expect_equal(dim(r), dim(m))
  expect_equal(as.vector(r), c(0, 0, 0.5, 1, 1, NA))
})

test_that("day length matches known values", {
  expect_equal(as.vector(day_length_h(0, 80)), 12, tolerance = 0.05)
  d <- day_length_h(35, c(172, 355))                 # NM latitude, solstices
  expect_equal(d[1, 1], 14.4, tolerance = 0.1); expect_equal(d[1, 2], 9.7, tolerance = 0.1)
})

test_that("daily GSI is 1 when warm, humid and long-day; 0 when frozen or very dry", {
  g <- gsi_daily(matrix(c(10, -5, 10, 10), 1), matrix(c(0.5, 0.5, 5, 2.5), 1), 35, c(172, 172, 172, 355), gcfg)
  expect_equal(as.vector(g)[1:3], c(1, 0, 0))
  expect_equal(as.vector(g)[4], 0)                   # short winter day
  g2 <- gsi_daily(matrix(10, 1), matrix(2.5, 1), 35, 172, gcfg)
  expect_equal(as.vector(g2), 0.5)                   # VPD half-way between 0.9 and 4.1
})

test_that("trailing mean continues across the year boundary", {
  set.seed(3); full <- matrix(runif(2 * 40), 2)
  ref <- trailing_mean(full, 5)
  pad <- full[, 17:20]; yr2 <- full[, 21:40]
  expect_equal(trailing_mean(yr2, 5, pad), ref[, 21:40])
  expect_equal(ref[, 1], full[, 1])                  # first day: mean of what exists
  expect_equal(ref[, 5], rowMeans(full[, 1:5]))
  na <- full; na[1, 3] <- NA
  expect_equal(trailing_mean(na, 5)[1, 5], mean(full[1, c(1, 2, 4, 5)]))
})

test_that("GSI to live fuel moisture follows the NFDRS 2016 ramp", {
  expect_equal(gsi_to_lfm(c(0, 0.5, 0.75, 1), 0.5, list(min = 30, max = 250)), c(30, 30, 140, 250))
})

test_that("green screen removes green cell-days only", {
  cls <- matrix(c(1L, 1L, 0L, NA, 1L, 1L), 2)
  gsi <- matrix(c(0.2, 0.9, 0.9, 0.9, NA, 0.6), 2)  # herb = 30, 206, 206, 206, NA, 74
  out <- apply_green_screen(cls, gsi, gcfg)
  expect_equal(as.vector(out), c(1L, 0L, 0L, NA, 1L, 1L))
  off <- gcfg; off$enabled <- FALSE
  expect_identical(apply_green_screen(cls, gsi, off), cls)
  # threshold sits at GSI = 0.5 + (120 - 30) / 220 * 0.5
  edge <- 0.5 + (120 - 30) / 220 * 0.5
  expect_equal(as.vector(apply_green_screen(matrix(1L, 1, 2), matrix(c(edge - 1e-6, edge), 1), gcfg)), c(1L, 0L))
})

test_that("live moisture setting: fixed uses the scenario, seasonal uses burn days", {
  fb <- yaml::read_yaml(root_file("config/pipeline.yml"))$fire_behavior
  s <- live_moisture_setting(fb)
  expect_equal(s$label, fb$live_default); expect_equal(s$herb, fb$live_scenarios[[fb$live_default]]$herb)
  fb$live_mode <- "seasonal"
  expect_error(live_moisture_setting(fb), "burn-day")
  bl <- data.frame(month = c(NA, 1:12), burn_day_weight = c(1, rep(1 / 12, 12)),
                   herb_lfm = c(41.23, rep(41, 12)), woody_lfm = c(70.04, rep(70, 12)))
  s2 <- live_moisture_setting(fb, bl)
  expect_equal(s2, list(label = "seasonal", herb = 41.2, woody = 70))
  fb2 <- fb_cfg_with_live(fb, s2)
  expect_equal(fb2$live_scenarios$seasonal, list(herb = 41.2, woody = 70))
  expect_identical(fb_cfg_with_live(fb, s)$live_scenarios, fb$live_scenarios)  # fixed: unchanged
  fb$live_mode <- "monthly"; expect_error(live_moisture_setting(fb, bl), "fixed")
})
