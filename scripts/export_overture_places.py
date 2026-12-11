#!/usr/bin/env python3
"""Export *real* Overture Maps places within a selected Malaysia bbox.

Optional development-time step, NOT called by the mobile app.
Requires: pip install duckdb
Usage: python scripts/export_overture_places.py --bbox 101.35,2.75,102.1,3.65
This scans official public Overture GeoParquet and can incur network traffic.
The exported file is loaded by the MapLibre explorer at runtime.
Review attribution/licence requirements before any public release.
"""
import argparse
from pathlib import Path
import duckdb

def main():
    p = argparse.ArgumentParser()
    p.add_argument("--release", default="2026-11-18.0")
    p.add_argument("--bbox", default="101.35,2.75,102.10,3.65",
                   help="west,south,east,north (WGS84)")
    p.add_argument("--output", default="navigator_app/assets/overture_places.geojson")
    args = p.parse_args()
    w, s, e, n = [float(x) for x in args.bbox.split(",")]
    if not (90 <= w < e <= 120 and -1 <= s < n <= 8):
        raise SystemExit("Bounding box mesti dalam Malaysia.")
    if not all(c.isdigit() or c in ".-" for c in args.release):
        raise SystemExit("Release tidak sah.")
    out = Path(args.output)
    out.parent.mkdir(parents=True, exist_ok=True)
    target = ("s3://overturemaps-us-west-2/release/"
              f"{args.release}/theme=places/type=place/*.parquet")
    con = duckdb.connect()
    con.execute("INSTALL spatial; LOAD spatial;")
    con.execute("INSTALL httpfs; LOAD httpfs;")
    con.execute("SET s3_region='us-west-2';")
    sql = f"""
      COPY (
        SELECT names.primary AS name,
               categories.primary AS category,
               id,
               geometry
          FROM read_parquet('{target}', hive_partitioning=1)
         WHERE bbox.xmin BETWEEN {w} AND {e}
           AND bbox.ymin BETWEEN {s} AND {n}
           AND names.primary IS NOT NULL
         LIMIT 2000
      ) TO '{str(out).replace("'", "''")}'
      WITH (FORMAT GDAL, DRIVER 'GeoJSON', SRS 'EPSG:4326')
    """
    con.execute(sql)
    print(f"Exported official Overture places to {out}")

if __name__ == "__main__":
    main()
