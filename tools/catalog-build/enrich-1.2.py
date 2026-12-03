#!/usr/bin/env python3
"""1.2 catalog update: add per-movie `posterPath` (TMDB poster_path) and `related` (catalog films from TMDB
recommendations + similar, as [{"movieId": ...}], max 6), and the top-level `offerLinks` map (official
provider pages, no tracking; hand-kept in offer-links.json). Only adds keys; every other field is kept.
Token: env TMDB_API_TOKEN only (via streaming.api; never printed).
Usage: enrich.py IN.json OUT.json
"""
import json, os, sys
sys.path.insert(0, os.environ.get("MRT_CATALOG_TOOLS", "/workspace/mrt-catalog"))  # streaming.py (TMDB client)
from streaming import api

RELATED_MAX = 6
src, dst = sys.argv[1], sys.argv[2]
cat = json.load(open(src))
by_tmdb = {m["tmdbId"]: m["id"] for m in cat["movies"] if m.get("tmdbId")}
stats = {"posters": 0, "withRelated": 0, "relatedRefs": 0, "noTmdb": 0}
for m in cat["movies"]:
    tid = m.get("tmdbId")
    if not tid:
        stats["noTmdb"] += 1; continue
    d = api(f"/movie/{tid}", append_to_response="recommendations,similar", language="en-US") or {}
    if d.get("poster_path"):
        m["posterPath"] = d["poster_path"]; stats["posters"] += 1
    rel, seen = [], set()
    for key in ("recommendations", "similar"):
        for r in (d.get(key) or {}).get("results", []):
            mid = by_tmdb.get(r.get("id"))
            if mid and mid != m["id"] and mid not in seen:
                seen.add(mid); rel.append({"movieId": mid})
    if rel:
        m["related"] = rel[:RELATED_MAX]; stats["withRelated"] += 1; stats["relatedRefs"] += len(m["related"])
links = json.load(open(os.path.join(os.path.dirname(os.path.abspath(__file__)), "offer-links.json")))
cat["offerLinks"] = dict(sorted(links.items()))
with open(dst, "w") as f:
    json.dump(cat, f, indent=2, ensure_ascii=False); f.write("\n")
print(json.dumps(stats))
