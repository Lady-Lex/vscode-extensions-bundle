#!/usr/bin/env bash
set -euo pipefail

# Download VS Code VSIX packages listed in metadata JSON.
# Works on Linux/macOS with bash + curl + python3.
#
# Examples:
#   ./download-vsix-unix.sh
#   ./download-vsix-unix.sh --metadata ./metadata/microsate-20260703.json --out-dir ./vsix --force
#   ./download-vsix-unix.sh --target-platform linux-x64 --out-dir ./vsix-linux-x64
#
# Note: --target-platform only overrides items that already define targetPlatform.

SCRIPT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
METADATA_PATH="$SCRIPT_DIR/metadata/microsate-20260703.json"
OUT_DIR=""
FORCE=0
DRY_RUN=0
TARGET_PLATFORM=""

usage() {
  cat <<'EOF'
Usage: ./download-vsix-unix.sh [options]

Options:
  --metadata PATH            Metadata JSON path. Default: ./metadata/microsate-20260703.json beside this script
  --out-dir DIR              Output VSIX directory. Default: metadata.downloadDirectory or ./vsix
  --force                    Overwrite existing VSIX files
  --dry-run                  Print URLs without downloading
  --target-platform VALUE    Override targetPlatform for platform-specific metadata items
                             Examples: win32-x64, linux-x64, darwin-arm64
  -h, --help                 Show this help
EOF
}

while [[ $# -gt 0 ]]; do
  case "$1" in
    --metadata)
      METADATA_PATH="$2"
      shift 2
      ;;
    --out-dir)
      OUT_DIR="$2"
      shift 2
      ;;
    --force)
      FORCE=1
      shift
      ;;
    --dry-run)
      DRY_RUN=1
      shift
      ;;
    --target-platform)
      TARGET_PLATFORM="$2"
      shift 2
      ;;
    -h|--help)
      usage
      exit 0
      ;;
    *)
      echo "Unknown argument: $1" >&2
      usage >&2
      exit 2
      ;;
  esac
done

if ! command -v python3 >/dev/null 2>&1; then
  echo "python3 is required to parse metadata JSON. Use download-vsix.py directly after installing Python 3." >&2
  exit 2
fi

if ! command -v curl >/dev/null 2>&1; then
  echo "curl is required." >&2
  exit 2
fi

if [[ ! -f "$METADATA_PATH" ]]; then
  echo "Metadata file not found: $METADATA_PATH" >&2
  exit 2
fi

if [[ -z "$OUT_DIR" ]]; then
  OUT_DIR="$(python3 - "$METADATA_PATH" <<'PY'
import json, sys
with open(sys.argv[1], 'r', encoding='utf-8') as f:
    meta = json.load(f)
print(meta.get('downloadDirectory') or 'vsix')
PY
)"
fi
# Normalize Windows-style paths such as .\vsix for Unix.
OUT_DIR="${OUT_DIR//\\//}"
mkdir -p "$OUT_DIR"
echo "Cleaning old .vsix files in $OUT_DIR ..."
rm -f "$OUT_DIR"/*.vsix

echo "Metadata : $METADATA_PATH"
echo "Out dir  : $OUT_DIR"
if [[ -n "$TARGET_PLATFORM" ]]; then
  echo "Target override for platform-specific items: $TARGET_PLATFORM"
fi

python3 - "$METADATA_PATH" "$TARGET_PLATFORM" <<'PY' | while IFS=$'\t' read -r file_name url ext_id; do
import json, sys

metadata_path = sys.argv[1]
target_override = sys.argv[2] or None
base = "https://marketplace.visualstudio.com/_apis/public/gallery/publishers"

with open(metadata_path, 'r', encoding='utf-8') as f:
    meta = json.load(f)

for ext in meta.get('extensions', []):
    if ext.get('enabled', True) is False:
        continue
    publisher = str(ext.get('publisher') or '').strip()
    name = str(ext.get('extension') or '').strip()
    if not publisher or not name:
        continue
    version = str(ext.get('version') or 'latest').strip() or 'latest'
    file_name = str(ext.get('fileName') or f'{publisher}.{name}-{version}.vsix').strip()
    ext_id = str(ext.get('id') or f'{publisher}.{name}').strip()
    url = ext.get('url')
    if not url:
        url = f"{base}/{publisher}/vsextensions/{name}/{version}/vspackage"
        target = ext.get('targetPlatform')
        if target_override is not None and target not in (None, ''):
            target = target_override
        if target not in (None, ''):
            url += f"?targetPlatform={target}"
    print(f"{file_name}\t{url}\t{ext_id}")
PY
  dest="$OUT_DIR/$file_name"
  tmp="$dest.tmp"
  echo "[down] $ext_id -> $file_name"
  echo "       $url"

  if [[ -f "$dest" && -s "$dest" && "$FORCE" -eq 0 ]]; then
    echo "[skip] $file_name already exists. Use --force to overwrite."
    continue
  fi

  if [[ "$DRY_RUN" -eq 1 ]]; then
    continue
  fi

  rm -f "$tmp"
  curl -L --fail --compressed --retry 3 --retry-delay 2 -o "$tmp" "$url"
  if [[ ! -s "$tmp" ]]; then
    rm -f "$tmp"
    echo "Download failed or file is empty: $file_name" >&2
    exit 1
  fi
  # Validate that the downloaded file is a valid zip/vsix
  if ! python3 -c "import zipfile, sys; sys.exit(0 if zipfile.is_zipfile(sys.argv[1]) else 1)" "$tmp"; then
    rm -f "$tmp"
    echo "Downloaded file is not a valid VSIX (zip) archive: $file_name" >&2
    exit 1
  fi
  mv -f "$tmp" "$dest"
  bytes=$(wc -c < "$dest" | tr -d ' ')
  echo "[ ok ] $file_name ($bytes bytes)"
done

echo "Done. VSIX files are in: $OUT_DIR"
