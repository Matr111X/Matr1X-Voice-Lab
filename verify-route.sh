#!/bin/bash
set -euo pipefail
cd "$(dirname "$0")"
r="$PWD/out/Matr1X Voice Lab.app/Contents/Resources"
export HERMES_HOME=$(mktemp -d "$TMPDIR/lab-hermes.XXXXXX")
trap 'sleep 1; rm -rf "$HERMES_HOME" || /usr/bin/trash "$HERMES_HOME"' EXIT
h="$HOME/.local/bin/hermes"
test "$(dirname "$("$h" config path)")" -ef "$HERMES_HOME"
"$h" config set stt.provider matr1xvoice
route(){ "$r/runtime/bin/python3.12" -I -B "$r/app/route.py" "$1" turbo; }
route on
test "$("$h" config get stt.provider)" = matr1xvoicelab
say -v Tingting -o "$HERMES_HOME/test 1.wav" --data-format=LEI16@16000 '今天我们测试语音识别。'
payload='/Applications/Hermes Agent.app/Contents/Resources/agent-payload'
(cd "$payload/hermes-agent"; "$payload/venv/bin/python" -c 'import os,sys
from speech.transcription.transcriber import transcribe_audio
from hermes_cli.config import load_config
assert load_config()["stt"]["provider"]=="matr1xvoicelab"
r=transcribe_audio(sys.argv[1]);print(r); assert r["success"] and "今天我们测试语音识别" in r["transcript"]' "$HERMES_HOME/test 1.wav")
route off
test "$("$h" config get stt.provider)" = matr1xvoice
