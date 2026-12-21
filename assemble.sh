#!/bin/bash
#
# assemble.sh -- put the split files in deps/ back together and verify them.
#
#   ./assemble.sh OUT_DIR
#
# Writes OUT_DIR/{debs,docker,rakpios}/ with whole files, checked against
# deps/SHA256SUMS. Then build the image (brdmaker/newvmi_gw_image_build):
#
#   sudo newvmi_gw_image_build/build_image.sh --base OUT_DIR/rakpios/<image> \
#        --debs OUT_DIR/debs --stack-images OUT_DIR/docker/docker-images.tar.gz
#
set -euo pipefail
HERE="$(cd "$(dirname "$0")" && pwd)"
OUT="${1:?usage: assemble.sh OUT_DIR}"
mkdir -p "$OUT"; OUT="$(cd "$OUT" && pwd)"
cd "$HERE/deps"
[ -f SHA256SUMS ] || { echo "ERROR: no deps/SHA256SUMS: nothing fetched yet." >&2; exit 1; }
while read -r _ f; do
    mkdir -p "$OUT/$(dirname "$f")"
    if [ -f "$f" ]; then
        cp "$f" "$OUT/$f"
    elif ls "$f".part-* >/dev/null 2>&1; then
        cat "$f".part-* > "$OUT/$f"            # split names its parts in order: aa, ab, ...
    else
        echo "ERROR: $f is missing" >&2; exit 1
    fi
done < SHA256SUMS
cd "$OUT"
if command -v sha256sum >/dev/null; then sha256sum -c --quiet "$HERE/deps/SHA256SUMS"
else shasum -a 256 -c --quiet "$HERE/deps/SHA256SUMS"; fi
echo "verified $(wc -l < "$HERE/deps/SHA256SUMS" | tr -d ' ') files in $OUT"
cat "$HERE/deps/MANIFEST"
