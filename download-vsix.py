#!/usr/bin/env python3
"""
Download VS Code VSIX packages listed in a metadata JSON file.

This script is intended to be the most portable downloader in the bundle:
Windows / Linux / macOS can all run it as long as Python 3 is available.

Examples:
  python download-vsix.py
  python download-vsix.py --metadata metadata/microsate-20260703.json --out-dir vsix --force
  python download-vsix.py --target-platform linux-x64 --out-dir vsix-linux-x64

Note:
  --target-platform only overrides items that already have a non-null
  targetPlatform in the metadata. This is useful for cpptools.
"""

from __future__ import annotations

import argparse
import json
import os
import sys
import time
import urllib.error
import urllib.request
import zipfile
from pathlib import Path
from typing import Any, Dict, Iterable, Optional

MARKETPLACE_BASE = "https://marketplace.visualstudio.com/_apis/public/gallery/publishers"


def normalize_path(value: Optional[str], default: str = "vsix") -> Path:
    text = value or default
    # Metadata may be written in Windows style, e.g. .\\vsix. Normalize it for Linux/macOS.
    text = text.replace("\\", os.sep).replace("/", os.sep)
    return Path(text)


def package_url(ext: Dict[str, Any], override_target_platform: Optional[str] = None) -> str:
    if ext.get("url"):
        return str(ext["url"])

    publisher = str(ext.get("publisher") or "").strip()
    extension = str(ext.get("extension") or "").strip()
    if not publisher or not extension:
        raise ValueError(f"Invalid extension item; publisher/extension is empty: {ext!r}")

    version = str(ext.get("version") or "latest").strip() or "latest"
    url = f"{MARKETPLACE_BASE}/{publisher}/vsextensions/{extension}/{version}/vspackage"

    target_platform = ext.get("targetPlatform")
    if override_target_platform is not None and target_platform not in (None, ""):
        target_platform = override_target_platform

    if target_platform not in (None, ""):
        url += f"?targetPlatform={target_platform}"

    return url


def file_name(ext: Dict[str, Any]) -> str:
    name = str(ext.get("fileName") or "").strip()
    if name:
        return name
    publisher = str(ext.get("publisher") or "").strip()
    extension = str(ext.get("extension") or "").strip()
    version = str(ext.get("version") or "latest").strip() or "latest"
    return f"{publisher}.{extension}-{version}.vsix"


def enabled_extensions(meta: Dict[str, Any]) -> Iterable[Dict[str, Any]]:
    for ext in meta.get("extensions", []):
        if ext.get("enabled", True) is not False:
            yield ext


def download_file(url: str, dest: Path, force: bool = False, retries: int = 3) -> None:
    if dest.exists() and dest.stat().st_size > 0 and not force:
        print(f"[skip] {dest.name} already exists. Use --force to overwrite.")
        return

    dest.parent.mkdir(parents=True, exist_ok=True)
    tmp = dest.with_name(dest.name + ".tmp")
    if tmp.exists():
        tmp.unlink()

    last_error: Optional[BaseException] = None
    for attempt in range(1, retries + 1):
        try:
            request = urllib.request.Request(
                url,
                headers={
                    "User-Agent": "vsix-offline-bundle/1.0",
                    "Accept": "application/octet-stream,*/*",
                },
            )
            with urllib.request.urlopen(request, timeout=180) as response, tmp.open("wb") as out:
                while True:
                    chunk = response.read(1024 * 1024)
                    if not chunk:
                        break
                    out.write(chunk)

            if tmp.stat().st_size <= 0:
                raise RuntimeError("downloaded file is empty")

            if not zipfile.is_zipfile(str(tmp)):
                raise RuntimeError("downloaded file is not a valid VSIX (zip) archive")

            tmp.replace(dest)
            print(f"[ ok ] {dest.name} ({dest.stat().st_size} bytes)")
            return
        except (urllib.error.URLError, TimeoutError, OSError, RuntimeError) as exc:
            last_error = exc
            if tmp.exists():
                try:
                    tmp.unlink()
                except OSError:
                    pass
            if attempt < retries:
                print(f"[warn] retry {attempt}/{retries}: {dest.name}: {exc}")
                time.sleep(2)

    raise RuntimeError(f"Download failed after {retries} attempts: {dest.name}: {last_error}")


def main(argv: Optional[list[str]] = None) -> int:
    parser = argparse.ArgumentParser(description="Download VS Code VSIX packages from metadata JSON.")
    parser.add_argument("--metadata", default="metadata/microsate-20260703.json", help="metadata JSON path")
    parser.add_argument("--out-dir", default=None, help="output VSIX directory; defaults to metadata.downloadDirectory")
    parser.add_argument("--force", action="store_true", help="overwrite existing VSIX files")
    parser.add_argument("--dry-run", action="store_true", help="print resolved URLs without downloading")
    parser.add_argument(
        "--target-platform",
        default=None,
        help=(
            "override targetPlatform for metadata items that already define targetPlatform, "
            "for example win32-x64, linux-x64, darwin-arm64"
        ),
    )
    args = parser.parse_args(argv)

    metadata_path = Path(args.metadata)
    if not metadata_path.exists():
        print(f"Metadata file not found: {metadata_path}", file=sys.stderr)
        return 2

    with metadata_path.open("r", encoding="utf-8") as f:
        meta = json.load(f)

    out_dir = normalize_path(args.out_dir or meta.get("downloadDirectory"), "vsix")

    exts = list(enabled_extensions(meta))
    if not exts:
        print(f"No enabled extensions in metadata file: {metadata_path}", file=sys.stderr)
        return 2

    # Clean old .vsix files before downloading
    old_vsix = list(out_dir.glob("*.vsix"))
    if old_vsix:
        print(f"Cleaning {len(old_vsix)} old .vsix file(s) in {out_dir} ...")
        for f in old_vsix:
            f.unlink()
            print(f"  removed: {f.name}")

    print(f"Metadata : {metadata_path}")
    print(f"Out dir  : {out_dir}")
    if args.target_platform:
        print(f"Target override for platform-specific items: {args.target_platform}")

    for ext in exts:
        ext_id = ext.get("id") or f"{ext.get('publisher')}.{ext.get('extension')}"
        name = file_name(ext)
        url = package_url(ext, args.target_platform)
        dest = out_dir / name
        print(f"[down] {ext_id} -> {name}")
        print(f"       {url}")
        if not args.dry_run:
            download_file(url, dest, args.force)

    print(f"Done. VSIX files are in: {out_dir}")
    return 0


if __name__ == "__main__":
    raise SystemExit(main())
