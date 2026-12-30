"""Build static-download packages for the regions shipped by Offline Maps.

The legacy routing graph is generated separately with extract_road_network.py.
The Valhalla tile extract at the project root is included as the primary
on-device routing graph; the JSON graph remains as a compatibility fallback
for older clients and non-Android platforms.

Example:
  python map_processing/build_region_packages.py \
    --base-url https://downloads.example.com/offline-gps/ \
    --output map_processing/build/regions
"""

import argparse
import json
import shutil
import sqlite3
from pathlib import Path


ROOT = Path(__file__).resolve().parents[1]
REGIONS = [
    {
        "id": "central-india",
        "name": "Central India arterial corridors",
        "version": "1.0.0",
        "description": "Map coverage with the current sparse arterial road graph around Bhopal and Indore.",
        "map": ROOT / "assets/maps/region_map.mbtiles",
        "routing": ROOT / "assets/routing/road_network.json",
        "valhalla_tiles": ROOT / "valhalla_tiles.tar",
    },
]


def map_bounds(path: Path) -> list[float]:
    with sqlite3.connect(path) as connection:
        metadata = dict(connection.execute("SELECT name, value FROM metadata"))
    raw = metadata.get("bounds")
    if not raw:
        raise ValueError(f"MBTiles file has no bounds metadata: {path}")
    bounds = [float(value) for value in raw.split(",")]
    if len(bounds) != 4:
        raise ValueError(f"Invalid MBTiles bounds in {path}: {raw}")
    return bounds


def main() -> None:
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("--base-url", required=True,
                        help="Public HTTPS directory URL where output files will be hosted.")
    parser.add_argument("--output", type=Path, default=ROOT / "region-packages")
    parser.add_argument("--release-assets", action="store_true",
                        help="Flatten asset filenames and write absolute GitHub release URLs.")
    args = parser.parse_args()

    base_url = args.base_url.rstrip("/") + "/"
    if not base_url.startswith("https://"):
        raise ValueError("Region package downloads must use an HTTPS base URL.")

    args.output.mkdir(parents=True, exist_ok=True)
    catalog = {"version": 1, "regions": []}
    for region in REGIONS:
        for key in ("map", "routing"):
            if not region[key].is_file():
                raise FileNotFoundError(
                    f"Missing {region[key]}. Build the region map and fallback road graph first."
                )

        directory = (args.output if args.release_assets else
                     args.output / region["id"] / region["version"])
        directory.mkdir(parents=True, exist_ok=True)
        if args.release_assets:
            stem = f"{region['id']}-{region['version']}"
            map_target = directory / f"{stem}-map.mbtiles"
            routing_target = directory / f"{stem}-road_network.json"
            tiles_target = directory / f"{stem}-valhalla_tiles.tar"
        else:
            map_target = directory / "map.mbtiles"
            routing_target = directory / "road_network.json"
            tiles_target = directory / "valhalla_tiles.tar"
        shutil.copyfile(region["map"], map_target)
        shutil.copyfile(region["routing"], routing_target)
        has_valhalla_tiles = (
            region["valhalla_tiles"].is_file() and
            region["valhalla_tiles"].stat().st_size > 0
        )
        if has_valhalla_tiles:
            shutil.copyfile(region["valhalla_tiles"], tiles_target)

        graph = json.loads(routing_target.read_text(encoding="utf-8"))
        if not graph.get("nodes") or not graph.get("edges"):
            raise ValueError(f"Routing graph is empty or malformed: {routing_target}")

        relative = f"{region['id']}/{region['version']}"
        map_url = (base_url + map_target.name if args.release_assets
                   else f"{relative}/map.mbtiles")
        routing_url = (base_url + routing_target.name if args.release_assets
                       else f"{relative}/road_network.json")
        package = {
            "id": region["id"],
            "name": region["name"],
            "version": region["version"],
            "description": region["description"],
            "bounds": map_bounds(map_target),
            "mapUrl": map_url,
            "mapBytes": map_target.stat().st_size,
            "routingUrl": routing_url,
            "routingBytes": routing_target.stat().st_size,
        }
        if has_valhalla_tiles:
            package["valhallaTilesUrl"] = (
                base_url + tiles_target.name if args.release_assets
                else f"{relative}/valhalla_tiles.tar"
            )
            package["valhallaTilesBytes"] = tiles_target.stat().st_size
        catalog["regions"].append(package)

    (args.output / "regions.json").write_text(
        json.dumps(catalog, indent=2) + "\n", encoding="utf-8"
    )
    print(f"Built {len(catalog['regions'])} region package(s) in {args.output}")
    print(f"Host that directory at: {base_url}")


if __name__ == "__main__":
    main()
