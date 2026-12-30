#!/bin/bash
set -euo pipefail
cd "$(dirname "$0")"
base='../build/out/Matr1X Voice Lab.app'
app='out/Matr1X Voice Lab.app'
mkdir -p out
stage=$(mktemp -d ./out/.stage.XXXXXXXX)
trap 'rm -rf "$stage"' EXIT
p="$stage/Matr1X Voice Lab.app"
swiftc -O -target arm64-apple-macosx26.0 -swift-version 5 Audio.swift Core.swift Session.swift Native.swift Integrations.swift ModelManager.swift Smoke.swift -o "$stage/Lab"
cp -cR "$base" "$p"
r="$p/Contents/Resources/app"
rm "$r/lab.py" "$r/index.html"
cp ../build/src/Lab.icns "$p/Contents/Resources/Lab.icns"
cp Info.plist "$p/Contents/Info.plist"
cp "$stage/Lab" "$p/Contents/MacOS/Lab"
cp engine.py route.py engine_daemon.py ../{context_lab,stream_worker,deepseek_asr,human_voice,script_forms,phonetics,punctuation}.py "$r/"
rm -rf "$r/models" "$r/qwen" "$r/punct"
cp menubar-icon-36.png "$p/Contents/Resources/menubar-icon.png"
id=$(tr -d '\n' < signer.sha1)
[[ $id =~ ^[A-F0-9]{40}$ ]]
codesign -f -s "$id" --timestamp=none "$p"
codesign --verify --deep --strict "$p"
if [[ -d "$app" ]];then mv "$app" "$stage/previous.app";fi
mv "$p" "$app"
