#!/usr/bin/env bash

set -euo pipefail

ROOT=$(cd "$(dirname "$0")/.." && pwd)
cd "$ROOT"

INSTALL_NOW=0
PUSH=1
for arg in "$@"; do
  case "$arg" in
    --install-now) INSTALL_NOW=1 ;;
    --no-push) PUSH=0 ;;
    *) echo "Unknown option: $arg" >&2; exit 2 ;;
  esac
done

export DEVELOPER_DIR=${DEVELOPER_DIR:-/Applications/Xcode.app/Contents/Developer}
export PATH="/opt/homebrew/bin:/usr/local/bin:$PATH"
BRANCH=main
APP_DEST=/Applications/Kaset.app
STAGED_APP="$ROOT/.build/agentik-staged/Kaset.app"

log() { printf '[%s] %s\n' "$(date '+%Y-%m-%d %H:%M:%S')" "$*"; }
notify() {
  osascript -e "display notification \"$2\" with title \"Kaset fork\" subtitle \"$1\"" >/dev/null 2>&1 || true
}
fail() {
  log "FAILED: $1"
  notify "Update failed" "$1"
  exit 1
}

kaset_running() { pgrep -f "$APP_DEST/Contents/MacOS/Kaset" >/dev/null 2>&1; }

install_app() {
  local source="$1"
  log "Installing into $APP_DEST"
  rm -rf "$APP_DEST.new"
  ditto "$source" "$APP_DEST.new"
  rm -rf "$APP_DEST"
  mv "$APP_DEST.new" "$APP_DEST"
  /System/Library/Frameworks/CoreServices.framework/Frameworks/LaunchServices.framework/Support/lsregister -f "$APP_DEST" || true
}

[[ -z "$(git status --porcelain --untracked-files=no)" ]] || fail "Local changes in $ROOT; commit or stash them first."
git remote get-url upstream >/dev/null 2>&1 || git remote add upstream https://github.com/sozercan/kaset.git
git checkout -q "$BRANCH"

if [[ -d "$STAGED_APP" ]] && ! kaset_running; then
  install_app "$STAGED_APP"
  rm -rf "$(dirname "$STAGED_APP")"
  notify "Update installed" "A staged update was installed."
fi

log "Fetching official Kaset and the fork"
git fetch -q upstream
git fetch -q origin
if git rev-parse -q --verify "origin/$BRANCH" >/dev/null; then
  git merge -q --ff-only "origin/$BRANCH" || fail "Local $BRANCH diverged from origin/$BRANCH."
fi

NEW=$(git rev-list --count "HEAD..upstream/main")
if [[ "$NEW" -eq 0 ]]; then
  log "Already up to date with official Kaset."
  exit 0
fi
log "$NEW new official commit(s); merging"
BEFORE=$(git rev-parse HEAD)

if ! git merge --no-edit -m "Merge official Kaset ($(git rev-parse --short upstream/main))" upstream/main; then
  CONFLICTS=$(git diff --name-only --diff-filter=U | head -5 | tr '\n' ' ')
  git merge --abort
  fail "Merge conflict with our features: $CONFLICTS Nothing was changed."
fi

log "Building"
if ! swift build >/dev/null 2>"$ROOT/.build/agentik-sync-build.err"; then
  git reset -q --hard "$BEFORE"
  fail "The merged code does not build; merge undone. See .build/agentik-sync-build.err"
fi

log "Running the fork's tests"
if ! swift test --skip KasetUITests --no-parallel \
  --filter "YouTubeChannelQueueTests|ChannelVideosParserTests|WatchNextCollaboratorTests|BandcampParserTests|LocalizationCatalogParityTests" \
  >"$ROOT/.build/agentik-sync-test.log" 2>&1; then
  git reset -q --hard "$BEFORE"
  fail "Fork tests fail after the merge; merge undone. See .build/agentik-sync-test.log"
fi

if [[ "$PUSH" -eq 1 ]]; then
  log "Pushing to agentik-os/kaset"
  git push -q origin "$BRANCH" || fail "Push to agentik-os/kaset failed (gh auth?)."
  log "Publishing the fork release for automatic updates"
  ./Scripts/agentik-release.sh >"$ROOT/.build/agentik-release.log" 2>&1 \
    || notify "Release not published" "See .build/agentik-release.log"
fi

log "Packaging"
KASET_SIGNING=${KASET_SIGNING:-dev} ./Scripts/build-app.sh debug >"$ROOT/.build/agentik-sync-package.log" 2>&1 \
  || fail "Packaging failed. See .build/agentik-sync-package.log"

VERSION=$(source version.env && echo "$MARKETING_VERSION")
if kaset_running && [[ "$INSTALL_NOW" -eq 0 ]]; then
  rm -rf "$(dirname "$STAGED_APP")"
  mkdir -p "$(dirname "$STAGED_APP")"
  ditto "$ROOT/.build/app/Kaset.app" "$STAGED_APP"
  log "Kaset is running; update $VERSION staged for the next run"
  notify "Update $VERSION ready" "Quit Kaset; it installs on the next sync, or run the sync with --install-now."
  exit 0
fi

if kaset_running; then
  osascript -e 'tell application "Kaset" to quit' >/dev/null 2>&1 || true
  sleep 3
  pkill -TERM -f "$APP_DEST/Contents/MacOS/Kaset" || true
  sleep 2
fi
install_app "$ROOT/.build/app/Kaset.app"
open "$APP_DEST"
log "Installed Kaset fork $VERSION ($NEW official commits merged)"
notify "Updated to $VERSION" "$NEW official change(s) merged, our features kept."
