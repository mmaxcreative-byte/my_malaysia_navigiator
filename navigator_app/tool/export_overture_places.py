#!/usr/bin/env python3
"""Build a SMALL, genuine Overture Places GeoJSON cache for Malaysian cities.

Requires: pip install overturemaps
Source: Overture's official public GeoParquet releases via official CLI.
This cache is a regional preview, NOT a complete Malaysia POI database.
No placeholder/fabricated coordinates or company names are introduced.
"""
import json
import subprocess
import tempfile
import time
from pathlib import Path

OUTPUT = Path("navigator_app/assets/overture_places.geojson")
# Compact city centres and nearby locations; expand responsibly as needed.
REGIONS = {
    "Kuala Lumpur / Sri Petaling": (101.625, 3.045, 101.745, 3.185),
    "Subang / Putra Heights": (101.48, 2.955, 101.625, 3.100),
    "Muar": (102.49, 2.03, 102.61, 2.14),
    "Johor Bahru": (103.725, 1.445, 103.825, 1.540),
    "Georgetown": (100.305, 5.375, 100.365, 5.445),
    "Melaka": (102.225, 2.175, 102.285, 2.235),
    "Ipoh": (101.060, 4.565, 101.130, 4.645),
    "Kuantan": (103.285, 3.790, 103.355, 3.860),
    "Kota Bharu": (102.225, 6.095, 102.290, 6.165),
    "Kuching": (110.315, 1.515, 110.380, 1.580),
    "Kota Kinabalu": (116.055, 5.945, 116.125, 6.015),
}
PER_REGION = 400
# Overture's catalogue sometimes answers HTTP 429 (too many requests).
# Wait and try the same region again before giving up on it.
RETRY_WAITS = (20, 60)


def load_features(filename: Path):
    # CLI -f geojsonseq outputs one GeoJSON Feature per line.
    for line in filename.open(encoding="utf-8"):
        raw = line.lstrip("\x1e").strip()
        if not raw:
            continue
        data = json.loads(raw)
        if data.get("type") == "Feature":
            yield data
        elif data.get("type") == "FeatureCollection":
            yield from data.get("features", [])


def prepare():
    result = []
    seen = set()
    failures = []
    with tempfile.TemporaryDirectory() as temp:
        for label, bbox in REGIONS.items():
            target = Path(temp) / (label.split("/")[0].strip().replace(" ", "_") + ".geojsonseq")
            command = [
                "overturemaps", "download", "-f", "geojsonseq",
                "--type=place", "--bbox=" + ",".join(map(str, bbox)),
                "-o", str(target),
            ]
            error = None
            for attempt in range(len(RETRY_WAITS) + 1):
                try:
                    subprocess.run(command, check=True, timeout=200)
                    error = None
                    break
                except (subprocess.SubprocessError, OSError) as exc:
                    error = exc
                    if attempt < len(RETRY_WAITS):
                        wait = RETRY_WAITS[attempt]
                        print(f"{label}: download failed ({exc}); retrying in {wait}s")
                        time.sleep(wait)
            if error is not None:
                failures.append(label + ": " + str(error))
                continue
            count = 0
            for feature in load_features(target):
                if not isinstance(feature, dict):
                    continue
                geom = feature.get("geometry", {})
                props = feature.get("properties", {})
                if not isinstance(geom, dict) or geom.get("type") != "Point" or not isinstance(props, dict):
                    continue
                coords = geom.get("coordinates", [])
                names = props.get("names", {})
                name = props.get("name") or (names.get("primary") if isinstance(names, dict) else None)
                if not name or not isinstance(name, str) or not isinstance(coords, list) or len(coords) < 2:
                    continue
                lng, lat = coords[:2]
                if not isinstance(lat, (int, float)) or not isinstance(lng, (int, float)):
                    continue
                if not (0.8 <= lat <= 7.7 and 99.0 <= lng <= 119.6):
                    continue
                identity = feature.get("id") or props.get("id") or (round(lng, 6), round(lat, 6), name)
                if str(identity) in seen:
                    continue
                seen.add(str(identity))
                result.append({
                    "type": "Feature",
                    "geometry": {"type": "Point", "coordinates": [lng, lat]},
                    "properties": {"name": name.strip(), "source": "Overture Maps",
                                   "overture_id": str(identity)},
                })
                count += 1
                if count >= PER_REGION:
                    break
            print(f"{label}: {count} real Overture POI")
    if not result:
        raise RuntimeError("No verified Overture Places downloaded; keeping existing dataset unchanged.")
    OUTPUT.parent.mkdir(parents=True, exist_ok=True)
    OUTPUT.write_text(json.dumps({
        "type": "FeatureCollection",
        "features": result,
    }, ensure_ascii=False, separators=(",", ":")) + "\n", encoding="utf-8")
    print(f"Saved {len(result)} real places to {OUTPUT} ({OUTPUT.stat().st_size} bytes)")
    for failure in failures:
        print("Source temporarily unavailable:", failure)


if __name__ == "__main__":
    prepare()
