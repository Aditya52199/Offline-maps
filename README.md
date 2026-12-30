# Offline-maps
this is an offline map routing app

to access run :
 flutter pub get                                                   
 flutter build apk --debug       

## Downloadable offline regions

The app can install a region with `map.mbtiles`, the legacy
`road_network.json` fallback, and (when available) a `valhalla_tiles.tar`
route graph. Android uses the Valhalla archive directly for offline routing;
the JSON graph remains a fallback for older packages and other platforms. A
static HTTPS catalog describes the downloadable regions and file sizes. Host
the generated directory at a static file URL, then build with:

```powershell
flutter build apk --dart-define=OFFLINE_REGION_CATALOG_URL=https://github.com/Aditya52199/Offline-maps/releases/latest/download/regions.json
```

To publish Valhalla routing tiles, first create the archive from the built tile
directory (the project config writes it to `valhalla_tiles.tar`):

```powershell
docker run --rm --mount "type=bind,source=$((Get-Location).Path),target=/data" `
  ghcr.io/valhalla/valhalla:latest `
  valhalla_build_extract --config /data/valhalla_docker.json -v
```

Build the package directory after generating the legacy fallback graph with
`map_processing/extract_road_network.py` and placing the matching MBTiles file
at `assets/maps/region_map.mbtiles`. If the generated `valhalla_tiles.tar` is
present at the project root, the package builder adds it to the catalog and
download so Android uses it for offline routing:

```powershell
python map_processing/build_region_packages.py --base-url https://github.com/Aditya52199/Offline-maps/releases/download/region-v1.0.0/ --output region-packages --release-assets
```

The `region-v*` tag workflow builds and publishes these files as a GitHub
Release. Build the app with the latest-release catalog URL above so users can
open the map's download icon to install, activate, update, or remove regions.
The bundled Central India map remains available without a download.

The bundled JSON fallback is a sparse set of Bhopal and regional arterial
corridors, not a complete street graph. Downloaded Android packages route
directly on their Valhalla tile extract; coverage and detail depend on the OSM
extract used to build it.
