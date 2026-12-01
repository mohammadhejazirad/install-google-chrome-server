#!/usr/bin/env bash
set -Eeuo pipefail
for cmd in jq curl unzip sha256sum gh; do command -v "$cmd" >/dev/null || exit 1; done
[[ -n "$GH_TOKEN" ]] || { echo "GH_TOKEN required" >&2; exit 1; }
FORCE_SYNC="$(printenv FORCE_SYNC || echo 0)"
WORK="$(mktemp -d)"
trap 'rm -rf "$WORK"' EXIT
CATALOG="https://googlechromelabs.github.io/chrome-for-testing/last-known-good-versions-with-downloads.json"
curl -fL --retry 5 --retry-all-errors --connect-timeout 20 --max-time 120 "$CATALOG" -o "$WORK/catalog.json"
VERSION="$(jq -er '.channels.Stable.version' "$WORK/catalog.json")"
[[ "$VERSION" =~ ^[0-9]+(\.[0-9]+){3}$ ]] || exit 1
TAG="chrome-$VERSION"
mkdir -p "$WORK/assets"
: > "$WORK/assets/SHA256SUMS"
: > "$WORK/builds.jsonl"
if gh release view "$TAG" >/dev/null 2>&1 && [[ "$FORCE_SYNC" != 1 ]]; then
  echo "Already published: $TAG"
  exit 0
fi
for PLATFORM in linux64 linux-arm64; do
  URL="$(jq -er --arg p "$PLATFORM" \
    '[.channels.Stable.downloads.chrome[] | select(.platform == $p) | .url] |
     if length == 1 then .[0] else empty end' "$WORK/catalog.json")"
  EXPECTED_URL="https://storage.googleapis.com/chrome-for-testing-public/$VERSION/$PLATFORM/chrome-$PLATFORM.zip"
  [[ "$URL" == "$EXPECTED_URL" ]] || { echo "Unexpected Chrome URL" >&2; exit 1; }
  FILE="chrome-$PLATFORM.zip"
  curl -fL --retry 5 --retry-all-errors --connect-timeout 20 --max-time 1200 "$URL" -o "$WORK/assets/$FILE"
  unzip -t "$WORK/assets/$FILE" >/dev/null
  HASH="$(sha256sum "$WORK/assets/$FILE" | awk '{print $1}')"
  SIZE="$(stat -c%s "$WORK/assets/$FILE")"
  printf '%s  %s\n' "$HASH" "$FILE" >> "$WORK/assets/SHA256SUMS"
  jq -n --arg version "$VERSION" --arg platform "$PLATFORM" --arg source_url "$URL" \
    --arg sha256 "$HASH" --arg asset "$FILE" --argjson original_size "$SIZE" \
    '{version:$version,platform:$platform,source_url:$source_url,sha256:$sha256,original_size:$original_size,asset:$asset}' \
    >> "$WORK/builds.jsonl"
done
jq -s --arg version "$VERSION" --arg release_tag "$TAG" \
  '{schema:2,latest_stable:$version,release_tag:$release_tag,builds:.}' \
  "$WORK/builds.jsonl" > "$WORK/assets/manifest.json"
(cd "$WORK/assets" && sha256sum -c SHA256SUMS)
if gh release view "$TAG" >/dev/null 2>&1; then
  mkdir -p "$WORK/verify"
  gh release download "$TAG" --dir "$WORK/verify"
  (cd "$WORK/verify" && sha256sum -c SHA256SUMS)
  cmp "$WORK/verify/SHA256SUMS" "$WORK/assets/SHA256SUMS"
  if [[ -f "$WORK/verify/manifest.json" ]]; then
    cmp "$WORK/verify/manifest.json" "$WORK/assets/manifest.json"
  elif [[ -f "$WORK/verify/release-manifest.json" ]]; then
    # First migrated release used the legacy metadata file name.
    echo "Legacy release metadata found; verified hashes and ZIP assets."
  else
    echo "Missing release metadata" >&2
    exit 1
  fi
else
  gh release create "$TAG" --draft --target "$GITHUB_SHA" \
    --title "Chrome for Testing $VERSION" \
    --notes "Official Chrome for Testing Stable ZIPs for Linux; hashes and provenance included."
  gh release upload "$TAG" "$WORK/assets/chrome-linux64.zip" "$WORK/assets/chrome-linux-arm64.zip" \
    "$WORK/assets/SHA256SUMS" "$WORK/assets/manifest.json"
  mkdir -p "$WORK/verify"
  gh release download "$TAG" --dir "$WORK/verify"
  (cd "$WORK/verify" && sha256sum -c SHA256SUMS)
  cmp "$WORK/verify/manifest.json" "$WORK/assets/manifest.json"
  gh release edit "$TAG" --draft=false
fi
cp "$WORK/assets/manifest.json" manifest.json
mkdir -p chrome
printf '%s\n' "$VERSION" > chrome/LATEST_STABLE
echo "Published and verified: $TAG"
