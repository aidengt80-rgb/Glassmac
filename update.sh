#!/bin/bash
# GlassMac updater.
#   bash update.sh --check     prints UP_TO_DATE, UPDATE_AVAILABLE <n>, NO_SOURCE or FETCH_FAILED
#   bash update.sh --install   downloads the newest version, rebuilds and restarts GlassMac
cd "$(dirname "$0")" || exit 1
export PATH="/usr/bin:/bin:/usr/sbin:/sbin:/usr/local/bin:/opt/homebrew/bin:$PATH"
MODE="${1:---install}"

SOURCE_URL="$(grep -v '^[[:space:]]*#' update-source.txt 2>/dev/null | tr -d '[:space:]' | head -c 500)"
if [ -z "$SOURCE_URL" ]; then echo "NO_SOURCE"; exit 0; fi

[ -d .git ] || git init -q -b main
if git remote get-url origin >/dev/null 2>&1; then
  git remote set-url origin "$SOURCE_URL"
else
  git remote add origin "$SOURCE_URL"
fi

if ! GIT_TERMINAL_PROMPT=0 git fetch -q origin main; then echo "FETCH_FAILED"; exit 1; fi
LOCAL="$(git rev-parse HEAD 2>/dev/null)"
REMOTE="$(git rev-parse origin/main)"

if [ "$MODE" = "--check" ]; then
  if [ "$LOCAL" = "$REMOTE" ]; then
    echo "UP_TO_DATE"
  else
    echo "UPDATE_AVAILABLE $(git rev-list --count HEAD..origin/main 2>/dev/null || echo 1)"
  fi
  exit 0
fi

echo "Updating GlassMac from $SOURCE_URL ..."
git reset -q --hard origin/main
bash build.sh
