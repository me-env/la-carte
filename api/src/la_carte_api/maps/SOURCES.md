# Area maps: sources (spec 056)

Base maps of `location` cards, served by `GET /maps/{id}` (`geo.area_map`).

## france.json, world.json

- Source: [Natural Earth](https://www.naturalearthdata.com/), public domain ("Made with Natural Earth.").
  GeoJSON from <https://github.com/nvkelso/natural-earth-vector> (`geojson/`), version 5.2.0-pre,
  commit `ca96624a56bd` (2022-06-02), downloaded 2026-12-16.
- Built by `api/scripts/build_areamaps.py`: projected with `geo.MAPS`, clipped to ±1.6 frame
  units, simplified (Douglas-Peucker), rounded to 4 decimals. No names are kept.
- Rivers: Natural Earth draws them with vertices 2-4 km apart, which read as straight runs when
  zoomed in, so they are rounded off (each pass cuts every corner a quarter of the way in; the
  line moves well under 1 km, ends kept). A tributary's end is moved onto the river it joins, so
  confluences (Saône into the Rhône at Lyon, Ariège into the Garonne) meet.

| Map | Layer | Dataset | Filter |
|---|---|---|---|
| france | land | `ne_10m_admin_0_countries` | countries dissolved into one polygon per land mass; area ≥ 0.000002 unit² (holes too) |
| france | water | `ne_10m_lakes` | area ≥ 0.00002 unit² |
| france | rivers | `ne_10m_rivers_lake_centerlines`, `ne_10m_rivers_europe` | `scalerank` ≤ 6, plus by name: Saône (`Sane` below the Doubs, `Saône` above it in the europe file), Doubs, Dordogne; pieces joined end to end (ends ≤ 1 km apart closed); length ≥ 0.01 unit; rounded off (2 Chaikin passes) |
| france | borders | `ne_10m_admin_0_boundary_lines_land` | land borders only (no coasts) |
| world | land | `ne_50m_admin_0_countries` | countries dissolved into one polygon per land mass; area ≥ 0.000004 unit² (holes too: the Caspian stays) |
| world | water | `ne_50m_lakes` | area ≥ 0.00003 unit² |
| world | borders | `ne_50m_admin_0_boundary_lines_land` | land borders only (no coasts) |

Borders come from Natural Earth's land-boundary lines rather than from the country polygons, so
coasts are never drawn as borders. Land is dissolved because the clients draw the coast by
stroking every land ring and filling land on top: an edge shared by two countries, simplified
per zoom on each side, would leak a sliver of coast (Swiss/Italian border, Indochina).

## paris (no file)

Built at runtime from the Paris metro bundle and its base map (`../networks/SOURCES.md`, spec
049/051): OpenStreetMap water, parks and roads (ODbL) and the metro tracks in line colours; no
station dots, no landmark labels.
