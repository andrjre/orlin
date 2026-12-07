#!/bin/bash
# backup.sh: a dated snapshot of Orlin's data, once a day (launchd:
# com.andrjre.orlin.backup.plist), kept in two places:
#   ~/Documents/orlin-backups/YYYY-MM-DD   on this Mac
#   ~/orlin-backups/YYYY-MM-DD             on the Pi (survives the Mac's disk)
#   iCloud Drive/Orlin backup/              off site (survives losing the Mac and the Pi):
#     current/        a mirror of data/ (with pictures)
#     daily/*.tar.gz  one archive a day without pictures, last 14 kept
# Each snapshot is a full copy, but files unchanged since the day before are
# hard links (rsync --link-dest), so a day costs only what changed.
# The last 30 snapshots are kept in each place.
# Restore: copy a file back from a snapshot folder (quit Orlin first).

set -u
SRC="$HOME/Documents/projects/orlin/data"
LOCAL_DIR="$HOME/Documents/orlin-backups"
PI="andrjre@raspberrypi.local"
PI_DIR="orlin-backups"
KEEP=30
TODAY=$(date +%Y-%m-%d)
LOG=/tmp/orlin-backup.log

if [ ! -d "$SRC" ] || [ -z "$(ls -A "$SRC" 2>/dev/null)" ]; then
  echo "$(date): source missing or empty, skipped" >> "$LOG"; exit 0
fi

# ── on this Mac ──
mkdir -p "$LOCAL_DIR"
PREV=$(ls -1 "$LOCAL_DIR" 2>/dev/null | grep -E '^[0-9]{4}-[0-9]{2}-[0-9]{2}$' | grep -v "$TODAY" | tail -1)
LINK=(); [ -n "$PREV" ] && LINK=(--link-dest="$LOCAL_DIR/$PREV")
rsync -a --delete --exclude='cache/' --exclude='*.tmp' ${LINK[@]+"${LINK[@]}"} "$SRC/" "$LOCAL_DIR/$TODAY/" \
  && echo "$(date): local snapshot $TODAY ok" >> "$LOG" \
  || echo "$(date): local snapshot FAILED" >> "$LOG"
# (macOS head has no "-n -N", so count first)
SNAPS=$(ls -1 "$LOCAL_DIR" | grep -E '^[0-9]{4}-[0-9]{2}-[0-9]{2}$')
N=$(printf '%s\n' "$SNAPS" | grep -c .)
if [ "$N" -gt "$KEEP" ]; then
  printf '%s\n' "$SNAPS" | head -n $((N - KEEP)) | while read -r d; do
    [ -n "$d" ] && rm -rf "${LOCAL_DIR:?}/$d"
  done
fi

# ── on the Pi ──
if ssh -o ConnectTimeout=5 -o BatchMode=yes "$PI" "mkdir -p $PI_DIR" 2>>"$LOG"; then
  PPREV=$(ssh -o BatchMode=yes "$PI" "ls -1 $PI_DIR | grep -E '^[0-9]{4}-[0-9]{2}-[0-9]{2}\$' | grep -v $TODAY | tail -1" 2>>"$LOG")
  PLINK=(); [ -n "$PPREV" ] && PLINK=(--link-dest="../$PPREV")
  rsync -az --delete --exclude='cache/' --exclude='*.tmp' ${PLINK[@]+"${PLINK[@]}"} "$SRC/" "$PI:$PI_DIR/$TODAY/" 2>>"$LOG" \
    && echo "$(date): pi snapshot $TODAY ok" >> "$LOG" \
    || echo "$(date): pi snapshot FAILED" >> "$LOG"
  ssh -o BatchMode=yes "$PI" "cd $PI_DIR && ls -1 | grep -E '^[0-9]{4}-[0-9]{2}-[0-9]{2}\$' | head -n -$KEEP | xargs -r rm -rf" 2>>"$LOG"
else
  echo "$(date): Pi unreachable, pi snapshot skipped" >> "$LOG"
fi

# ── iCloud Drive (off site) ──
ICLOUD="$HOME/Library/Mobile Documents/com~apple~CloudDocs"
if [ -d "$ICLOUD" ]; then
  OFF="$ICLOUD/Orlin backup"
  mkdir -p "$OFF/current" "$OFF/daily"
  rsync -a --delete --exclude='cache/' --exclude='*.tmp' "$SRC/" "$OFF/current/" 2>>"$LOG" \
    && echo "$(date): icloud mirror ok" >> "$LOG" \
    || echo "$(date): icloud mirror FAILED" >> "$LOG"
  tar -C "$SRC" --exclude=./cache --exclude=./pictures --exclude='*.tmp' -czf "$OFF/daily/$TODAY.tar.gz.part" . 2>>"$LOG" \
    && mv "$OFF/daily/$TODAY.tar.gz.part" "$OFF/daily/$TODAY.tar.gz" \
    && echo "$(date): icloud archive $TODAY ok" >> "$LOG" \
    || { rm -f "$OFF/daily/$TODAY.tar.gz.part"; echo "$(date): icloud archive FAILED" >> "$LOG"; }
  ARCH=$(ls -1 "$OFF/daily" | grep -E '^[0-9]{4}-[0-9]{2}-[0-9]{2}\.tar\.gz$')
  AN=$(printf '%s\n' "$ARCH" | grep -c .)
  if [ "$AN" -gt 14 ]; then
    printf '%s\n' "$ARCH" | head -n $((AN - 14)) | while read -r f; do [ -n "$f" ] && rm -f "$OFF/daily/$f"; done
  fi
else
  echo "$(date): iCloud Drive not found, off-site copy skipped" >> "$LOG"
fi
