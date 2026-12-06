---
name: run-music-manager
description: Build, launch, drive and screenshot the real MusicManager desktop app (Tauri) headlessly - Xvfb + openbox in a throwaway container, clicked and typed into with xdotool. Use to run/start the app, take a screenshot, or confirm a change works in the actual app (file dialogs, window close, watcher events, drag-and-drop, tag writes) rather than only in the mocked UI tests.
---

# Run MusicManager

The app is driven by `.claude/skills/run-music-manager/driver.sh` (paths here are relative to
the repo root; run everything from there). It starts a container from the project's build image
plus an X server (Xvfb at 1440x900), a window manager (openbox) and xdotool, launches the debug
binary against a **scratch** library and config in `/tmp/mm-run`, and lets you click, type,
drag files in, close the window and take screenshots. Nothing touches your real settings, index
or music.

## Prerequisites

Docker only. The host needs no Rust, WebKitGTK or X tools.

```bash
.claude/skills/run-music-manager/driver.sh image   # builds music-manager-ubuntu first if missing
```

## Build

```bash
.claude/skills/run-music-manager/driver.sh build   # npm run tauri build -- --debug --no-bundle, in the build container
```

Rebuild after every frontend or Rust change; `start` runs whatever binary is in
`src-tauri/target/debug/`.

## Run (agent path)

```bash
D=.claude/skills/run-music-manager/driver.sh
$D start                          # 2 albums x 4 generated, tagged MP3s; waits for the window
$D ss loaded                      # -> /tmp/mm-run/shots/loaded.png  (Read it to look)
$D click 100 169 1.5              # select the first track (row 1); editor opens on the right
$D drag /scratch/cover.jpg 1141 247   # real drag-and-drop of an image onto the album-art box
$D click 1392 846 2               # Save
$D ss saved 1060x200+0+120        # cropped screenshot of the top of the table
$D add-track "The Cerulean" "Night Drive" 5   # new file on disk -> watcher -> row appears
$D click 260 44 3; $D windows     # Library button -> native folder dialog is listed
$D key Escape
$D click 1300 359 0.3; $D key End; $D type " (edited)"   # unsaved edit in Title
$D close; $D ss close-prompt      # WM close request -> "Save changes to ...?" (no edits: app just exits)
$D click 818 499                  # Cancel (587 499 = Discard, which closes the app)
$D alive                          # running / exited
$D stop --clean
```

`driver.sh help` lists every command. `start --from DIR [N]` copies the first N album folders
(default 3) from a real library instead of generating one; DIR is mounted read-only, and edits
only ever touch the copy in `/tmp/mm-run/lib`. Files inside the container: library
`/scratch/lib`, art image `/scratch/cover.jpg`, app stderr via `$D log`. Verify writes with
ffprobe in the container, e.g.:

```bash
docker exec mm-run ffprobe -loglevel error -show_entries stream=codec_name,width:stream_disposition=attached_pic -of compact "/scratch/lib/Harbor Lights/Coastline/01 Song 1.mp3"
```

To test the packaged app instead of the debug build, build the .deb and pass it to `start`.
The driver installs it with apt in the container (so its `Depends` must resolve) and runs
`/usr/bin/music-manager`. Every other command works the same:

```bash
make deb
MM_DEB=dist/MusicManager_0.1.2_amd64.deb .claude/skills/run-music-manager/driver.sh start --from ~/Music/library 3
```

Screen coordinates at 1440x900 (openbox title bar included). Rows are 28px apart:

| Target | x, y |
|---|---|
| Library folder button | 260, 44 |
| Track row n (n = 1, 2, ...) | 100, 141 + 28n |
| Editor: album-art box / Title field / Save | 1141, 247 / 1300, 359 / 1392, 846 |
| Unsaved-changes dialog: Discard / Cancel / Save | 587, 499 / 818, 499 / 888, 499 |
| Folder dialog: first entry / Open | 404, 129 / 1218, 844 |

Take a screenshot before clicking anything new; the layout moves (e.g. the header buttons shift
once a track is selected).

## Test

`make check`, `make test`, `npm run test:ui` (see CLAUDE.md). The UI tests run against a mock
of `window.__TAURI__`; this skill is how to check the real injected Tauri API.

## Gotchas

- **A plain `cargo build` binary loads `devUrl`** (localhost:5173): the window shows only
  "Could not connect to localhost: Connection refused". `driver.sh build` goes through the Tauri
  CLI so the frontend is embedded. A `cargo build` in the container overwrites the same
  `target/debug/music-manager`, so rebuild with the driver afterwards.
- **Xvfb as a non-root user can't create `/tmp/.X11-unix`.** It then has no Unix socket, so
  every client fails to connect even though Xvfb itself keeps running. The run image creates the
  directory (mode 1777).
- **`close` and `windows` need the window manager.** Without openbox, `wmctrl` lists nothing
  and a close request is silently ignored, so the app's close-requested path never runs. The
  window also loses its title bar, which moves every coordinate in the table above up 20px.
- **xdotool can't drag files on its own.** `drag` opens a small GTK drag source (`dragsrc.py`)
  at the top-left, presses on it and moves in steps so GTK starts an XDND drag and the webview
  sees enter/over/drop. A single jump to the target doesn't start the drag.
- **The app detaches from its terminal** (0.1.1+), which would lose its stderr, so the driver
  always launches it with `--foreground`.
- **`pgrep -f music-manager` lies:** it matches wrapper shells whose arguments contain the path.
  `alive` uses `pgrep -x`.
- **No audio device in the container.** Double-clicking a row opens the player bar but it stays
  at 0:00, and `log` shows `ALSA lib ... Unknown PCM default`. Expected; test the player UI, not
  sound. While the player bar is showing, the editor's Save button moves up to about y=801.
- The "AT-SPI accessibility bus", "DRI3" and (after a file dialog) "failed to commit changes to
  dconf ... dbus-launch" warnings in `log` are harmless. No D-Bus session
  or `WEBKIT_DISABLE_COMPOSITING_MODE` is needed: the app and its GTK file dialogs work without
  them (tried both ways).

## Troubleshooting

- `driver: Xvfb did not start` and `xvfb.log` shows `euid != 0, directory /tmp/.X11-unix will
  not be created` -> the run image is stale; run `driver.sh image` again.
- `driver: no debug build` -> `driver.sh build`.
- `docker: ... pull access denied for music-manager-ubuntu` -> `make image-ubuntu` (`image`
  does this for you).
