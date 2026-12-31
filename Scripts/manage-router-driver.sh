#!/bin/bash
# Invoked with administrator approval by the app or install-router-driver.sh.
set -euo pipefail
export PATH=/usr/bin:/bin:/usr/sbin:/sbin
[[ "$EUID" == 0 ]] || exit 1
hal=/Library/Audio/Plug-Ins/HAL
name=StudioPairAudioDevice.driver
dest="$hal/$name"
action="$1"
case "$action" in install|update|uninstall) ;; *) exit 2 ;; esac

check_identity() {
  local bundle="$1" info="$1/Contents/Info.plist"
  [[ -d "$bundle" && ! -L "$bundle" && ! -L "$bundle/Contents" && ! -L "$info" ]] || return 1
  [[ "$(plutil -extract CFBundleIdentifier raw -o - "$info")" == app.studiopair.AudioDevice ]] || return 1
  [[ "$(plutil -extract CFBundleExecutable raw -o - "$info")" == StudioPairAudioDevice ]] || return 1
}

# No globbing or removal of legacy bundles. Reject symlinks and unexpected owners.
for path in /Library/Audio /Library/Audio/Plug-Ins "$hal" "$dest"; do
  [[ ! -L "$path" ]] || exit 1
done
if [[ -e "$dest" ]]; then check_identity "$dest"; fi
if [[ "$action" == uninstall ]]; then
  [[ -d "$dest" ]] || exit 0
  rm -rf "$dest"
  [[ ! -e "$dest" ]]
else
  source_bundle="$2"
  expected_hash="$3"
  [[ "$source_bundle" == /*/"$name" && "$expected_hash" =~ ^[0-9a-fA-F]{40,64}$ ]]
  check_identity "$source_bundle"
  mkdir -p "$hal"
  staging="$(mktemp -d "$hal/.app.studiopair.AudioDevice.XXXXXXXX")"
  trap 'rm -rf "$staging"' EXIT
  staged="$staging/$name"
  ditto --noqtn --noacl "$source_bundle" "$staged"
  [[ -z "$(find "$staged" -type l -print)" ]]
  chown -R root:wheel "$staged"
  chmod -R go-w "$staged"
  check_identity "$staged"
  codesign --verify --strict --deep -R='identifier "app.studiopair.AudioDevice"' "$staged"
  actual_hash="$(codesign -d --verbose=4 "$staged" 2>&1 | sed -n 's/^CDHash=//p')"
  [[ "$actual_hash" == "$expected_hash" ]]
  if [[ -e "$dest" ]]; then
    check_identity "$dest"
    mv "$dest" "$staging/previous"
  fi
  if ! mv "$staged" "$dest"; then
    if [[ -d "$staging/previous" ]]; then mv "$staging/previous" "$dest"; fi
    exit 1
  fi
fi
# macOS killall defaults to SIGTERM. Leave the shared driver helpers alone.
/usr/bin/killall coreaudiod || [[ $? == 1 ]]
