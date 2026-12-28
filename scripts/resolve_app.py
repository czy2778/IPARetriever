#!/usr/bin/env python3
"""Resolve App Store query -> metadata JSON (works without Apple cookies)."""
import json
import sys
from pathlib import Path

sys.path.insert(0, str(Path(__file__).resolve().parent))
from fetch_ipa import lookup_app  # noqa: E402

if __name__ == "__main__":
    query = sys.argv[1]
    country = sys.argv[2] if len(sys.argv) > 2 else "cn"
    app = lookup_app(query, country)
    if not app:
        print("{}", end="")
        sys.exit(2)
    safe = {
        "trackId": str(app.get("trackId", "")),
        "trackName": app.get("trackName", ""),
        "bundleId": app.get("bundleId", ""),
        "version": app.get("version", ""),
        "sellerName": app.get("sellerName", ""),
        "artworkUrl": app.get("artworkUrl512") or app.get("artworkUrl100") or "",
        "country": country,
        "trackViewUrl": app.get("trackViewUrl", ""),
    }
    print(json.dumps(safe, ensure_ascii=False))
