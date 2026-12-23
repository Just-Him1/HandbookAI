#!/bin/zsh
# Builds the universal app and zips it for a GitHub Release: dist/HandbookAI.zip
set -e
cd "${0:A:h}"
UNIVERSAL=1 ./build.sh dist/HandbookAI.app
rm -f dist/HandbookAI.zip
ditto -c -k --keepParent --norsrc --noextattr dist/HandbookAI.app dist/HandbookAI.zip
shasum -a 256 dist/HandbookAI.zip
