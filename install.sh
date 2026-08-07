#!/bin/bash
# Builds MusicFix from source and installs the `musicfix` CLI (and the GUI binary
# it launches) into /usr/local/bin, replacing any existing `musicfix`.
#
#     ./install.sh          # builds, then asks for your password to install
#     sudo ./install.sh     # if you prefer to pre-authorize
#
# A timestamped backup of any existing /usr/local/bin/musicfix is made first.
set -euo pipefail

HERE="$(cd "$(dirname "$0")" && pwd)"
DEST="/usr/local/bin"
cd "$HERE"

echo "Building release binaries…"
swift build -c release
BIN="$(swift build -c release --show-bin-path)"

if [[ ! -x "$BIN/musicfix" || ! -x "$BIN/MusicFixApp" ]]; then
  echo "error: build did not produce the expected binaries in $BIN" >&2
  exit 1
fi

# Use sudo only if we can't already write to DEST.
SUDO=""
if [[ ! -w "$DEST" ]]; then SUDO="sudo"; fi

$SUDO mkdir -p "$DEST"

if [[ -e "$DEST/musicfix" ]]; then
  BACKUP="$DEST/musicfix.backup-$(date +%Y%m%d-%H%M%S)"
  echo "Backing up existing $DEST/musicfix → $BACKUP"
  $SUDO cp -p "$DEST/musicfix" "$BACKUP"
fi

echo "Installing musicfix    → $DEST/musicfix"
$SUDO install -m 0755 "$BIN/musicfix" "$DEST/musicfix"
echo "Installing MusicFixApp → $DEST/MusicFixApp"
$SUDO install -m 0755 "$BIN/MusicFixApp" "$DEST/MusicFixApp"

echo "Done. Try:  musicfix help"
