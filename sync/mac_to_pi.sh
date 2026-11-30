#!/bin/bash
# mac_to_pi.sh — push Orlin data from Mac to Pi
# Run via launchd (see com.andrjre.orlin.sync.plist) every 30s.
# --update: never overwrite a file on the Pi that is newer (protects fresh web writes)

PI_USER="andrjre"                        # change if different
PI_HOST="raspberrypi.local"         # or IP address e.g. 192.168.1.42
PI_PATH="/home/andrjre/orlin/data"
LOCAL="$HOME/Documents/orlin/data"

# Safety: never run --delete against a missing or empty source dir
if [ ! -d "$LOCAL" ]; then
  echo "$(date): orlin-sync: source dir missing ($LOCAL), skipping" >> /tmp/orlin-sync.log
  exit 0
fi
if [ -z "$(ls -A "$LOCAL" 2>/dev/null)" ]; then
  echo "$(date): orlin-sync: source dir empty ($LOCAL), skipping" >> /tmp/orlin-sync.log
  exit 0
fi

rsync -az --update --delete \
  --exclude='*.tmp' --exclude='cache/exercises/' \
  "$LOCAL/" \
  "$PI_USER@$PI_HOST:$PI_PATH/" \
  2>>/tmp/orlin-sync.log
