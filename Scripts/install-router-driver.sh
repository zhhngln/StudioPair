#!/bin/bash
set -euo pipefail
scripts="$(cd "$(dirname "$0")" && pwd)"
action="${1:-install}"
case "$action" in
  uninstall|--uninstall)
    exec sudo /bin/bash "$scripts/manage-router-driver.sh" uninstall ;;
  install|update|--install|--update) action="${action#--}"; if (( $# )); then shift; fi ;;
  --diagnostics) action=install ;;
  *) echo "Usage: $0 [install|update|uninstall] [--diagnostics]" >&2; exit 2 ;;
esac
driver="$("$scripts/build-router-driver.sh" "$@")"
hash="$(codesign -d --verbose=4 "$driver" 2>&1 | sed -n 's/^CDHash=//p')"
sudo /bin/bash "$scripts/manage-router-driver.sh" "$action" "$driver" "$hash"
