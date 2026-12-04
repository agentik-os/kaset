#!/usr/bin/env bash

set -euo pipefail

ROOT=$(cd "$(dirname "$0")/.." && pwd)
cd "$ROOT"

REPO=agentik-os/kaset
APPCAST="$ROOT/agentik-appcast.xml"
KEY_ACCOUNT=agentik-kaset
KEEP_ITEMS=15
DRY_RUN=0
for arg in "$@"; do
  case "$arg" in
    --dry-run) DRY_RUN=1 ;;
    *) echo "Unknown option: $arg" >&2; exit 2 ;;
  esac
done

if [[ "$DRY_RUN" -eq 0 ]]; then
  [[ -x "$ROOT/Scripts/agentik-writer-lock.sh" ]] || { echo "FAILED: Scripts/agentik-writer-lock.sh is missing; nothing published." >&2; exit 1; }
  LOCK_MESSAGE=$(KASET_WRITER_SESSION=${KASET_WRITER_SESSION:-unset} "$ROOT/Scripts/agentik-writer-lock.sh" check 2>&1) \
    || { echo "FAILED: $LOCK_MESSAGE Nothing published." >&2; exit 1; }
fi

export DEVELOPER_DIR=${DEVELOPER_DIR:-/Applications/Xcode.app/Contents/Developer}
export PATH="/opt/homebrew/bin:/usr/local/bin:$PATH"

log() { printf '[%s] %s\n' "$(date '+%H:%M:%S')" "$*"; }
fail() { log "FAILED: $1"; exit 1; }

SIGN_UPDATE=$(find "$ROOT/.build/artifacts" -path "*Sparkle/bin/sign_update" -type f 2>/dev/null | head -1)
[[ -n "$SIGN_UPDATE" ]] || { swift package resolve >/dev/null; SIGN_UPDATE=$(find "$ROOT/.build/artifacts" -path "*Sparkle/bin/sign_update" -type f | head -1); }
[[ -x "$SIGN_UPDATE" ]] || fail "Sparkle sign_update not found"

[[ "$(git rev-parse --abbrev-ref HEAD)" == "main" ]] || fail "Run from main"
[[ -z "$(git status --porcelain --untracked-files=no)" ]] || fail "Commit or stash local changes first"
git fetch -q --tags origin

source "$ROOT/version.env"
VERSION=${KASET_MARKETING_VERSION:-$MARKETING_VERSION}
BUILD=$(git rev-list --count HEAD)
TAG="agentik-$BUILD"
if git ls-remote --exit-code --tags origin "refs/tags/$TAG" >/dev/null 2>&1; then
  log "Release $TAG already exists; nothing to do."
  exit 0
fi

log "Building Kaset $VERSION ($BUILD)"
KASET_BUILD_NUMBER=$BUILD KASET_SIGNING=${KASET_SIGNING:-dev} ./Scripts/build-app.sh debug >"$ROOT/.build/agentik-release-build.log" 2>&1 \
  || fail "Build failed, see .build/agentik-release-build.log"

OUT="$ROOT/.build/agentik-release"
rm -rf "$OUT" && mkdir -p "$OUT"
ZIP_NAME="Kaset-$VERSION-$BUILD.zip"
ZIP="$OUT/$ZIP_NAME"
ditto -c -k --sequesterRsrc --keepParent "$ROOT/.build/app/Kaset.app" "$ZIP"

SIGNATURE_LINE=$("$SIGN_UPDATE" --account "$KEY_ACCOUNT" "$ZIP")
ED_SIGNATURE=$(sed -n 's/.*sparkle:edSignature="\([^"]*\)".*/\1/p' <<<"$SIGNATURE_LINE")
LENGTH=$(sed -n 's/.*length="\([^"]*\)".*/\1/p' <<<"$SIGNATURE_LINE")
[[ -n "$ED_SIGNATURE" && -n "$LENGTH" ]] || fail "Could not sign the archive"

PREVIOUS_TAG=$(git tag --list 'agentik-*' --sort=-v:refname | head -1)
if [[ -n "$PREVIOUS_TAG" ]]; then
  NOTES=$(git log --no-merges --format='- %s' "$PREVIOUS_TAG..HEAD" | head -40)
else
  NOTES=$(git log --no-merges --format='- %s' -20)
fi
NOTES_FILE="$OUT/notes.md"
{
  echo "Kaset (Agentik fork) $VERSION, build $BUILD."
  echo
  echo "$NOTES"
  echo
  echo "First install: unzip, move Kaset to Applications, then right-click it and choose Open once. Later versions install themselves."
} >"$NOTES_FILE"

DOWNLOAD_URL="https://github.com/$REPO/releases/download/$TAG/$ZIP_NAME"
PUB_DATE=$(LC_ALL=C date -u '+%a, %d %b %Y %H:%M:%S +0000')

python3 - "$APPCAST" "$VERSION" "$BUILD" "$DOWNLOAD_URL" "$ED_SIGNATURE" "$LENGTH" "$PUB_DATE" "$KEEP_ITEMS" <<'PY'
import sys, re, html
path, version, build, url, sig, length, date, keep = sys.argv[1:]
item = f"""    <item>
      <title>Kaset {html.escape(version)} ({build})</title>
      <pubDate>{date}</pubDate>
      <sparkle:version>{build}</sparkle:version>
      <sparkle:shortVersionString>{html.escape(version)}</sparkle:shortVersionString>
      <sparkle:minimumSystemVersion>15.4</sparkle:minimumSystemVersion>
      <enclosure url="{html.escape(url)}" sparkle:edSignature="{sig}" length="{length}" type="application/octet-stream"/>
    </item>
"""
try:
    existing = open(path).read()
    items = re.findall(r"    <item>.*?</item>\n", existing, flags=re.S)
except FileNotFoundError:
    items = []
items = [item] + items[: int(keep) - 1]
doc = (
    '<?xml version="1.0" encoding="utf-8"?>\n'
    '<rss version="2.0" xmlns:sparkle="http://www.andymatuschak.org/xml-namespaces/sparkle">\n'
    "  <channel>\n"
    "    <title>Kaset (Agentik fork)</title>\n"
    "    <link>https://github.com/agentik-os/kaset</link>\n"
    + "".join(items)
    + "  </channel>\n</rss>\n"
)
open(path, "w").write(doc)
PY

if [[ "$DRY_RUN" -eq 1 ]]; then
  log "Dry run: $ZIP signed, appcast updated locally, nothing published."
  git checkout -- "$APPCAST" 2>/dev/null || true
  exit 0
fi

log "Publishing $TAG"
gh release create "$TAG" "$ZIP" --repo "$REPO" --title "Kaset (Agentik) $VERSION build $BUILD" --notes-file "$NOTES_FILE" --target "$(git rev-parse HEAD)"
git add "$APPCAST"
git commit -q -m "Release $TAG"
git push -q origin main
log "Released $TAG"
