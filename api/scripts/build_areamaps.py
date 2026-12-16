"""Build the `france` and `world` base maps of location cards (spec 056) from Natural Earth.

Natural Earth is public domain. Run by hand from `api/` with the GeoJSON files downloaded into a
folder (about 32 MB; never committed), then run scripts/api-test.sh, review the diff and commit
the output and `maps/SOURCES.md`:

    B=https://raw.githubusercontent.com/nvkelso/natural-earth-vector/master/geojson
    for f in ne_10m_admin_0_countries ne_10m_lakes ne_10m_rivers_lake_centerlines \\
             ne_10m_admin_0_boundary_lines_land ne_50m_admin_0_countries ne_50m_lakes \\
             ne_50m_admin_0_boundary_lines_land; do curl -sfLO "$B/$f.geojson"; done
    uv run --with 'shapely>=2.1' scripts/build_areamaps.py NE_DIR

Writes `src/la_carte_api/maps/{france,world}.json`: the layers of `AreaMap` (land, water, rivers,
borders, attribution), projected with `geo.MAPS` (so the frame is defined once), clipped to
+/-1.6, simplified and rounded to 4 decimals. Never any name. Prints each file's size.
"""

import gzip
import json
import sys
from dataclasses import dataclass
from pathlib import Path

import numpy as np
import shapely
from shapely.geometry import LineString, Polygon, box, shape

from la_carte_api import geo

OUT_DIR = Path(geo.__file__).parent / "maps"
BAND = 1.6  # base layers reach past the frame (-1..1) so panning to its edge never runs out
DIGITS = 4
ATTRIBUTION = "Made with Natural Earth."


@dataclass(frozen=True)
class Build:
    scale: str  # Natural Earth scale: "10m" or "50m"
    simplify: float  # Douglas-Peucker tolerance, frame units
    min_land: float  # smaller land polygons are dropped (frame units squared)
    min_lake: float
    river_rank: int | None  # rivers with scalerank <= this; None = no rivers
    min_river: float = 0.0  # shorter river pieces are dropped (frame units)


BUILDS = {
    # 1 unit = 598 km: 0.0008 is about 0.5 km, under a point at the start zoom (3x)
    "france": Build("10m", 0.0008, 0.000002, 0.00002, 6, 0.01),
    # 1 unit = 20,000 km: 0.0004 is about 8 km
    "world": Build("50m", 0.0004, 0.000004, 0.00003, None),
}


def read(folder: Path, name: str) -> list[dict]:
    return json.loads((folder / f"ne_{name}.geojson").read_text())["features"]


def projected(m: geo.GeoMap, geometry):
    """The geometry in the map's frame, clipped to the band."""

    def to_frame(coords: np.ndarray) -> np.ndarray:  # GeoJSON order: lon, lat
        return np.column_stack(geo.project(m, coords[:, 1], coords[:, 0]))

    return shapely.transform(geometry, to_frame).intersection(box(-BAND, -BAND, BAND, BAND))


def polygons(geometry) -> list[Polygon]:
    if isinstance(geometry, Polygon):
        return [geometry]
    if hasattr(geometry, "geoms"):
        return [p for g in geometry.geoms for p in polygons(g)]
    return []


def lines(geometry) -> list[LineString]:
    if isinstance(geometry, LineString):
        return [geometry]
    if hasattr(geometry, "geoms"):
        return [p for g in geometry.geoms for p in lines(g)]
    return []


def flat(coords) -> list[float]:
    """Flat x, y rounded, without repeated points."""
    out: list[float] = []
    for x, y in coords:
        p = [round(x, DIGITS) + 0.0, round(y, DIGITS) + 0.0]
        if out[-2:] != p:
            out.extend(p)
    return out


def ring(coords) -> list[float]:
    points = flat(list(coords)[:-1])  # closed in shapely, open in AreaMap (as 049's MapBase)
    return points if len(points) >= 6 else []


def polygon_layer(m: geo.GeoMap, features: list[dict], tolerance: float, min_area: float):
    out = []
    for feature in features:
        clipped = projected(m, shape(feature["geometry"]))
        for polygon in polygons(clipped.simplify(tolerance, preserve_topology=True)):
            if polygon.area < min_area:
                continue
            outer = ring(polygon.exterior.coords)
            holes = [r for r in (ring(h.coords) for h in polygon.interiors) if r]
            if outer:
                out.append([outer, *holes])
    return out


def line_layer(m: geo.GeoMap, features: list[dict], tolerance: float, min_length: float):
    out = []
    for feature in features:
        clipped = projected(m, shape(feature["geometry"]))
        for line in lines(clipped.simplify(tolerance)):
            if line.length >= min_length and len(points := flat(line.coords)) >= 4:
                out.append(points)
    return out


def build(folder: Path, map_id: str) -> dict:
    m, b = geo.MAPS[map_id], BUILDS[map_id]
    rivers = []
    if b.river_rank is not None:
        features = read(folder, f"{b.scale}_rivers_lake_centerlines")
        ranked = [f for f in features if (f["properties"].get("scalerank") or 99) <= b.river_rank]
        rivers = line_layer(m, ranked, b.simplify, b.min_river)
    return {
        "land": polygon_layer(
            m, read(folder, f"{b.scale}_admin_0_countries"), b.simplify, b.min_land
        ),
        "water": polygon_layer(m, read(folder, f"{b.scale}_lakes"), b.simplify, b.min_lake),
        "rivers": rivers,
        "borders": line_layer(
            m, read(folder, f"{b.scale}_admin_0_boundary_lines_land"), b.simplify, 0.0
        ),
        "attribution": ATTRIBUTION,
    }


def main() -> None:
    folder = Path(sys.argv[1])
    OUT_DIR.mkdir(exist_ok=True)
    for map_id in BUILDS:
        layers = build(folder, map_id)
        text = json.dumps(layers, separators=(",", ":")) + "\n"
        (OUT_DIR / f"{map_id}.json").write_text(text)
        counts = {k: len(v) for k, v in layers.items() if isinstance(v, list)}
        size, zipped = len(text.encode()), len(gzip.compress(text.encode()))
        print(f"{map_id}: {size / 1000:.0f} KB, {zipped / 1000:.0f} KB gzipped, {counts}")


if __name__ == "__main__":
    main()
