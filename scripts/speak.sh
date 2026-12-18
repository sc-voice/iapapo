#!/bin/bash
# Speak text via the dinna.local TTS server.
#
# Usage: scripts/speak.sh [--voice VOICE] TEXT TO SPEAK
#        scripts/speak.sh --voices        list voices available on the server
#        --key KEY overrides DINNA_KEY for this call
# Env:   DINNA_KEY   API key (required unless --key is given)
#        DINNA_URL   endpoint (default http://dinna.local:8000/v1/audio/speech)
#        DINNA_MODEL model name (default "macos-say")
#        DINNA_VOICE voice name, used when --voice is absent (default am_adam)
#        DINNA_OUT   output file (default: a temp .wav, kept after playback)

set -u

LIST=0
VOICE_ARG=""
KEY_ARG=""
while [ $# -gt 0 ]; do
  case "$1" in
    --voices) LIST=1; shift ;;
    --voice)
      [ $# -ge 2 ] || { echo "error: --voice needs a VOICE argument" >&2; exit 2; }
      VOICE_ARG="$2"; shift 2 ;;
    --key)
      [ $# -ge 2 ] || { echo "error: --key needs a KEY argument" >&2; exit 2; }
      KEY_ARG="$2"; shift 2 ;;
    --) shift; break ;;
    *) break ;;
  esac
done
DINNA_KEY="${KEY_ARG:-${DINNA_KEY:-}}"
if [ $LIST -eq 0 ] && [ $# -eq 0 ]; then
  echo "usage: $0 [--key KEY] [--voice VOICE] TEXT TO SPEAK | $0 [--key KEY] --voices" >&2
  exit 2
fi
if [ -z "$DINNA_KEY" ]; then
  echo "usage: $0 [--key KEY] [--voice VOICE] TEXT TO SPEAK | $0 [--key KEY] --voices" >&2
  exit 2
fi

TEXT="$*"
URL="${DINNA_URL:-http://dinna.local:8000/v1/audio/speech}"
#MODEL="${DINNA_MODEL:-macos-say}"
MODEL="${DINNA_MODEL:-Kokoro-82M-bf16}"
#VOICE="${DINNA_VOICE:-Sangeeta (Enhanced)}"
#VOICE="${DINNA_VOICE:-Voice 1}"
#VOICE="${DINNA_VOICE:-Aman}"
#VOICE="${DINNA_VOICE:-Tara}"
VOICE="${VOICE_ARG:-${DINNA_VOICE:-bf_isabella}}"
#VOICE="${DINNA_VOICE:-default}"
OUT="${DINNA_OUT:-$(mktemp -t dinna-speak).wav}"

if [ $LIST -eq 1 ]; then
  VOICES_URL="${URL%/v1/audio/speech}/v1/audio/voices?model=$MODEL"
  VOICES_BODY=$(mktemp -t dinna-voices)
  STATUS=$(curl -sS -m 60 "$VOICES_URL" -H "Authorization: Bearer $DINNA_KEY" \
    -o "$VOICES_BODY" -w "%{http_code}") || { echo "error: request failed for $VOICES_URL" >&2; exit 1; }
  if [ "$STATUS" != "200" ]; then
    echo "error: HTTP $STATUS from $VOICES_URL" >&2
    head -c 500 "$VOICES_BODY" >&2; echo >&2
    exit 1
  fi
  python3 -c 'import json,sys
d = json.load(open(sys.argv[1]))
v = d.get("voices", d) if isinstance(d, dict) else d
for x in v: print(x.get("id", x) if isinstance(x, dict) else x)' "$VOICES_BODY" \
    || { echo "error: could not parse voices from $VOICES_URL" >&2; exit 1; }
  exit 0
fi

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
