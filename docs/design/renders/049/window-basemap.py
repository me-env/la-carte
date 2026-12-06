"""Spec 049 mockup (architect, reference only): server window + OSM base map + OSM track shapes -> transit.map JSON.
Usage: python window-basemap.py <station> <station|lines> [min radius km]; not the production builder (049a writes that)."""
import json, math, sys, heapq, unicodedata, re
from shapely.geometry import Polygon, MultiPolygon, LineString, box, Point
from shapely.ops import unary_union
D = "api/src/la_carte_api/networks/paris-metro.json"  # run from the repo root
S = "data/"  # Overpass extracts (out geom): water.json, parks.json, roads.json, subway.json (route=subway relations)
K, FACTOR, RMIN, RMAX = 8, 1.1, float(sys.argv[3]) if len(sys.argv) > 3 else 1.2, 2.5
EXT = 1.14          # the fade band beyond -1..1 (20 pt of 150 pt per unit)
TOL = 0.006         # simplification, normalised units (~1 pt)
PARK_MIN_HA = 3
LANDMARKS = [("Eiffel Tower",48.8584,2.2945),("Louvre",48.8606,2.3376),("Notre-Dame",48.8530,2.3499),
 ("Sacré-Cœur",48.8867,2.3431),("Arc de Triomphe",48.8738,2.2950),("Panthéon",48.8462,2.3464),
 ("Invalides",48.8550,2.3125),("Pompidou Centre",48.8607,2.3522),("Opéra Garnier",48.8720,2.3316),
 ("Grand Palais",48.8661,2.3125),("Musée d'Orsay",48.8600,2.3266),("Luxembourg Gardens",48.8462,2.3372),
 ("Tuileries Garden",48.8635,2.3275),("Sainte-Chapelle",48.8554,2.3450),("Montparnasse Tower",48.8421,2.3219),
 ("Place Vendôme",48.8675,2.3294),("Place des Vosges",48.8556,2.3655),("Canal Saint-Martin",48.8710,2.3650),
 ("Champ de Mars",48.8556,2.2986),("Bercy Park",48.8358,2.3826),("Jardin des Plantes",48.8440,2.3590),
 ("Père Lachaise",48.8614,2.3933),("Buttes-Chaumont Park",48.8809,2.3828),("Bastille",48.8532,2.3691)]
GENERIC = {"place","gare","porte","pont","musee","jardin","parc","park","tour","tower","rue","saint","sainte","garden","gardens","centre","palais","grand","canal","cour"}
def words(s):
    s = unicodedata.normalize("NFKD", s).encode("ascii","ignore").decode().lower()
    return {w for w in re.split(r"[^a-z]+", s) if len(w) >= 4 and w not in GENERIC}

def load(f): return json.load(open(S+f))["elements"]
def ring(geom): return [(p["lon"], p["lat"]) for p in geom]
def polys(elements):
    out = []
    for e in elements:
        try:
            if e["type"] == "way" and len(e.get("geometry",[])) >= 4: out.append(Polygon(ring(e["geometry"])).buffer(0))
            elif e["type"] == "relation":
                outer = [LineString(ring(m["geometry"])) for m in e["members"] if m.get("role")=="outer" and m.get("geometry")]
                inner = [LineString(ring(m["geometry"])) for m in e["members"] if m.get("role")=="inner" and m.get("geometry")]
                from shapely.ops import polygonize
                o = unary_union(list(polygonize(unary_union(outer)))) if outer else None
                if o is None or o.is_empty: continue
                if inner:
                    i = unary_union(list(polygonize(unary_union(inner))))
                    o = o.difference(i)
                out.append(o.buffer(0))
        except Exception: pass
    return out

def build(target, ask):
    d = json.load(open(D)); P = {s["name"]:(s["lat"],s["lon"]) for s in d["stations"]}
    o = P[target]; c = math.cos(math.radians(o[0]))
    km = lambda lat, lon: ((lon-o[1])*111.32*c, (lat-o[0])*111.32)
    xy = lambda n: km(*P[n])
    ds = sorted(math.hypot(*xy(m)) for m in P if m != target)
    r = min(max(ds[min(K-1,len(ds)-1)]*FACTOR, RMIN), RMAX)
    norm = lambda x, y: (x/r, -y/r)
    inside = lambda n: max(map(abs, xy(n))) <= r
    win = box(-1, -1, 1, 1); ext = box(-EXT, -EXT, EXT, EXT)
    def tonorm(lon, lat): x, y = km(lat, lon); return norm(x, y)
    order = [l["line"] for l in d["lines"]]
    serving = [l["line"] for l in d["lines"] if any(target in p for p in l["paths"])]
    # Track shapes: per line, graph of its OSM route ways; edge path = shortest path between nearest nodes.
    rels = load("subway.json")
    graphs = {}
    for rel in rels:
        ref = rel["tags"].get("ref"); g = graphs.setdefault(ref, {})
        for m in rel["members"]:
            if m["type"] != "way" or m.get("role") not in ("", None) or not m.get("geometry"): continue
            pts = [(p["lat"], p["lon"]) for p in m["geometry"]]
            for a, b in zip(pts, pts[1:]):
                w = math.dist(km(*a), km(*b))
                g.setdefault(a, {})[b] = w; g.setdefault(b, {})[a] = w
    def track(line, a, b):
        g = graphs.get(line)
        if not g: return None
        near = lambda q: min(g, key=lambda n: math.dist(km(*n), km(*q)))
        s, t = near(P[a]), near(P[b])
        if math.dist(km(*s), xy(a)) > 0.25 or math.dist(km(*t), xy(b)) > 0.25: return None
        dist = {s: 0}; prev = {}; h = [(0, s)]
        while h:
            dd, n = heapq.heappop(h)
            if n == t: break
            if dd > dist[n]: continue
            for m, w in g[n].items():
                if dd + w < dist.get(m, 1e9): dist[m] = dd + w; prev[m] = n; heapq.heappush(h, (dd+w, m))
        if t not in dist: return None
        straight = math.dist(xy(a), xy(b))
        if dist[t] > 2.2 * straight + 0.3: return None
        path = [t]
        while path[-1] != s: path.append(prev[path[-1]])
        path.reverse()
        return [norm(*km(*p)) for p in path]
    nb = set(); edges = {}
    for l in d["lines"]:
        if ask == "lines" and l["line"] not in serving: continue
        for p in l["paths"]:
            for a, b in zip(p, p[1:]):
                if target in (a, b): nb.add(b if a == target else a)
                ls = LineString([norm(*xy(a)), norm(*xy(b))])
                if ls.intersects(win):
                    key = tuple(sorted((a, b)))
                    edges.setdefault(key, [])
                    if l["line"] not in edges[key]: edges[key].append(l["line"])
    if ask == "lines":  # neighbours on any line are labelled
        for l in d["lines"]:
            for p in l["paths"]:
                for a, b in zip(p, p[1:]):
                    if target in (a, b): nb.add(b if a == target else a)
    names = {n for k in edges for n in k} | {n for n in P if inside(n)} | {target}
    names = sorted(names, key=lambda n: (n != target, not inside(n), math.hypot(*xy(n))))
    idx = {n: i for i, n in enumerate(names)}
    st = [{"name": n if (n == target or (n in nb and inside(n))) else None,
           "x": round(norm(*xy(n))[0], 3), "y": round(norm(*xy(n))[1], 3), "inside": inside(n)} for n in names]
    E = []
    for (a, b), ls_ in edges.items():
        ls_ = sorted(ls_, key=order.index)
        pts = track(ls_[0], a, b)
        flat = []
        if pts and len(pts) > 2:
            simp = LineString(pts).simplify(TOL)
            inner = list(simp.coords)[1:-1]
            # orient from a to b
            if math.dist(pts[0], norm(*xy(a))) > math.dist(pts[0], norm(*xy(b))): inner = inner[::-1]
            flat = [round(v, 3) for q in inner for v in q]
        E.append({"a": idx[a], "b": idx[b], "lines": ls_, "points": flat})
    used = [l for l in order if any(l in e["lines"] for e in E)]
    # Base map (OSM), clipped to the window + fade band, simplified.
    def clipped_polys(elements, min_ha=0):
        res = []
        for g in polys(elements):
            if min_ha and g.area * (111.32*c*111.32) * 100 < min_ha: continue
            from shapely import affinity
            n = affinity.affine_transform(g, [111.32*c/r, 0, 0, -111.32/r, -o[1]*111.32*c/r, o[0]*111.32/r])
            n = n.intersection(ext).simplify(TOL)
            if n.is_empty: continue
            for pg in (n.geoms if hasattr(n, "geoms") else [n]):
                if pg.geom_type != "Polygon" or pg.area < 0.0004: continue
                res.append([[round(v, 3) for q in rg.coords for v in q] for rg in [pg.exterior, *pg.interiors]])
        return res
    water = clipped_polys(load("water.json"))
    parks = clipped_polys(load("parks.json"), PARK_MIN_HA)
    roads = []
    from shapely import affinity
    lines_ = [LineString(ring(e["geometry"])) for e in load("roads.json") if e["type"] == "way" and len(e.get("geometry", [])) > 1]
    merged = unary_union(lines_)
    from shapely.ops import linemerge
    merged = linemerge(merged) if merged.geom_type == "MultiLineString" else merged
    n = affinity.affine_transform(merged, [111.32*c/r, 0, 0, -111.32/r, -o[1]*111.32*c/r, o[0]*111.32/r]).intersection(ext).simplify(TOL)
    for g in (n.geoms if hasattr(n, "geoms") else [n]):
        if g.geom_type == "LineString" and g.length > 0.03: roads.append([round(v, 3) for q in g.coords for v in q])
    tw = words(target)
    places = []
    for name, lat, lon in LANDMARKS:
        x, y = tonorm(lon, lat)
        if max(abs(x), abs(y)) <= 0.95 and not (words(name) & tw):
            places.append({"name": name, "x": round(x, 3), "y": round(y, 3)})
    return {"ask": ask, "radius_km": round(r, 2), "stations": st, "edges": E,
            "lines": [{"line": l, "color": next(x["color"] for x in d["lines"] if x["line"] == l),
                       "text_color": next(x["text_color"] for x in d["lines"] if x["line"] == l)} for l in used],
            "serving": serving,
            "base": {"water": water, "parks": parks, "roads": roads, "places": places},
            "attribution": "Data: Île-de-France Mobilités, © OpenStreetMap contributors (ODbL)"}

if __name__ == "__main__":
    out = build(sys.argv[1], sys.argv[2])
    s = json.dumps(out, ensure_ascii=False, separators=(",", ":"))
    b = json.dumps(out["base"], separators=(",", ":"))
    print(sys.argv[1], sys.argv[2], len(s), "bytes total,", len(b), "base,", out["radius_km"], "km,", len(out["stations"]), "stations,", len(out["edges"]), "edges,", sum(1 for e in out["edges"] if e["points"]), "shaped,", [p["name"] for p in out["base"]["places"]], file=sys.stderr)
    print(s)
