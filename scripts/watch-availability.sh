#!/usr/bin/env bash
# Run in a separate terminal during a Jenkins deployment to demonstrate availability.
set -u
URL="${1:-http://127.0.0.1/health}"
INTERVAL="${INTERVAL:-0.3}"

echo "Watching $URL every ${INTERVAL}s. Press Ctrl+C to stop."
while true; do
  BODY="$(curl --silent --show-error --connect-timeout 1 --max-time 2 "$URL" 2>/dev/null)" && RC=0 || RC=$?
  if [[ "$RC" -eq 0 ]]; then
    printf '%s OK %s\n' "$(date '+%H:%M:%S.%3N')" "$BODY"
  else
    printf '%s DOWN (curl exit %s)\n' "$(date '+%H:%M:%S.%3N')" "$RC"
  fi
  sleep "$INTERVAL"
done
