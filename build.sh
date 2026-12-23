#!/bin/zsh
# Builds HandbookAI.app next to this script. Needs only Apple's Command Line Tools.
# For testing, "./build.sh /some/folder/Name.app some.bundle.id" makes a separate copy.
set -e
cd "${0:A:h}"
swift build -c release --product HandbookAI
APP=${1:-HandbookAI.app}
ID=${2:-local.cj.handbookai}
mkdir -p $APP/Contents/MacOS $APP/Contents/Resources
cp Resources/HandbookAI.icns $APP/Contents/Resources/   # drawn by tools/make-icon.swift
cp .build/release/HandbookAI $APP/Contents/MacOS/.new && mv -f $APP/Contents/MacOS/.new $APP/Contents/MacOS/HandbookAI
cat > $APP/Contents/Info.plist <<P
<?xml version="1.0" encoding="UTF-8"?>
<!DOCTYPE plist PUBLIC "-//Apple//DTD PLIST 1.0//EN" "http://www.apple.com/DTDs/PropertyList-1.0.dtd">
<plist version="1.0"><dict>
<key>CFBundleName</key><string>${${APP:t}%.app}</string>
<key>CFBundleExecutable</key><string>HandbookAI</string>
<key>CFBundleIdentifier</key><string>$ID</string>
<key>CFBundleIconFile</key><string>HandbookAI</string>
<key>CFBundlePackageType</key><string>APPL</string>
<key>CFBundleShortVersionString</key><string>2.1</string>
<key>CFBundleVersion</key><string>1</string>
<key>LSMinimumSystemVersion</key><string>14.0</string>
<key>NSHighResolutionCapable</key><true/>
<key>NSMicrophoneUsageDescription</key><string>So you can ask the handbook questions out loud. It only listens while the mic button is on or the shortcut is held.</string>
<key>NSSpeechRecognitionUsageDescription</key><string>To turn what you say into a question, on this Mac whenever possible.</string>
</dict></plist>
P
# A signature tied to the id, not the exact build, so macOS keeps the microphone permission after updates.
codesign --force --sign - --identifier $ID -r="designated => identifier \"$ID\"" $APP
echo "Built ${APP:A}"
