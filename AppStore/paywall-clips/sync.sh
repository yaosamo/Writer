#!/bin/zsh
# The sync clip keeps its original footage (Mac above, iPhone below, caption strip cleared:
# sync-base-ios.mp4) and gets each language's caption burned in.
#   AppStore/paywall-clips/sync.sh   →   iOSnothing/ProClips/<lang>/Pro-sync.mp4 (English: iOSnothing/Pro-sync.mp4)
set -e
HERE=${0:A:h}; REPO=${HERE:h:h}; WORK=${WORK:-$TMPDIR/paywall-clips}
swift $HERE/render-captions.swift ios $WORK/caps >/dev/null
base=$HERE/sync-base-ios.mp4
dur=$(ffprobe -v error -show_entries format=duration -of csv=p=0 $base)
for dir in $WORK/caps/*(/); do
  lang=${dir:t}; out=$REPO/iOSnothing/ProClips/$lang; [[ $lang == en ]] && out=$REPO/iOSnothing
  mkdir -p $out
  stop=$(( dur - 0.3 ))
  ffmpeg -v error -y -i $base -loop 1 -t $dur -i $dir/sync-0.png -filter_complex \
    "[1:v]format=rgba,fade=t=in:st=0.6:d=0.25:alpha=1,fade=t=out:st=$(( stop - 0.25 )):d=0.25:alpha=1[c];[0:v][c]overlay=x=(W-w)/2:y=1165-h/2:enable='between(t,0.6,$stop)':shortest=1" \
    -t $dur -an -c:v libx264 -crf 25 -preset veryslow -pix_fmt yuv420p -movflags +faststart $out/Pro-sync.mp4
  echo "ok $lang sync"
done
