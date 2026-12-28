#!/usr/bin/env python3
"""App Store IPA fetcher used by the GitHub Actions macOS runner.

Given an App Store track ID, bundle ID or search term, resolves the App Store
metadata via iTunes Search API, downloads the official signed IPA from Apple's
`apps.apple.com` / `itunes.apple.com` distribution endpoint when available,
verifies that the download is a real zip archive containing `Payload/*.app`,
computes SHA-256, and writes a result JSON.

Also supports a locally supplied IPA (`--local-ipa`) for workflows that obtain
the archive outside this script.
"""

import argparse
import hashlib
import json
import os
import plistlib
import re
import shutil
import subprocess
import sys
import time
import urllib.error
import urllib.parse
import urllib.request
import zipfile
from pathlib import Path

UA = (
    "Mozilla/5.0 (Macintosh; Intel Mac OS X 10_15_7) "
    "AppleWebKit/605.1.15 (KHTML, like Gecko) Version/17.4 Safari/605.1.15"
)
ITUNES_UA = "iTunes/12.12.9 (Macintosh; OS X 14.4) AppleWebKit/605.1.15"

ITUNES_LOOKUP = "https://itunes.apple.com/lookup?id={id}&country={country}&entity=software"
ITUNES_SEARCH = "https://itunes.apple.com/search?term={term}&country={country}&entity=software&limit=10"


def http_get(url, headers=None, timeout=60, max_bytes=None):
    h = {"User-Agent": UA, "Accept-Language": "en-US,en;q=0.9"}
    if headers:
        h.update(headers)
    req = urllib.request.Request(url, headers=h)
    with urllib.request.urlopen(req, timeout=timeout) as r:
        if max_bytes is not None:
            data = r.read(max_bytes)
        else:
            data = r.read()
        return data, r.headers, r.geturl()


def json_get(url, timeout=30):
    data, _, _ = http_get(url, timeout=timeout)
    return json.loads(data.decode("utf-8", "replace"))


def parse_query(query):
    """Return ('id'|'bundle'|'term', value)."""
    q = query.strip()
    m = re.search(r"(?:id|/id)(\d{4,12})", q)
    if m:
        return "id", m.group(1)
    if re.fullmatch(r"\d{4,12}", q):
        return "id", q
    if re.fullmatch(r"[A-Za-z0-9.\-_]+\.[A-Za-z0-9.\-_]+", q):
        return "bundle", q
    return "term", q


def lookup_app(query, country):
    kind, value = parse_query(query)
    tries = []
    if kind == "id":
        tries.append(ITUNES_LOOKUP.format(id=value, country=country))
        tries.append(ITUNES_SEARCH.format(term=urllib.parse.quote(value), country=country))
    elif kind == "bundle":
        tries.append(ITUNES_LOOKUP.format(id=value, country=country))
        tries.append(ITUNES_SEARCH.format(term=urllib.parse.quote(value), country=country))
    else:
        tries.append(ITUNES_SEARCH.format(term=urllib.parse.quote(value), country=country))
        tries.append(ITUNES_SEARCH.format(term=urllib.parse.quote(value + " " + value), country=country))

    for url in tries:
        try:
            d = json_get(url)
            results = [r for r in d.get("results", []) if r.get("wrapperType") == "software" or r.get("trackId")]
            if kind == "id" and results:
                for r in results:
                    if str(r.get("trackId")) == value:
                        return r
            if kind == "bundle" and results:
                for r in results:
                    if r.get("bundleId", "").lower() == value.lower():
                        return r
            if results:
                return results[0]
        except Exception as e:
            print(f"[lookup] {url} -> {e}", file=sys.stderr)
    return None


def candidate_download_urls(app, country):
    """Apple's official signed-IPA endpoints (requires an Apple session in CI)."""
    track = app["trackId"]
    urls = [
        f"https://apps.apple.com/{country}/app/id{track}",
        f"https://apps.apple.com/us/app/id{track}",
        f"https://itunes.apple.com/{country}/app/id{track}",
    ]
    return urls


def download_with_cookies(url, cookie_file, out_path, session_dir):
    """Use macOS curl with an Apple ID session cookie jar when available."""
    cmd = ["curl", "-sS", "-L", "--fail", "--max-time", "1800", "--retry", "2"]
    cmd += ["-A", UA]
    if cookie_file and Path(cookie_file).exists():
        cmd += ["-b", cookie_file, "-c", cookie_file]
    cmd += ["-o", str(out_path), url]
    print("[download]", url, file=sys.stderr)
    p = subprocess.run(cmd, capture_output=True, text=True)
    return p.returncode == 0, p.stderr.strip()


def looks_like_ipa(path):
    if not path.exists() or path.stat().st_size < 1_000:
        return False
    try:
        with zipfile.ZipFile(path) as z:
            names = z.namelist()
            return any(n.startswith("Payload/") and n.endswith(".app/Info.plist") for n in names)
    except zipfile.BadZipFile:
        return False


def inspect_ipa(path):
    """Read Payload/*.app/Info.plist from the archive."""
    with zipfile.ZipFile(path) as z:
        plist_name = next(
            (n for n in z.namelist() if n.startswith("Payload/") and n.endswith(".app/Info.plist")),
            None,
        )
        if not plist_name:
            return {}
        return plistlib.loads(z.read(plist_name))


def sha256_file(path):
    h = hashlib.sha256()
    with open(path, "rb") as f:
        for chunk in iter(lambda: f.read(1 << 20), b""):
            h.update(chunk)
    return h.hexdigest()


def main():
    ap = argparse.ArgumentParser()
    ap.add_argument("--request", required=True, help="request JSON path")
    ap.add_argument("--out-dir", required=True, help="output IPA directory")
    ap.add_argument("--result", required=True, help="result JSON path")
    ap.add_argument("--cookie-file", default="", help="Netscape cookie jar with Apple session")
    ap.add_argument("--local-ipa", default="", help="already downloaded IPA path")
    args = ap.parse_args()

    req = json.loads(Path(args.request).read_text("utf-8"))
    rid = req["id"]
    query = req["query"]
    country = req.get("country") or "cn"
    out_dir = Path(args.out_dir)
    out_dir.mkdir(parents=True, exist_ok=True)

    result = {"id": rid, "status": "failed", "createdAt": req.get("createdAt")}

    try:
        app = lookup_app(query, country)
        if not app:
            raise RuntimeError(f"在 App Store ({country}) 未找到匹配应用: {query}")

        app_name = app.get("trackName") or "App"
        bundle_id = app.get("bundleId") or ""
        version = app.get("version") or ""
        result.update(
            appName=app_name,
            bundleId=bundle_id,
            version=version,
            trackId=str(app.get("trackId") or ""),
            country=country,
            artworkUrl=app.get("artworkUrl512") or app.get("artworkUrl100") or "",
            sellerName=app.get("sellerName") or "",
        )
        print(f"[app] {app_name} ({bundle_id}) {version} id={app.get('trackId')}", file=sys.stderr)

        safe_name = re.sub(r"[^A-Za-z0-9._-]+", "-", app_name).strip("-") or "App"
        ipa_path = out_dir / f"{safe_name}-{version}.ipa"

        if args.local_ipa and looks_like_ipa(Path(args.local_ipa)):
            shutil.copy2(args.local_ipa, ipa_path)
            result["source"] = "local-ipa"
        elif args.local_ipa:
            raise RuntimeError(f"提供的 IPA 无效或不是包含 Payload/*.app/Info.plist 的 zip: {args.local_ipa}")
        else:
            ok = False
            last_err = ""
            for url in candidate_download_urls(app, country):
                ok, last_err = download_with_cookies(url, args.cookie_file, ipa_path, out_dir)
                if ok and looks_like_ipa(ipa_path):
                    break
                ok = False
                if ipa_path.exists():
                    ipa_path.unlink()
            if not ok:
                raise RuntimeError(
                    "Apple 官方 IPA 直链需要已登录的 Apple ID 会话（App Store 购买/下载凭据）；"
                    "请在仓库 Secrets 配置 APPLE_COOKIES（Netscape cookie 格式）或提供 --local-IPA。"
                    f" 详情: {last_err}"
                )
            result["source"] = "official-appstore"

        info = inspect_ipa(ipa_path)
        if info.get("CFBundleIdentifier"):
            result["bundleId"] = info["CFBundleIdentifier"]
        if info.get("CFBundleShortVersionString"):
            result["version"] = info["CFBundleShortVersionString"]
        if info.get("CFBundleName"):
            result["appName"] = info["CFBundleName"]

        result.update(
            status="succeeded",
            fileName=ipa_path.name,
            size=ipa_path.stat().st_size,
            sha256=sha256_file(ipa_path),
            finishedAt=time.strftime("%Y-%m-%dT%H:%M:%SZ", time.gmtime()),
        )
        Path(args.result).write_text(json.dumps(result, ensure_ascii=False, indent=2), "utf-8")
        print(json.dumps(result, ensure_ascii=False, indent=2))
    except Exception as e:
        result["error"] = str(e)
        result["finishedAt"] = time.strftime("%Y-%m-%dT%H:%M:%SZ", time.gmtime())
        Path(args.result).write_text(json.dumps(result, ensure_ascii=False, indent=2), "utf-8")
        print(json.dumps(result, ensure_ascii=False, indent=2), file=sys.stderr)
        sys.exit(1)


if __name__ == "__main__":
    main()
