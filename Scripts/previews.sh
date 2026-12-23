#!/bin/zsh
set -euo pipefail
cd "${0:A:h:h}"
mkdir -p .build docs
swiftc -parse-as-library SpeedLite/Core/{Placement,ProcessSample,Traffic}.swift \
  SpeedLite/Monitor/AppCatalog.swift SpeedLite/UI/{MeterView,RankingView}.swift \
  Scripts/GeneratePreviews.swift -o .build/GeneratePreviews
.build/GeneratePreviews
