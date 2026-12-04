#!/usr/bin/env bash

set -euo pipefail

ROOT=$(cd "$(dirname "$0")/.." && pwd)
cd "$ROOT"

usage() {
  cat <<'USAGE'
Usage: Scripts/agentik-sync-upstream.sh [options]

Frozen until plan item E4: with no options it logs "frozen until E4" and
changes nothing. Upstream merges are done by the lead by hand.

With --merge it merges official Kaset (upstream/main) into the local main branch,
builds it and runs the fork's tests. It pushes nothing and installs nothing unless
asked. --merge needs the writer lock (~/.agentik/kaset-writer.lock, override with
KASET_WRITER_LOCK) to name this session (KASET_WRITER_SESSION).

  --merge         merge, build and test on the local main branch
  --push          push main to agentik-os/kaset and publish a fork release
  --install       package the debug build and install it, or stage it while Kaset runs
  --install-now   like --install, and quit a running Kaset first
  --no-push       do not push (default)
  --no-install    do not package or install (default)
  --dry-run       report how many official commits are new; change no ref, remote or file
  --print-config  print the resolved options and exit
  -h, --help      show this help
USAGE
}

MERGE=0
PUSH=0
INSTALL=0
INSTALL_NOW=0
DRY_RUN=0
PRINT_CONFIG=0
for arg in "$@"; do
  case "$arg" in
    --merge) MERGE=1 ;;
    --push) PUSH=1 ;;
    --no-push) PUSH=0 ;;
    --install) INSTALL=1 ;;
    --install-now) INSTALL=1; INSTALL_NOW=1 ;;
    --no-install) INSTALL=0; INSTALL_NOW=0 ;;
    --dry-run) DRY_RUN=1 ;;
    --print-config) PRINT_CONFIG=1 ;;
    -h|--help) usage; exit 0 ;;
    *) echo "Unknown option: $arg" >&2; usage >&2; exit 2 ;;
  esac
done

if [[ "$PRINT_CONFIG" -eq 1 ]]; then
  printf 'merge=%s push=%s install=%s install_now=%s dry_run=%s\n' "$MERGE" "$PUSH" "$INSTALL" "$INSTALL_NOW" "$DRY_RUN"
  exit 0
fi

export DEVELOPER_DIR=${DEVELOPER_DIR:-/Applications/Xcode.app/Contents/Developer}
export PATH="/opt/homebrew/bin:/usr/local/bin:$PATH"
BRANCH=main
APP_DEST=/Applications/Kaset.app
STAGED_APP="$ROOT/.build/agentik-staged/Kaset.app"

log() { printf '[%s] %s\n' "$(date '+%Y-%m-%d %H:%M:%S')" "$*"; }
notify() {
  [[ -z "${KASET_SYNC_QUIET:-}" ]] || return 0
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

UPSTREAM_URL=${KASET_UPSTREAM_URL:-https://github.com/sozercan/kaset.git}
remote_or_url() {
  if git remote get-url "$1" >/dev/null 2>&1; then git remote get-url "$1"; else printf '%s\n' "$2"; fi
}
tip_of() {
  git ls-remote "$1" "refs/heads/$BRANCH" | awk '{print $1}'
}

if [[ "$DRY_RUN" -eq 1 ]]; then
  UPSTREAM_SRC=$(remote_or_url upstream "$UPSTREAM_URL")
  ORIGIN_SRC=$(remote_or_url origin "")
  [[ -n "$ORIGIN_SRC" ]] || fail "No origin remote."
  UPSTREAM_TIP=$(tip_of "$UPSTREAM_SRC")
  ORIGIN_TIP=$(tip_of "$ORIGIN_SRC")
  [[ -n "$UPSTREAM_TIP" && -n "$ORIGIN_TIP" ]] || fail "Could not read $BRANCH on upstream or origin."
  git fetch -q --no-tags --no-write-fetch-head "$UPSTREAM_SRC" "$UPSTREAM_TIP"
  git fetch -q --no-tags --no-write-fetch-head "$ORIGIN_SRC" "$ORIGIN_TIP"
  log "Dry run: $(git rev-list --count "$ORIGIN_TIP..$UPSTREAM_TIP") official commit(s) not in origin/$BRANCH. Nothing changed."
  exit 0
fi

if [[ "$MERGE" -eq 0 ]]; then
  log "Upstream sync frozen until E4: nothing done. Pass --merge to merge by hand, or --dry-run to report."
  exit 0
fi

WRITER_LOCK=${KASET_WRITER_LOCK:-$HOME/.agentik/kaset-writer.lock}
[[ -f "$WRITER_LOCK" ]] || fail "No writer lock at $WRITER_LOCK; only the session holding it may merge."
LOCK_OWNER=$(head -n 1 "$WRITER_LOCK" | tr -d '[:space:]')
[[ -n "${KASET_WRITER_SESSION:-}" && "$LOCK_OWNER" == "$KASET_WRITER_SESSION" ]] \
  || fail "Writer lock belongs to '$LOCK_OWNER', not this session ('${KASET_WRITER_SESSION:-unset}'); nothing changed."

git remote get-url upstream >/dev/null 2>&1 || git remote add upstream "$UPSTREAM_URL"
[[ -z "$(git status --porcelain --untracked-files=no)" ]] || fail "Local changes in $ROOT; commit them first."
git checkout -q "$BRANCH"

if [[ "$INSTALL" -eq 1 && -d "$STAGED_APP" ]] && ! kaset_running; then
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

if [[ "$INSTALL" -eq 0 ]]; then
  log "Merged and tested locally ($NEW official commits). Not installed: pass --install to package and install."
  notify "Official changes merged locally" "$NEW official change(s) merged and tested; nothing installed."
  exit 0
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
  pkill -TERM -x Kaset || true
  sleep 2
fi
install_app "$ROOT/.build/app/Kaset.app"
open "$APP_DEST"
log "Installed Kaset fork $VERSION ($NEW official commits merged)"
notify "Updated to $VERSION" "$NEW official change(s) merged, our features kept."
