# tests

Checks that run on a computer, with no MPC and no controller. Each device is tested on
its own.

```
tests/run.sh                  # every device
tests/run.sh push-2           # one device
tests/run.sh apc-mini-mk2
```

For each device, `run.sh` checks that

- the script is valid Lua and has LF line endings,
- its signed `<script>.ini` is there and names the script,
- the script still matches `tests/<id>/pin.sha256`, if the device has one,
- every `tests/<id>/*_test.lua` and `*_test.sh` passes,
- the device's helper program, if it has one (`controllers/<id>/helper`, in Go), passes
  `go vet` and `go test`. Skipped with a note if Go isn't installed,
- the script that runs that helper on the MPC (`<helper>.sh`) is valid `sh`, and the built
  program, if it is there, was built from the helper's sources as they are now
  (`helper/build.sh` rebuilds it),
- and, if you set `MPC_IMG` to a stock MPC OS 3.10.1 Gen2 firmware image, that the
  checksum in the `.ini` is right for the `.lua`:
  `MPC_IMG=~/Downloads/MPC-3.10.1-Gen2-update.img tests/run.sh`.
  Without it, a script edited after signing passes here and is then silently ignored by
  the MPC, so run it this way before installing an edited script.

Needs `lua` and `luac`. The MPC runs Lua 5.4, and `run.sh` uses `lua5.4` / `luac5.4` if
they are installed (macOS: `brew install lua@5.4`, which it finds in Homebrew's own
folder). With any other version it still runs, but warns: **another Lua can accept a
script the MPC refuses.** On 2026-12-10 a Push 2 script passed under Lua 5.5 and the MPC
would not load it ("too many local variables (limit is 200) in main function"; Lua 5.5
allows more).

## What is where

| Path | What |
|---|---|
| `lib/mpc_stub.lua` | A stand-in for the MPC's script environment: MIDI out, input routing, properties with listeners, the clip window, tracks, sequencer, timer. It raises on anything it doesn't have, so a call to something the MPC was never seen to offer fails the test. A script's `settings.txt` is given as text (`stub.new({ settings = "theme = neon" })`); no real file is read. Also a tiny test runner |
| `push-2/push2_test.lua` | The Push 2 script, loaded for real against the stand-in. `stub.new({ libraries = { os = … }, loadlib = … })` is what the script finds in `package.loaded` and as `package.loadlib`; by default there is neither, so a script under test can never run a program or load a library on your computer |
| `push-2/helper_sh_test.sh` | `push2-helper.sh`, which runs the display helper on the MPC as a service, against stand-ins for `systemctl`, `systemd-run` and `pidof`: what it asks systemd for, and that it never leaves two helpers running |
| `apc-mini-mk2/takeover_test.lua` | The APC's fader takeover rules (pickup / scaled / jump), each read from its own `fixtures/<mode>/settings.txt` |
| `apc-mini-mk2/pin.sha256` | The sha256 of the `apcMiniMk2.lua` that was validated on hardware. If the script changes, this check fails: re-sign, re-run the hardware checklist, then update the pin |

## Adding a device

1. `controllers/<id>/` with the script, `device.ini` and a `device.conf` (see
   `controllers/apc-mini-mk2/device.conf` for the keys).
2. `tests/<id>/<something>_test.lua`. Start from `push-2/push2_test.lua`: it shows how
   to load a script into the stand-in and drive it.
3. Sign it (`tools/README.md`), then `tests/run.sh <id>`.

These tests can't show that a call works on the real MPC. Each device also has a
hands-on checklist: `docs/testing.md` (APC mini mk2), `docs/testing-push-2.md`.
