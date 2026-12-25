#!/bin/bash
# Builds and tests Daubly on the owner's Mac mini. .github/mac-part.txt: parts joined with +
#   core | build | unit | flow | shots | dark | variants | languages | release | reference   (shots = design PNG comparison set)
set -uo pipefail
cd "$(dirname "$0")/../ios" || exit 1
PART="+$(awk 'NR==1{print $1}' ../.github/mac-part.txt)+"; OUT="$RESULTS_DIR"; mkdir -p "$OUT"
has() { case "$PART" in *"+$1+"*) return 0;; *) return 1;; esac; }
stamp() { echo "== $(date -u '+%H:%M:%S') $*" | tee -a "$OUT/timeline.txt"; }
{ git rev-parse HEAD; xcodebuild -version; sw_vers; } > "$OUT/BUILD-INFO.txt"
SIMS=(); cleanup() { for s in "${SIMS[@]:-}"; do [ -n "$s" ] && { xcrun simctl shutdown "$s"; xcrun simctl delete "$s"; } >/dev/null 2>&1; done; }; trap cleanup EXIT
RT=$(xcrun simctl list runtimes -j | python3 -c "import json,sys; r=[x for x in json.load(sys.stdin)['runtimes'] if x.get('isAvailable') and x.get('platform')=='iOS']; r.sort(key=lambda x:[int(p) for p in x['version'].split('.')]); print(r[-1]['identifier'])")
newsim() { UDID=""; local n=$1; shift; for t in "$@"; do UDID=$(xcrun simctl create "Daubly-$n-$$" "com.apple.CoreSimulator.SimDeviceType.$t" "$RT" 2>/dev/null) && { echo "$n: $t $RT" >> "$OUT/devices.txt"; break; }; done
  [ -n "$UDID" ] || { echo "no simulator $n"; exit 1; }; SIMS+=("$UDID"); xcrun simctl boot "$UDID"; xcrun simctl bootstatus "$UDID" -b >/dev/null; xcrun simctl status_bar "$UDID" override --time 9:41 --batteryState charged --batteryLevel 100; }
RC=0; CORE=""
if has core; then ( swift test -c release -Xswiftc -enable-testing --package-path Core > "$OUT/core.txt" 2>&1; echo "core exit $?" >> "$OUT/core.txt" ) & CORE=$!; fi
if has reference; then python3 -m venv "$OUT/../venv" && "$OUT/../venv/bin/pip" -q install numpy && "$OUT/../venv/bin/python" tools/palette_order.py 2>&1 | tee "$OUT/reference.txt"; rm -rf reference/build; fi
if [ "$PART" != "+core+" ] && [ "$PART" != "+reference+" ]; then
  stamp build; xcodegen generate || exit 1
  XC=(-project Daubly.xcodeproj -scheme Daubly -derivedDataPath "$DERIVED_DATA" -clonedSourcePackagesDirPath "$PACKAGES_DIR" CODE_SIGNING_ALLOWED=NO -IDEBuildingContinueBuildingAfterErrors=YES)
  xcodebuild build-for-testing "${XC[@]}" SWIFT_OPTIMIZATION_LEVEL=-O -destination "id=$SIMULATOR_ID" > "$OUT/build.txt" 2>&1
  grep -E "error:|warning:" "$OUT/build.txt" | sort -u > "$OUT/problems.txt"; grep "error:" "$OUT/problems.txt" | head -80
  cp Daubly.xcodeproj/project.xcworkspace/xcshareddata/swiftpm/Package.resolved "$OUT/" 2>/dev/null
  if ! grep -qF "** TEST BUILD SUCCEEDED **" "$OUT/build.txt"; then tail -30 "$OUT/build.txt"; [ -n "$CORE" ] && wait $CORE; exit 1; fi
  APP="$DERIVED_DATA/Build/Products/Debug-iphonesimulator/Daubly.app"
  case "$PART" in *+flow-*|*+tenflow-*) FLOWS=1;; *) FLOWS="";; esac
  if has unit || has flow || [ -n "$FLOWS" ] || has shots || has dark; then newsim main iPhone-17-Pro iPhone-16-Pro; MAIN=$UDID
    # A new simulator is busy with itself for a while. The first launch of the app belongs to that time, not to a test.
    stamp warm-up; xcrun simctl install "$MAIN" "$APP"; xcrun simctl launch "$MAIN" com.daubly.app -demoData -skipOnboarding -noAds >/dev/null; sleep 90; xcrun simctl terminate "$MAIN" com.daubly.app
    # As if the painter had refused. One flow checks that the app explains it, no other test saves to Photos.
    xcrun simctl privacy "$MAIN" revoke photos-add com.daubly.app; echo "photos-add revoked: $?" >> "$OUT/devices.txt"; fi
  go() { rm -rf "$OUT/$1.xcresult"; xcodebuild test-without-building "${XC[@]}" -destination "id=$MAIN" -parallel-testing-enabled NO "-only-testing:$2" ${TIMES:+-test-iterations $TIMES} -resultBundlePath "$OUT/$1.xcresult" > "$OUT/$1.txt" 2>&1; }
  # Only a test runner that never started gets a second chance. A test that failed stays failed.
  t() { stamp "$1"; if ! go "$1" "$2"; then
      if grep -q "failed to initialize for UI testing" "$OUT/$1.txt" && ! grep -q "Test Case" "$OUT/$1.txt"; then stamp "$1: runner did not start, again"; mv "$OUT/$1.txt" "$OUT/$1-first.txt"; go "$1" "$2" || RC=1; else RC=1; fi; fi
    grep -E "Test [Cc]ase.*(passed|failed)|error:|Executed" "$OUT/$1.txt" | tee "$OUT/$1-summary.txt"
    mkdir -p "$OUT/$1"; xcrun xcresulttool export attachments --path "$OUT/$1.xcresult" --output-path "$OUT/$1" >/dev/null 2>&1; rm -rf "$OUT/$1.xcresult"; }
  has unit && t unit DaublyTests; has flow && t flow DaublyUITests/FlowTests
  # flow-testName: one flow on its own, so that slow ones can run side by side.
  for p in ${PART//+/ }; do case "$p" in flow-*) t "$p" "DaublyUITests/FlowTests/${p#flow-}";; esac; done
  # tenflow-testName: ten times in a row, every failure counts. Shows whether something fails only now and then.
  for p in ${PART//+/ }; do case "$p" in tenflow-*) TIMES=10 t "$p" "DaublyUITests/FlowTests/${p#tenflow-}";; esac; done
   if has shots; then t shots DaublyUITests/StoreScreenshotTests/testLightScreens; fi
  if has dark; then xcrun simctl ui "$MAIN" appearance dark; t dark DaublyUITests/StoreScreenshotTests/testDarkScreens; fi
  if has variants || has languages; then
    # Prints when the app is not running after the wait, so that a home screen is never taken for a screen of the app.
    shot() { snap "$@"; for _ in 1 2; do xcrun simctl spawn "$UDID" launchctl list 2>/dev/null | grep "com.daubly.app" >/dev/null && return; stamp "$1: app is not running, again"; snap "$@"; done; }
    snap() { xcrun simctl terminate "$UDID" com.daubly.app >/dev/null 2>&1; xcrun simctl launch "$UDID" com.daubly.app -demoData -skipOnboarding -noAds -forceFree -screen "$2" "${@:4}" >/dev/null; sleep "$3"
      # Under 200 KB there is only the launch spinner: slow machine, look again.
      for _ in 1 2 3 4 5 6 7 8; do xcrun simctl io "$UDID" screenshot "$1" >/dev/null 2>&1; [ "$(wc -c < "$1")" -gt 200000 ] && break; sleep 12; done; }
    main() { mkdir -p "$1"; shot "$1/warmup.png" gallery 45; rm -f "$1/warmup.png"; for s in onboarding gallery crop studio easel finished printKit paywall settings limit pictures; do w=22; [ $s = studio ] && w=60; shot "$1/$s.png" $s $w; done; }
    if has variants; then stamp small; newsim small iPhone-SE-3rd-generation iPhone-16e; xcrun simctl install "$UDID" "$APP"; main "$OUT/small"
    stamp xxl; newsim xxl iPhone-17-Pro iPhone-16-Pro; xcrun simctl install "$UDID" "$APP"; xcrun simctl ui "$UDID" content_size accessibility-extra-large; main "$OUT/xxl_text"; xcrun simctl ui "$UDID" content_size large; fi
    if has languages; then stamp languages; newsim lang iPhone-17-Pro iPhone-16-Pro; xcrun simctl install "$UDID" "$APP"; mkdir -p "$OUT/languages"; for l in en de fr es lv pl; do for s in gallery paywall; do shot "$OUT/languages/${l}_$s.png" $s 22 -AppleLanguages "($l)"; done; done; fi
  fi
  if has release; then stamp release; xcodebuild build "${XC[@]}" -configuration Release -destination "generic/platform=iOS" > "$OUT/release.txt" 2>&1 || RC=1
    grep -E "error:|\*\* BUILD" "$OUT/release.txt" | sort -u | tee "$OUT/release-summary.txt"; du -sm "$DERIVED_DATA/Build/Products/Release-iphoneos/Daubly.app" | tee -a "$OUT/release-summary.txt"; fi
fi
[ -n "$CORE" ] && wait $CORE; if has core; then grep -E "error:|failed|Executed|core exit" "$OUT/core.txt" | head -60; grep -q "core exit 0" "$OUT/core.txt" || RC=1; fi
mkdir -p "$OUT/crashes"; find ~/Library/Logs/DiagnosticReports -iname "*Daubly*" -newer "$OUT/BUILD-INFO.txt" -exec cp {} "$OUT/crashes/" \; 2>/dev/null
stamp "end $RC"; exit $RC
