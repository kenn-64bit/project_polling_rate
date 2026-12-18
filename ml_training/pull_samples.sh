#!/usr/bin/env bash
# Copies the recorded gesture samples from the phone (debug build) into
# ml_training/data/<label>/*.json. Existing files are kept (same name = same
# sample), so running it again only adds new recordings.
set -euo pipefail
PKG="com.projectpollingrate.duel"
HERE="$(cd "$(dirname "$0")" && pwd)"
DEST="$HERE/data"
TMP="$(mktemp -d)"
trap 'rm -rf "$TMP"' EXIT

adb get-state >/dev/null 2>&1 || { echo "No phone found: plug it in and allow USB debugging." >&2; exit 1; }
# A debug build lets run-as read the app's private files (user:// = files/).
if ! adb shell run-as "$PKG" ls files/gesture_samples >/dev/null 2>&1; then
	echo "No samples on the phone yet (or not a debug build). Record some in the Grimoire first." >&2
	exit 1
fi
adb exec-out run-as "$PKG" tar c -C files gesture_samples > "$TMP/samples.tar"
tar -xf "$TMP/samples.tar" -C "$TMP"
mkdir -p "$DEST"
cp -rn "$TMP/gesture_samples/." "$DEST/"
echo "Samples per label in $DEST:"
for d in "$DEST"/*/; do
	printf '  %-10s %s\n' "$(basename "$d")" "$(ls "$d" | grep -c '\.json$' || true)"
done
