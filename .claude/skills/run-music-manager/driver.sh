#!/usr/bin/env bash
# Drive the real MusicManager app headlessly: an Xvfb + openbox desktop in a throwaway
# container built on the project's build image, driven with xdotool/wmctrl from the host.
# Run from the repo root. See SKILL.md next to this file.
set -euo pipefail

ROOT=$(git rev-parse --show-toplevel)
SKILL=.claude/skills/run-music-manager
BUILD_IMAGE=music-manager-ubuntu
RUN_IMAGE=music-manager-run
NAME=mm-run
SCRATCH=${MM_SCRATCH:-/tmp/mm-run}
CACHE=${CACHE:-$HOME/.cache/music-manager-build}
U="$(id -u):$(id -g)"
# App binary inside the container; override to test an installed package (see SKILL.md).
BIN=${MM_BIN:-/src/src-tauri/target/debug/music-manager}

x() { docker exec -u "$U" -e DISPLAY=:99 -e HOME=/tmp "$NAME" "$@"; }
die() { echo "driver: $*" >&2; exit 1; }
wait_for() { # wait_for <seconds> <command...>
  local t=$1; shift
  for _ in $(seq $((t * 2))); do "$@" >/dev/null 2>&1 && return 0; sleep 0.5; done
  return 1
}

cmd=${1:-help}; shift || true
case $cmd in
  image) # Build the run image (build image + X server, WM, xdotool, ImageMagick, ffmpeg).
    docker image inspect "$BUILD_IMAGE" >/dev/null 2>&1 || make -C "$ROOT" image-ubuntu
    docker build -t "$RUN_IMAGE" - <<EOF
FROM $BUILD_IMAGE
RUN apt-get update && DEBIAN_FRONTEND=noninteractive apt-get install -y --no-install-recommends \
      xvfb x11-utils openbox wmctrl xdotool imagemagick ffmpeg python3-gi gir1.2-gtk-3.0 \
    && rm -rf /var/lib/apt/lists/* \
    && mkdir -m 1777 /tmp/.X11-unix
# ^ Xvfb runs as the host uid and can't create its socket directory itself.
EOF
    ;;

  build) # Debug build with the frontend embedded (plain `cargo build` would load devUrl).
    mkdir -p "$CACHE/cargo" "$CACHE/npm"
    docker run --rm -u "$U" -e HOME=/tmp/home -v "$ROOT":/src \
      -v "$CACHE/cargo":/usr/local/cargo/registry -v "$CACHE/npm":/tmp/home/.npm "$BUILD_IMAGE" \
      sh -c '[ -d node_modules ] || npm ci; npm run tauri build -- --debug --no-bundle'
    ;;

  start) # start [--from DIR [N]]: fresh scratch library (generated, or N album folders copied from DIR), launch.
    [ -n "${MM_BIN:-}${MM_DEB:-}" ] || [ -x "$ROOT/src-tauri/target/debug/music-manager" ] || die "no debug build; run: $0 build"
    docker rm -f "$NAME" >/dev/null 2>&1 || true
    rm -rf "$SCRATCH"; mkdir -p "$SCRATCH"/{lib,data,shots,config/music-manager}
    echo '{"library_path": "/scratch/lib"}' > "$SCRATCH/config/music-manager/config.json"
    src_mount=()
    if [ "${1:-}" = --from ]; then
      src=$(realpath "${2:?--from needs a directory}"); n=${3:-3}
      src_mount=(-v "$src":/library:ro)   # the real library is never written to
    fi
    docker run -d --name "$NAME" -v "$ROOT":/src:ro -v "$SCRATCH":/scratch "${src_mount[@]}" \
      "$RUN_IMAGE" sleep infinity >/dev/null
    # MM_DEB: install a .deb (path relative to the repo root) and run its binary.
    if [ -n "${MM_DEB:-}" ]; then
      docker exec "$NAME" sh -c "apt-get update -qq && apt-get install -y -qq /src/$MM_DEB >/dev/null" \
        || die "installing $MM_DEB failed"
      BIN=/usr/bin/music-manager
    fi
    if [ ${#src_mount[@]} -gt 0 ]; then
      x sh -c "cd /library && find . -name '*.mp3' -printf '%h\n' | sort -u | head -n $n |
        while read -r d; do mkdir -p \"/scratch/lib/\$d\" && cp \"\$d\"/*.mp3 \"/scratch/lib/\$d/\"; done"
    else
      "$0" add-track "The Cerulean" "Night Drive" 1 2 3 4
      "$0" add-track "Harbor Lights" "Coastline" 1 2 3 4
    fi
    # A blue 200x200 JPEG to use as album art (choose-art / drag-drop tests).
    x convert -size 200x200 xc:'#1d6fa5' /scratch/cover.jpg
    docker exec -d -u "$U" -e HOME=/tmp "$NAME" sh -c 'Xvfb :99 -screen 0 1440x900x24 >/scratch/xvfb.log 2>&1'
    wait_for 10 x xdpyinfo || die "Xvfb did not start; see $SCRATCH/xvfb.log"
    docker exec -d -u "$U" -e DISPLAY=:99 -e HOME=/tmp "$NAME" sh -c 'openbox >/scratch/openbox.log 2>&1'
    sleep 1
    docker exec -d -u "$U" -e DISPLAY=:99 -e HOME=/tmp -e XDG_CONFIG_HOME=/scratch/config \
      -e XDG_DATA_HOME=/scratch/data "$NAME" \
      sh -c "$BIN --foreground >/scratch/app.log 2>&1"
    wait_for 60 sh -c "docker exec -e DISPLAY=:99 $NAME wmctrl -l | grep -q ' MusicManager\$'" \
      || die "no MusicManager window after 60s; see $SCRATCH/app.log"
    sleep 4   # first scan + render
    echo "running; library at $SCRATCH/lib (container /scratch/lib), screenshots in $SCRATCH/shots"
    ;;

  add-track) # add-track ARTIST ALBUM N... : write tagged 3-second silent MP3s into the library.
    artist=$1 album=$2; shift 2
    for n in "$@"; do
      x mkdir -p "/scratch/lib/$artist/$album"
      x ffmpeg -loglevel error -y -f lavfi -i anullsrc=r=44100:cl=stereo -t 3 -c:a libmp3lame -b:a 128k \
        -id3v2_version 4 -metadata title="Song $n" -metadata artist="$artist" -metadata album_artist="$artist" \
        -metadata album="$album" -metadata track="$n" -metadata date=2024 -metadata genre=Synthwave \
        "/scratch/lib/$artist/$album/$(printf %02d "$n") Song $n.mp3"
    done
    ;;

  ss) # ss NAME [WxH+X+Y]: screenshot (optionally cropped) to $SCRATCH/shots/NAME.png
    out=/scratch/shots/${1:?name}.png
    x import -window root ${2:+-crop "$2"} "$out"
    echo "$SCRATCH/shots/$1.png"
    ;;
  click)    x xdotool mousemove "$1" "$2" click 1; sleep "${3:-0.7}" ;;
  dblclick) x xdotool mousemove "$1" "$2" click --repeat 2 --delay 80 1; sleep 0.7 ;;
  rclick)   x xdotool mousemove "$1" "$2" click 3; sleep 0.7 ;;
  type)     x xdotool type --delay 20 "$1"; sleep 0.3 ;;
  key)      x xdotool key "$@"; sleep 0.5 ;;
  windows)  x wmctrl -l ;;
  close)    x wmctrl -c MusicManager; sleep 1.5 ;;  # WM close request, like the title-bar ×
  drag) # drag FILE X Y: drag FILE (container path) from a GTK drag source and drop it at X,Y.
    file=${1:?file} tx=${2:?x} ty=${3:?y}
    docker exec -d -u "$U" -e DISPLAY=:99 -e HOME=/tmp "$NAME" python3 "/src/$SKILL/dragsrc.py" "$file"
    wait_for 10 sh -c "docker exec -e DISPLAY=:99 $NAME wmctrl -l | grep -q ' dragsrc\$'" || die "drag source didn't open"
    sleep 0.5
    # The source window sits at the top-left (see dragsrc.py). Press, move in steps so GTK
    # starts a drag and the target sees enter/over, then release.
    x xdotool mousemove 60 60 mousedown 1
    for i in $(seq 1 12); do x xdotool mousemove $((60 + (tx - 60) * i / 12)) $((60 + (ty - 60) * i / 12)); sleep 0.08; done
    sleep 0.4; x xdotool mouseup 1; sleep 1
    x pkill -f dragsrc.py || true
    ;;
  log)   cat "$SCRATCH/app.log" ;;
  alive) x pgrep -x music-manager >/dev/null && echo running || echo exited ;;
  stop)  docker rm -f "$NAME" >/dev/null 2>&1 || true; echo stopped; [ "${1:-}" = --clean ] && rm -rf "$SCRATCH" ;;
  *)
    cat <<'EOF'
usage: driver.sh COMMAND [ARGS]       (run from the repo root; coordinates are screen pixels)
  image                     build the run image (once, or after changing this script's image)
  build                     debug build with the frontend embedded
  start [--from DIR [N]]    fresh scratch library (generated, or N album folders copied from DIR) and launch
  add-track ARTIST ALBUM N...   write tagged silent MP3s into the library (the watcher picks them up)
  ss NAME [WxH+X+Y]         screenshot (optionally cropped) to $MM_SCRATCH/shots/NAME.png
  click X Y [WAIT] | dblclick X Y | rclick X Y
  type TEXT | key KEYS...   xdotool type / key (e.g. key ctrl+a, key End)
  drag FILE X Y             real drag-and-drop of FILE (container path, e.g. /scratch/cover.jpg) onto X,Y
  close                     window-manager close request (like the title-bar x)
  windows | alive | log     list windows, is the app process running, print the app's stderr
  stop [--clean]            remove the container (--clean also deletes the scratch dir)
EOF
    ;;
esac
