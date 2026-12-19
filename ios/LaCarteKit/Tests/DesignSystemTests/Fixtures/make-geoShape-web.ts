// Writes geoShape-web.json: the web's geoShape.ts run on France (api/tests/fixtures/geo/france.json) at one zoom, for
// GeoShapeTests to check the Swift port point for point. From the repo root, with the web's geoShape.ts:
//   node ios/LaCarteKit/Tests/DesignSystemTests/Fixtures/make-geoShape-web.ts web/src/lib/geoShape.ts
import { readFileSync, writeFileSync } from "node:fs";
import { resolve } from "node:path";

const { joinLines, shapeLake, shapeLand, shapeLines, snapRing } = await import(resolve(process.argv[2]!));
const france = JSON.parse(readFileSync("api/tests/fixtures/geo/france.json", "utf8"));
// Brest's start on a 402 pt wide phone: 201 pt a unit at zoom 1, zoom bucket 2^1.5.
const unitsPerPt = 1 / (201 * 2 ** 1.5);
const island = france.land[75];  // 285 points
const lake = france.water[0];  // Lake Geneva
const rivers = joinLines(france.rivers);
const out = {
  unitsPerPt,
  island: 75,
  lake: 0,
  cells: snapRing(island[0], 6 * unitsPerPt),
  land: shapeLand(island, unitsPerPt),
  lakes: shapeLake(lake, unitsPerPt),
  rivers: shapeLines(rivers, unitsPerPt, 40).slice(0, 3),
  joinedRivers: rivers.length,
};
writeFileSync(resolve(import.meta.dirname, "geoShape-web.json"), JSON.stringify(out) + "\n");
