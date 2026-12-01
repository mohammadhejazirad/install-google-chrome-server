#!/usr/bin/env bash
set -Eeuo pipefail

PLATFORMS_CSV="${PLATFORMS:-linux64,linux-arm64}"
PART_THRESHOLD=95000000
PART_SIZE="90M"
FORCE_SYNC="${FORCE_SYNC:-0}"
ROOT="chrome"
TMP="$(mktemp -d)"
trap 'rm -rf "$TMP"' EXIT

API="https://googlechromelabs.github.io/chrome-for-testing/last-known-good-versions-with-downloads.json"

echo "::group::Fetch official Chrome for Testing catalog"
curl -fL --retry 5 --retry-all-errors --connect-timeout 20 "$API" -o "$TMP/catalog.json"
jq -e '.channels.Stable | .version and (.downloads.chrome | length > 0)' "$TMP/catalog.json" >/dev/null
LATEST="$(jq -r '.channels.Stable.version' "$TMP/catalog.json")"
[[ "$LATEST" =~ ^[0-9]+(\.[0-9]+){3}$ ]] || { echo "Invalid stable Chrome version"; exit 1; }
echo "::endgroup::"

IFS=',' read -r -a PLATFORMS <<< "$PLATFORMS_CSV"
declare -A SEEN_PLATFORMS=()
NORMALIZED_PLATFORMS=()
for raw in "${PLATFORMS[@]}"; do
  platform="$(xargs <<<"$raw")"
  case "$platform" in
    linux64|linux-arm64) ;;
    *) echo "Unsupported or empty platform: $platform" >&2; exit 1 ;;
  esac
  [[ -z "${SEEN_PLATFORMS[$platform]:-}" ]] || {
    echo "Duplicate platform: $platform" >&2
    exit 1
  }
  SEEN_PLATFORMS["$platform"]=1
  NORMALIZED_PLATFORMS+=("$platform")
done
(("${#NORMALIZED_PLATFORMS[@]}" > 0)) || { echo "No platforms requested" >&2; exit 1; }
[[ "$FORCE_SYNC" == "0" || "$FORCE_SYNC" == "1" ]] || { echo "Invalid FORCE_SYNC value" >&2; exit 1; }

PREVIOUS_VERSION=""
[[ -f "$ROOT/LATEST_STABLE" ]] && PREVIOUS_VERSION="$(cat "$ROOT/LATEST_STABLE")"

# A partial manual run must not silently drop another architecture on a new version.
if [[ "$PREVIOUS_VERSION" != "$LATEST" && "${#NORMALIZED_PLATFORMS[@]}" -ne 2 ]]; then
  echo "A new Chrome version requires both linux64 and linux-arm64. Retry with both platforms." >&2
  exit 1
fi

# Avoid re-downloading hundreds of MB and creating a new commit every week
# when Google's version is unchanged and the current mirror is complete.
if [[ "$FORCE_SYNC" == "0" && "$PREVIOUS_VERSION" == "$LATEST" && -f manifest.json ]]; then
  COMPLETE=1
  for platform in "${NORMALIZED_PLATFORMS[@]}"; do
    entry="$(jq -cr --arg v "$LATEST" --arg p "$platform" \
      '[.builds[]? | select(.version == $v and .platform == $p)] | if length == 1 then .[0] else empty end' \
      manifest.json)" || { COMPLETE=0; break; }
    [[ -n "$entry" ]] || { COMPLETE=0; break; }
    dir="$ROOT/$LATEST/$platform"
    [[ -f "$dir/metadata.json" ]] && \
      jq -e --argjson expected "$entry" '. == $expected' "$dir/metadata.json" >/dev/null || {
      COMPLETE=0
      break
    }
    jq -e '.parts | (type == "array" and length > 0)' <<<"$entry" >/dev/null || {
      COMPLETE=0
      break
    }
    while IFS= read -r part; do
      if [[ ! "$part" =~ ^(chrome\.zip|chrome\.zip\.part-[0-9]{3})$ || ! -s "$dir/$part" ]]; then
        COMPLETE=0
        break
      fi
    done < <(jq -r '.parts[]' <<<"$entry")
    [[ "$COMPLETE" == "1" ]] || break
  done
  if [[ "$COMPLETE" == "1" ]]; then
    echo "Chrome $LATEST is already mirrored for all requested platforms; no changes."
    exit 0
  fi
fi

mkdir -p "$ROOT"
ITEMS="$TMP/items.jsonl"
: > "$ITEMS"

VERSION="$LATEST"
for PLATFORM in "${NORMALIZED_PLATFORMS[@]}"; do
  URL="$(jq -r --arg v "$VERSION" --arg p "$PLATFORM" '
    .channels.Stable | select(.version==$v) |
    .downloads.chrome[]? | select(.platform==$p) | .url
  ' "$TMP/catalog.json" | head -n1)"

  if [[ -z "$URL" || "$URL" == "null" ]]; then
    echo "ERROR: Stable Chrome $VERSION has no $PLATFORM asset" >&2
    exit 1
  fi
  EXPECTED_URL="https://storage.googleapis.com/chrome-for-testing-public/$VERSION/$PLATFORM/chrome-$PLATFORM.zip"
  [[ "$URL" == "$EXPECTED_URL" ]] || {
    echo "Unexpected Chrome asset URL: $URL" >&2
    exit 1
  }

  DIR="$ROOT/$VERSION/$PLATFORM"
  ZIP="$TMP/chrome-$VERSION-$PLATFORM.zip"
  mkdir -p "$DIR"

  echo "::group::Download Chrome $VERSION / $PLATFORM"
  curl -fL --retry 5 --retry-all-errors --connect-timeout 20 "$URL" -o "$ZIP"
  unzip -t "$ZIP" >/dev/null
  echo "::endgroup::"

  SHA256="$(sha256sum "$ZIP" | awk '{print $1}')"
  SIZE="$(stat -c%s "$ZIP")"

  rm -f "$DIR"/chrome.zip "$DIR"/chrome.zip.part-* "$DIR"/SHA256SUMS "$DIR"/metadata.json

  if (( SIZE > PART_THRESHOLD )); then
    split -b "$PART_SIZE" -d -a 3 "$ZIP" "$DIR/chrome.zip.part-"
    SPLIT=true
    PARTS="$(find "$DIR" -maxdepth 1 -type f -name 'chrome.zip.part-*' -printf '%f\n' | sort | jq -R . | jq -s .)"
    [[ "$(cat "$DIR"/chrome.zip.part-* | sha256sum | awk '{print $1}')" == "$SHA256" ]] || {
      echo "Reassembled ZIP hash mismatch for $PLATFORM" >&2
      exit 1
    }
  else
    cp "$ZIP" "$DIR/chrome.zip"
    SPLIT=false
    PARTS='["chrome.zip"]'
  fi

  printf '%s  chrome.zip\n' "$SHA256" > "$DIR/SHA256SUMS"
  jq -n --arg version "$VERSION" --arg platform "$PLATFORM" --arg source_url "$URL"       --arg sha256 "$SHA256" --argjson original_size "$SIZE"       --argjson split "$SPLIT" --argjson parts "$PARTS"       '{version:$version,platform:$platform,source_url:$source_url,sha256:$sha256,original_size:$original_size,split:$split,parts:$parts}'       > "$DIR/metadata.json"
  cat "$DIR/metadata.json" >> "$ITEMS"
done

printf '%s\n' "$LATEST" > "$ROOT/LATEST_STABLE"

# Remove other versions only after every requested download succeeds.
while IFS= read -r OLD; do
  if [[ "$OLD" != "$LATEST" && "$OLD" =~ ^[0-9]+(\.[0-9]+){3}$ ]]; then
    rm -rf -- "$ROOT/$OLD"
  fi
done < <(find "$ROOT" -mindepth 1 -maxdepth 1 -type d -printf '%f\n')

# Manifest must describe only files still present.
: > "$ITEMS"
while IFS= read -r meta; do cat "$meta" >> "$ITEMS"; done < <(find "$ROOT" -mindepth 3 -maxdepth 3 -name metadata.json -type f | sort -V)

jq -s 'sort_by(.platform)' "$ITEMS" > "$TMP/builds.json"
if [[ -f manifest.json ]] &&
   jq -e --arg latest "$LATEST" --slurpfile builds "$TMP/builds.json" \
     '.schema == 1 and .latest_stable == $latest and
      ((.builds | sort_by(.platform)) == $builds[0])' manifest.json >/dev/null; then
  echo "Manifest content unchanged; preserving original timestamp."
else
  jq -n --arg latest "$LATEST" --slurpfile builds "$TMP/builds.json" \
    '{schema:1,latest_stable:$latest,generated_at:(now|todate),builds:$builds[0]}' > manifest.json
fi

echo "Latest stable: $LATEST"
find "$ROOT" -maxdepth 3 -type f -printf '%p %s bytes\n' | sort
