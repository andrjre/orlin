#!/bin/bash
# mac_to_pi.sh — push Orlin data from Mac to Pi
# Run via launchd (see com.andrjre.orlin.sync.plist) every 30s.
# --update: never overwrite a file on the Pi that is newer (protects fresh web writes)

PI_USER="andrjre"                        # change if different
PI_HOST="raspberrypi.local"         # on the same network
PI_TAILSCALE="100.64.209.30"        # the Pi's Tailscale address, used when away from it
PI_PATH="/home/andrjre/orlin/data"
LOCAL="$HOME/Documents/projects/orlin/data"

# Safety: never run --delete against a missing or empty source dir
if [ ! -d "$LOCAL" ]; then
  echo "$(date): orlin-sync: source dir missing ($LOCAL), skipping" >> /tmp/orlin-sync.log
  exit 0
fi
if [ -z "$(ls -A "$LOCAL" 2>/dev/null)" ]; then
  echo "$(date): orlin-sync: source dir empty ($LOCAL), skipping" >> /tmp/orlin-sync.log
  exit 0
fi

# Away from the Pi's network (raspberrypi.local doesn't answer), go through Tailscale.
# HostKeyAlias: the Pi's key is known under raspberrypi.local, whichever address is used.
SSH_OPTS="-o ConnectTimeout=5 -o BatchMode=yes -o HostKeyAlias=raspberrypi.local"
if ! ssh $SSH_OPTS -o ConnectTimeout=3 "$PI_USER@$PI_HOST" true 2>/dev/null; then
  PI_HOST="$PI_TAILSCALE"
fi

# First fetch anything the phone changed that hasn't reached this Mac yet
# (the Pi lists those in ~/orlin/sync/pending.json while it keeps retrying).
# Without this, --delete below would remove a note or photo added on the phone
# while the Mac was asleep. --update: a newer copy here is never replaced.
PENDING=$(ssh $SSH_OPTS "$PI_USER@$PI_HOST" \
  'cat ~/orlin/sync/pending.json 2>/dev/null' 2>>/tmp/orlin-sync.log \
  | python3 -c 'import json,sys
try: print("\n".join(p for p in json.load(sys.stdin) if not p.startswith("inbox/")))
except Exception: pass')
if [ -n "$PENDING" ]; then
  printf '%s\n' "$PENDING" | rsync -az --update --files-from=- -e "ssh $SSH_OPTS" \
    "$PI_USER@$PI_HOST:$PI_PATH/" "$LOCAL/" 2>>/tmp/orlin-sync.log
fi

# inbox/: the phone's patches, delivered by the Pi itself (never deleted from here).
rsync -az --update --delete -e "ssh $SSH_OPTS" \
  --exclude='*.tmp' --exclude='cache/exercises/' --exclude='inbox/' \
  "$LOCAL/" \
  "$PI_USER@$PI_HOST:$PI_PATH/" \
  2>>/tmp/orlin-sync.log
