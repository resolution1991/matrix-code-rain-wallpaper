#!/bin/zsh
set -euo pipefail

MODE="${1:-run}"
ROOT_DIR="$(cd "$(dirname "$0")/.." && pwd)"
APP_NAME="Matrix code rain wallpaper"
APP_BUNDLE="$ROOT_DIR/dist/$APP_NAME.app"
APP_EXECUTABLE="$APP_BUNDLE/Contents/MacOS/$APP_NAME"
BUNDLE_ID="com.algernon.MatrixCodeRainWallpaper"

pkill -x "$APP_NAME" >/dev/null 2>&1 || true
"$ROOT_DIR/Scripts/build-app.sh"

open_app() {
  /usr/bin/open -n "$APP_BUNDLE"
}

verify_process() {
  local attempt
  for attempt in {1..10}; do
    if pgrep -x "$APP_NAME" >/dev/null 2>&1; then
      return 0
    fi
    sleep 1
  done
  echo "application process did not start: $APP_NAME" >&2
  return 1
}

case "$MODE" in
  run)
    open_app
    ;;
  --verify|verify)
    open_app
    verify_process
    ;;
  --logs|logs)
    open_app
    /usr/bin/log stream --info --style compact --predicate "process == \"$APP_NAME\""
    ;;
  --telemetry|telemetry)
    open_app
    /usr/bin/log stream --info --style compact --predicate "process == \"$APP_NAME\" OR subsystem == \"$BUNDLE_ID\""
    ;;
  --debug|debug)
    lldb -- "$APP_EXECUTABLE"
    ;;
  *)
    echo "usage: $0 [run|--verify|--logs|--telemetry|--debug]" >&2
    exit 2
    ;;
esac
