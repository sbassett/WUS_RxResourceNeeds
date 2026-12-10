# Burn units from treatable patches, and their size distribution.
#
# Within each patch the WUI acres and non-WUI acres form two pools. A pool of
# area A is split into n = ceiling(A / max_size) equal units, the fewest
# units that respect the size cap (WUI <= wui_max; non-WUI <= nonwui_max).
# Real units are usually smaller (fuel breaks, hazards, water, mosaics), so
# this is an upper bound on unit size; compare with TWIGS and calibrate
# `unit_size$nonwui_split_ac` if needed. Pools smaller than the non-WUI
# minimum are kept at their own size and flagged `below_min`.

#' Split a pool of `area` acres into equal units no larger than `max_ac`
split_pool <- function(area, max_ac) {
  n <- ceiling(area / max_ac - 1e-9)
  n[area <= 0] <- 0
  data.frame(n_units = n, unit_ac = ifelse(n > 0, area / n, NA_real_))
}

#' Size bin labels from the config bins, plus "<50" for small remnants
size_bin_labels <- function(unit_ac, size_bins) {
  b <- do.call(rbind, lapply(size_bins, as.data.frame))
  b <- b[order(b$min), ]
  top <- max(b$max)
  idx <- findInterval(unit_ac, b$min)
  lab <- ifelse(idx == 0, paste0("<", b$min[1]), b$bin[pmax(idx, 1)])
  lab[!is.na(unit_ac) & unit_ac > top] <- paste0(">", top)
  lev <- c(paste0("<", b$min[1]), b$bin, paste0(">", top))
  factor(lab, levels = lev)
}

#' Complexity class shares (low, medium, high) of one pool of each patch
#'
#' Uses the patch's acres by complexity class for the chosen combination
#' (e.g. "mid_max") and pool ("w" WUI, "n" non-WUI). NA where the pool has
#' no rated area.
pool_complexity_shares <- function(patches, combo, pool) {
  cols <- sprintf("ac_cx_%s_%s_%d", combo, pool, 1:3)
  if (!all(cols %in% names(patches))) stop("patches lack complexity columns for ", combo)
  a <- as.matrix(patches[cols]); tot <- rowSums(a)
  s <- a / ifelse(tot > 0, tot, NA_real_)
  colnames(s) <- c("cx_low", "cx_medium", "cx_high")
  as.data.frame(s)
}

# ---- unit size distribution (method "lognormal") --------------------------
#
# Unit sizes are not mapped. Each pool of treatable acres (subfireshed x owner
# x WUI) gets a size distribution: a lognormal fitted to past burns (TWIGS),
# truncated above at the largest unit the pool can hold. TWIGS acres are gross
# unit area, which includes non-treatable land, so a unit of gross size x
# treats `treat_frac` * x treatable acres.

#' Lognormal fit (log10 acres) to cleaned TWIGS unit sizes
fit_unit_size <- function(twigs) {
  la <- log10(twigs$acres[is.finite(twigs$acres) & twigs$acres > 0])
  if (length(la) < 30) stop("too few TWIGS units to fit a size distribution")
  list(mu = mean(la), sigma = stats::sd(la), n = length(la), median_ac = 10^mean(la))
}

#' Share of a pool's acres, and mean gross unit size, in each size bin
#'
#' Unit sizes X ~ lognormal(mu, sigma) on log10 acres, truncated to X <= U.
#' Acre shares use the size-biased (acre-weighted) distribution, which is
#' lognormal with log-mean shifted by sigma^2 (natural-log units).
#' @param U vector of upper truncation sizes (gross acres), one per pool
#' @param edges bin edges, length k + 1, starting at 0 and ending at Inf
#' @return list(share = n x k matrix summing to 1 by row, mean_ac = n x k)
lognormal_bins <- function(U, mu, sigma, edges) {
  m <- mu * log(10); s <- sigma * log(10)
  Fc <- function(x) stats::pnorm((log(x) - m) / s)
  Fa <- function(x) stats::pnorm((log(x) - m - s^2) / s)
  k <- length(edges) - 1; n <- length(U)
  share <- mean_ac <- matrix(0, n, k)
  faU <- Fa(U)
  for (j in seq_len(k)) {
    a <- pmin(edges[j], U); b <- pmin(edges[j + 1], U)
    da <- Fa(b) - Fa(a); dc <- Fc(b) - Fc(a)
    share[, j] <- ifelse(faU > 0, da / faU, 0)
    mean_ac[, j] <- ifelse(dc > 1e-12, exp(m + s^2 / 2) * da / dc, (a + b) / 2)
  }
  # pools so small that almost no probability lies below U: one unit of size U
  tiny <- !is.finite(rowSums(share)) | rowSums(share) < 1e-9
  if (any(tiny)) {
    j <- findInterval(U[tiny], edges, left.open = TRUE)
    share[tiny, ] <- 0; share[cbind(which(tiny), j)] <- 1
    mean_ac[cbind(which(tiny), j)] <- U[tiny]
  }
  list(share = share, mean_ac = mean_ac)
}

#' Pool patches to subfireshed x owner, summing acres and complexity acres and
#' area-weighting the fire behavior columns (modal fuel model of the largest patch)
pool_patches <- function(patches) {
  key <- paste(patches$project_id, patches$owner, sep = "\r")
  sum_cols <- c("area_ac", "wui_ac", "afn_ac", grep("^ac_cx_", names(patches), value = TRUE))
  wmean_cols <- intersect(c("ros_cool_chhr", "ros_hot_chhr", "flame_cool_ft", "flame_hot_ft",
                            "burnable_share"), names(patches))
  s <- rowsum(as.matrix(patches[sum_cols]), key, reorder = FALSE)
  first <- !duplicated(key)
  out <- data.frame(project_id = patches$project_id[first], owner = patches$owner[first],
                    owner_group = patches$owner_group[first], stringsAsFactors = FALSE)
  out <- cbind(out, as.data.frame(s))
  if (length(wmean_cols)) {
    w <- patches$area_ac
    num <- rowsum(as.matrix(patches[wmean_cols]) * w, key, reorder = FALSE, na.rm = TRUE)
    den <- rowsum(outer(w, rep(1, length(wmean_cols))) * !is.na(as.matrix(patches[wmean_cols])),
                  key, reorder = FALSE)
    out <- cbind(out, as.data.frame(num / ifelse(den > 0, den, NA_real_)))
  }
  if ("modal_fbfm" %in% names(patches)) {
    o <- order(key, -patches$area_ac); big <- o[!duplicated(key[o])]
    out$modal_fbfm <- patches$modal_fbfm[big][match(key[first], key[big])]
  }
  out$patch_id <- NA_integer_
  out
}

#' Burn units from the fitted size distribution
#'
#' One row per pool (subfireshed x owner x WUI) and size bin. area_ac and
#' afn_ac are the pool's treatable acres and annual need falling in units of
#' that bin; unit_ac is the mean gross unit size in the bin; n_units =
#' area_ac / (treat_frac * unit_ac), the number of units that hold those acres.
build_burn_units_lognormal <- function(patches, params, size_fit, combo = NULL) {
  us <- params$unit_size
  f <- if (is.null(us$treat_frac)) 1 else us$treat_frac
  pools <- pool_patches(patches)
  b <- do.call(rbind, lapply(params$size_bins, as.data.frame)); b <- b[order(b$min), ]
  edges <- c(0, b$min, max(b$max), Inf)
  carry <- intersect(c("ros_cool_chhr", "ros_hot_chhr", "flame_cool_ft", "flame_hot_ft",
                       "burnable_share", "modal_fbfm"), names(pools))
  wui_ac <- pmin(pools$wui_ac, pools$area_ac); non_ac <- pmax(pools$area_ac - wui_ac, 0)
  afn_w <- ifelse(pools$area_ac > 0, pools$afn_ac * wui_ac / pools$area_ac, 0)
  mk <- function(area, afn, wui, cap) {
    keep <- area > 0
    U <- area[keep] / f
    U <- pmin(U, if (is.null(cap)) Inf else cap, if (is.null(us$max_unit_ac)) Inf else us$max_unit_ac)
    lb <- lognormal_bins(U, size_fit$mu, size_fit$sigma, edges)
    k <- ncol(lb$share); i <- rep(which(keep), each = k); j <- rep(seq_len(k), times = sum(keep))
    sh <- as.vector(t(lb$share)); ma <- as.vector(t(lb$mean_ac))
    d <- data.frame(project_id = pools$project_id[i], patch_id = NA_integer_,
                    owner = pools$owner[i], owner_group = pools$owner_group[i], wui = wui,
                    unit_ac = ma, area_ac = area[i] * sh, afn_ac = afn[i] * sh, treat_frac = f)
    d$n_units <- d$area_ac / (f * d$unit_ac)
    if (length(carry)) d <- cbind(d, pools[i, carry, drop = FALSE])
    if (!is.null(combo)) d <- cbind(d, pool_complexity_shares(pools, combo, if (wui) "w" else "n")[i, , drop = FALSE])
    d[d$area_ac > 1e-9, ]
  }
  x <- rbind(mk(wui_ac, afn_w, TRUE, us$wui_max),
             mk(non_ac, pools$afn_ac - afn_w, FALSE, us$nonwui_cap_ac))
  x$below_min <- !x$wui & x$unit_ac < us$nonwui_min - 1e-9
  x$size_bin <- size_bin_labels(x$unit_ac, params$size_bins)
  rownames(x) <- NULL
  x[order(x$project_id, x$owner, x$wui, x$unit_ac), ]
}

#' Burn units
#'
#' `unit_size$method` chooses how pools become units: "lognormal" (default;
#' needs `size_fit`, see build_burn_units_lognormal) or "equal" (each patch
#' pool split into the fewest equal units under the size cap).
#' @param patches from build_patches()
#' @param params downstream params (unit_size, size_bins)
#' @return data.frame(project_id, patch_id, owner, owner_group, wui, n_units,
#'   unit_ac, area_ac, afn_ac, below_min, size_bin[, treat_frac])
build_burn_units <- function(patches, params, combo = NULL, size_fit = NULL) {
  method <- if (is.null(params$unit_size$method)) "equal" else params$unit_size$method
  if (method == "lognormal") {
    if (is.null(size_fit)) stop("unit_size$method 'lognormal' needs size_fit (fit_unit_size)")
    return(build_burn_units_lognormal(patches, params, size_fit, combo))
  }
  if (method != "equal") stop("unit_size$method must be 'lognormal' or 'equal'")
  us <- params$unit_size
  split_nonwui <- if (is.null(us$nonwui_split_ac)) us$nonwui_max else us$nonwui_split_ac
  wui_ac <- pmin(patches$wui_ac, patches$area_ac)
  non_ac <- pmax(patches$area_ac - wui_ac, 0)
  afn_w <- ifelse(patches$area_ac > 0, patches$afn_ac * wui_ac / patches$area_ac, 0)
  afn_n <- patches$afn_ac - afn_w
  # patch-level fire behavior columns (if present) are carried to both pools
  carry <- intersect(c("ros_cool_chhr", "ros_hot_chhr", "flame_cool_ft", "flame_hot_ft",
                       "burnable_share", "modal_fbfm"), names(patches))
  mk <- function(area, afn, wui, cap) {
    s <- split_pool(area, cap)
    keep <- s$n_units > 0
    d <- data.frame(project_id = patches$project_id, patch_id = patches$patch_id,
                    owner = patches$owner, owner_group = patches$owner_group,
                    wui = wui, n_units = s$n_units, unit_ac = s$unit_ac,
                    area_ac = area, afn_ac = afn)
    if (length(carry)) d <- cbind(d, patches[carry])
    if (!is.null(combo)) d <- cbind(d, pool_complexity_shares(patches, combo, if (wui) "w" else "n"))
    d[keep, ]
  }
  x <- rbind(mk(wui_ac, afn_w, TRUE, us$wui_max),
             mk(non_ac, afn_n, FALSE, split_nonwui))
  x$below_min <- !x$wui & x$unit_ac < us$nonwui_min - 1e-9
  x$size_bin <- size_bin_labels(x$unit_ac, params$size_bins)
  x[order(x$project_id, x$patch_id, x$wui), ]
}

#' Check that patch totals reproduce the per-subfireshed LANDFIRE totals
check_patches <- function(patches, project_stats, tol = 0.005) {
  a <- stats::aggregate(cbind(area_ac, afn_ac) ~ project_id, patches, sum)
  m <- merge(project_stats[, c("project_id", "treatable_ac", "afn_ac")], a,
             by = "project_id", all.x = TRUE, suffixes = c("", "_patch"))
  m <- m[m$treatable_ac > 0, ]
  m$area_ac[is.na(m$area_ac)] <- 0
  rel <- function(x, y) abs(sum(x) - sum(y)) / max(sum(y), 1)
  out <- list(area_rel = rel(m$area_ac, m$treatable_ac),
              afn_rel = rel(m$afn_ac_patch, m$afn_ac),
              n_projects = nrow(m),
              n_missing = sum(m$area_ac == 0))
  if (out$area_rel > tol || out$afn_rel > tol) {
    stop(sprintf("patch totals differ from LANDFIRE stats: area %.3f%%, AFN %.3f%%",
                 100 * out$area_rel, 100 * out$afn_rel))
  }
  out
}

#' Size distribution tables
#'
#' @return data.frame by owner_group x wui x size_bin: patches, units,
#'   area_ac (treatable) and afn_ac (annual need)
unit_size_distribution <- function(burn_units) {
  d <- stats::aggregate(cbind(n_units, area_ac, afn_ac) ~ owner_group + wui + size_bin,
                        burn_units, sum)
  d[order(d$owner_group, d$wui, d$size_bin), ]
}

# ---- TWIGS comparison ----------------------------------------------------

#' Past broadcast burns from the TWIGS Treatment Index (attributes only)
fetch_twigs_burns <- function(tcfg) {
  ensure_dir(dirname(tcfg$cache))
  if (file.exists(tcfg$cache)) return(utils::read.csv(tcfg$cache, stringsAsFactors = FALSE))
  base <- paste0(sub("/$", "", tcfg$url), "/query")
  where <- utils::URLencode(sprintf("state='%s' AND activity LIKE 'Broadcast Burning%%'",
                                    tcfg$state), reserved = TRUE)
  page <- 1000L; off <- 0L; out <- list()
  repeat {
    url <- paste0(base, "?where=", where, "&outFields=objectid%2Cunique_id%2Cacres%2Ctreatment_date%2Cerror",
                  "%2Cagency%2Cstatus%2Cmethod%2Cname&returnGeometry=false",
                  "&orderByFields=objectid&resultOffset=", off,
                  "&resultRecordCount=", page, "&f=json")
    r <- with_retry(function() jsonlite::fromJSON(url))
    a <- r$features$attributes
    if (is.null(a) || nrow(a) == 0) break
    out[[length(out) + 1]] <- a
    if (nrow(a) < page) break
    off <- off + page
  }
  x <- do.call(rbind, out)
  x$date <- as.Date(as.POSIXct(x$treatment_date / 1000, origin = "1970-01-01", tz = "UTC"))
  x$year <- as.integer(format(x$date, "%Y"))
  utils::write.csv(x, tcfg$cache, row.names = FALSE)
  x
}

#' Clean TWIGS records
#'
#' Always: plausible dates and positive acres. Optional steps (config `twigs`):
#' `completed_only` keeps status "Completed"; `drop_flagged` removes records the
#' TWIGS `error` field marks DUPLICATE_DROP; `dedupe` keeps one record per named
#' polygon (same name and acres, or for unnamed records same acres and date;
#' TWIGS acres are the polygon area, so a polygon logged in several years or
#' twice in the database is counted once); and
#' `exclude_names` removes named polygons (e.g. a planning-area footprint).
clean_twigs <- function(x, min_year = 1990, max_year = as.integer(format(Sys.Date(), "%Y")),
                        completed_only = FALSE, drop_flagged = FALSE, dedupe = FALSE,
                        exclude_names = NULL) {
  x <- x[!is.na(x$acres) & x$acres > 0 & !is.na(x$year) &
           x$year >= min_year & x$year <= max_year, ]
  if (completed_only && "status" %in% names(x)) x <- x[x$status %in% "Completed", ]
  if (drop_flagged && "error" %in% names(x)) {
    x <- x[!grepl("DUPLICATE_DROP", x$error, fixed = TRUE), ]
  }
  if (length(exclude_names) && "name" %in% names(x)) {
    x <- x[!(toupper(trimws(x$name)) %in% toupper(trimws(exclude_names))), ]
  }
  if (dedupe && "name" %in% names(x)) {
    # unnamed records can only be matched on acres and date
    key <- ifelse(is.na(x$name), paste("unnamed", round(x$acres, 1), x$date),
                  paste(x$name, round(x$acres, 1)))
    x <- x[!duplicated(key), ]
  }
  x
}
#' Acre-weighted share by size bin: model (by owner) vs TWIGS
twigs_size_compare <- function(burn_units, twigs, params, owner = "USFS") {
  lev <- levels(size_bin_labels(1, params$size_bins))
  m <- burn_units[burn_units$owner == owner & !burn_units$wui, ]
  model <- tapply(m$area_ac, m$size_bin, sum)
  model[is.na(model)] <- 0
  tw <- twigs
  tw$bin <- size_bin_labels(tw$acres, params$size_bins)
  tw_ac <- tapply(tw$acres, tw$bin, sum); tw_ac[is.na(tw_ac)] <- 0
  tw_n <- tapply(tw$acres, tw$bin, length); tw_n[is.na(tw_n)] <- 0
  out <- data.frame(size_bin = factor(lev, levels = lev),
                    model_ac = as.numeric(model[lev]),
                    twigs_ac = as.numeric(tw_ac[lev]),
                    twigs_n = as.numeric(tw_n[lev]))
  mn <- tapply(m$n_units, m$size_bin, sum); mn[is.na(mn)] <- 0
  out$model_n <- as.numeric(mn[lev])
  out$model_share <- out$model_ac / sum(out$model_ac)
  out$twigs_share <- out$twigs_ac / sum(out$twigs_ac)
  out$model_n_share <- out$model_n / sum(out$model_n)
  out$twigs_n_share <- out$twigs_n / sum(out$twigs_n)
  out
}
