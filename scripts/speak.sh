#!/bin/bash
# Speak text via the dinna.local TTS server.
#
# Usage: scripts/speak.sh TEXT TO SPEAK
# Env:   DINNA_KEY   API key (required)
#        DINNA_URL   endpoint (default http://dinna.local:8000/v1/audio/speech)
#        DINNA_MODEL model name (default "macos-say")
#        DINNA_VOICE voice name (default "Sangeeta (Enhanced)")
#        DINNA_OUT   output file (default: a temp .wav, kept after playback)

set -u

if [ $# -eq 0 ]; then
  echo "usage: $0 TEXT TO SPEAK" >&2
  exit 2
fi
if [ -z "${DINNA_KEY:-}" ]; then
  echo "usage: $0 TEXT TO SPEAK" >&2
  exit 2
fi

TEXT="$*"
URL="${DINNA_URL:-http://dinna.local:8000/v1/audio/speech}"
MODEL="${DINNA_MODEL:-macos-say}"
#VOICE="${DINNA_VOICE:-Sangeeta (Enhanced)}"
#VOICE="${DINNA_VOICE:-Voice 1}"
#VOICE="${DINNA_VOICE:-Aman}"
VOICE="${DINNA_VOICE:-Tara}"
#VOICE="${DINNA_VOICE:-default}"
OUT="${DINNA_OUT:-$(mktemp -t dinna-speak).wav}"

# Build the JSON body with python so quotes and newlines in TEXT are escaped correctly.
BODY=$(python3 -c 'import json,sys; print(json.dumps({"model": sys.argv[1], "input": sys.argv[2], "voice": sys.argv[3]}))' "$MODEL" "$TEXT" "$VOICE") || exit 1

STATUS=$(curl -sS -m 60 -X POST "$URL" \
  -H "Authorization: Bearer $DINNA_KEY" \
  -H "Content-Type: application/json" \
  -d "$BODY" \
  -o "$OUT" -w "%{http_code}")
CURL_STATUS=$?

if [ $CURL_STATUS -ne 0 ]; then
  echo "error: request failed (curl exit $CURL_STATUS)" >&2
  exit 1
fi
if [ "$STATUS" != "200" ]; then
  echo "error: HTTP $STATUS from $URL" >&2
  head -c 500 "$OUT" >&2; echo >&2
  exit 1
fi

echo "saved $OUT"
if command -v afplay >/dev/null 2>&1; then
  afplay "$OUT"
else
    echo "(afplay failed)"
fi
