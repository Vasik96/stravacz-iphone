#!/usr/bin/env bash
# Publishes the IPA built by CI for the current commit: a GitHub release plus the SideStore source.
# Usage: tools/release.sh "What is new"
set -euo pipefail
cd "$(dirname "$0")/.."
REPO=Vasik96/stravacz-iphone
NOTES=${1:-"Nová verze."}
VERSION=$(sed -n 's/.*MARKETING_VERSION: "\(.*\)"/\1/p' project.yml)
RUN=$(gh run list -R "$REPO" --workflow Build --commit "$(git rev-parse HEAD)" --status success -L 1 --json databaseId -q '.[0].databaseId')
[ -n "$RUN" ] || { echo "No successful build for HEAD yet." >&2; exit 1; }

OUT=$(mktemp -d)
gh run download "$RUN" -R "$REPO" -n ipa -D "$OUT"
gh release create "v$VERSION" "$OUT/Stravacz.ipa" -R "$REPO" --title "v$VERSION" --notes "$NOTES" --target "$(git rev-parse HEAD)"
python3 -I tools/update_source.py "$VERSION" "$(stat -c %s "$OUT/Stravacz.ipa" 2>/dev/null || stat -f %z "$OUT/Stravacz.ipa")" "$NOTES"
git add apps.json
git commit -qm "SideStore source: v$VERSION"
git push -q
