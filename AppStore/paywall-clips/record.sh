#!/bin/zsh
# Records the iPhone paywall clips in every language (or the ones given) on an iPhone 16 Pro simulator.
#   AppStore/paywall-clips/record.sh [lang ...]
# Each clip: run one DemoRecording scene while recording the screen, cut it at the scene's
# begin/end marks, take the 5:6 slice the paywall shows, and burn in that language's captions
# at the moments the scene logged. Output: iOSnothing/ProClips/<lang>/Pro-<scene>.mp4
# (English goes to iOSnothing/Pro-<scene>.mp4, the fallback). compose.py needs numpy: PY=<python with numpy>.
set -e
HERE=${0:A:h}; REPO=${HERE:h:h}
SIM=${SIM:-AF522559-07D2-4061-9B06-597A2E82E1E0}   # iPhone 16 Pro, iOS 18.5
WORK=${WORK:-$TMPDIR/paywall-clips}; DD=$WORK/dd
SCENES=(${=SCENES:-folders themes images notes lists next})
LANGS=(${@:-$(python3 -c "import json;print(' '.join(json.load(open('$HERE/scripts.json'))))")})
mkdir -p $WORK
xcrun simctl boot $SIM 2>/dev/null || true
xcrun simctl bootstatus $SIM -b >/dev/null
xcrun simctl status_bar $SIM override --time 9:41 2>/dev/null || true

if [[ -z $SKIP_BUILD ]]; then
  xcodebuild -project $REPO/Nothing.xcodeproj -scheme iOSnothing -destination "id=$SIM" -derivedDataPath $DD build-for-testing -quiet
fi
XCTESTRUN=$(ls $DD/Build/Products/*.xctestrun | head -1)
swift $HERE/render-captions.swift ios $WORK/caps >/dev/null

for lang in $LANGS; do
  python3 -c "import json,sys;json.dump(json.load(open('$HERE/scripts.json'))['$lang']['seed'],open('$WORK/seed-$lang.json','w'),ensure_ascii=False)"
  out=$REPO/iOSnothing/ProClips/$lang; [[ $lang == en ]] && out=$REPO/iOSnothing
  mkdir -p $out
  for scene in $SCENES; do
    name=${(C)scene[1]}${scene[2,-1]}
    raw=$WORK/raw-$lang-$scene.mp4; marks=$WORK/marks-$lang-$scene.txt
    # simctl sometimes drops a second or two of a recording; compose.py notices and we go again
    for attempt in 1 2 3 4 5; do
      rm -f $raw $marks $WORK/rec.err
      xcrun simctl io $SIM recordVideo --codec=h264 --force $raw 2> $WORK/rec.err &
      rec=$!
      until grep -q "Recording started" $WORK/rec.err 2>/dev/null; do sleep 0.02; done
      TEST_RUNNER_RECORD_DEMO=1 TEST_RUNNER_DEMO_LANG=$lang TEST_RUNNER_DEMO_SCRIPT=$HERE/scripts.json \
      TEST_RUNNER_DEMO_CATALOG=$REPO/Notes/Localizable.xcstrings TEST_RUNNER_DEMO_SEED=$WORK/seed-$lang.json \
      TEST_RUNNER_DEMO_MARKS=$marks TEST_RUNNER_DEMO_IMAGE=$HERE/demo-image.jpg \
        xcodebuild test-without-building -xctestrun $XCTESTRUN -destination "id=$SIM" \
        -only-testing:iOSnothingUITests/DemoRecording/test$name -quiet > $WORK/test-$lang-$scene.log 2>&1 || { echo "FAILED $lang $scene (see $WORK/test-$lang-$scene.log)"; kill -INT $rec; wait $rec; continue 2; }
      kill -INT $rec; wait $rec || true
      ${PY:-python3} $HERE/compose.py ios $raw $marks 0 $WORK/caps/$lang $scene $out/Pro-$scene.mp4 && break
      echo "retry $lang $scene"
    done
    echo "ok $lang $scene"
  done
done
