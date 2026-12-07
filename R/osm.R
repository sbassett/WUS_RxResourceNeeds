# OpenStreetMap roads (Geofabrik state extracts) for the access element of the
# complexity model. State extracts are downloaded once, the roads layer is read
# for the study bounding box, filtered to vehicle-capable classes, and cached
# as one GeoPackage in the analysis CRS. Add state slugs to
# `complexity.osm.states` to extend to more of the West.

#' Roads for one state (Geofabrik slug, e.g. "new-mexico") inside a lon/lat bbox
fetch_osm_state_roads <- function(slug, bbox, ocfg) {
  ensure_dir(ocfg$cache_dir)
  zip <- file.path(ocfg$cache_dir, sprintf("%s-latest-free.shp.zip", slug))
  if (!file.exists(zip)) {
    old <- options(timeout = 7200); on.exit(options(old))
    utils::download.file(sprintf(ocfg$url_template, slug), zip, mode = "wb", quiet = TRUE)
  }
  ex <- file.path(ocfg$cache_dir, slug)
  shp <- file.path(ex, "gis_osm_roads_free_1.shp")
  if (!file.exists(shp)) {
    nm <- utils::unzip(zip, list = TRUE)$Name
    utils::unzip(zip, files = nm[grepl("^gis_osm_roads_free_1\\.", nm)], exdir = ex)
  }
  wkt <- sf::st_as_text(sf::st_as_sfc(sf::st_bbox(
    c(xmin = bbox[1], ymin = bbox[2], xmax = bbox[3], ymax = bbox[4]), crs = 4326)))
  x <- sf::read_sf(shp, wkt_filter = wkt)
  x <- x[!x$fclass %in% ocfg$exclude_fclass, "fclass"]
  x$state <- slug
  x
}

#' Vehicle-capable roads for the study bbox from all configured states; returns
#' the path of the cached GeoPackage (EPSG crs)
osm_roads_file <- function(bbox, ocfg, crs = 5070) {
  f <- file.path(ocfg$cache_dir, sprintf("roads_vehicle_%s.gpkg",
                                         substr(rlang::hash(list(round(bbox, 3), ocfg$states,
                                                                 ocfg$exclude_fclass)), 1, 8)))
  if (file.exists(f)) return(f)
  parts <- lapply(ocfg$states, function(s) {
    message("OSM roads: ", s)
    fetch_osm_state_roads(s, bbox, ocfg)
  })
  x <- do.call(rbind, parts)
  x <- sf::st_transform(x, crs)
  x <- x[!sf::st_is_empty(x), ]
  sf::st_write(x, f, layer = "roads", quiet = TRUE, delete_dsn = TRUE)
  f
}
