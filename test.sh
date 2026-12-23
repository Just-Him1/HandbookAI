#!/bin/zsh
# Quick checks. Add a PDF path and questions to test with the real Claude.
cd "${0:A:h}" && swift run -q handbook-check "$@"
