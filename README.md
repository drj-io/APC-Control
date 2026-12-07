# APC-Control

Two-way control of the **Akai MPC** clip matrix from an **Akai APC mini mk2**.

The APC's 8×8 pads launch clips and scenes, its faders set track volumes, and its
LEDs mirror the MPC's clip colours and play/queue/record states live — so a change
made on either side shows on both. It runs as a native MPC **device script** (Lua)
loaded by the MPC itself; no computer sits in the signal path.

> **Status:** validated end-to-end on an **MPC XL, MPC OS 3.10.1.12 (Gen2)** on
> 2026-12-07 — clip launch/stop, colour sync, play/stop state, scene launch,
> faders→volume, and Shift+arrow banking all working. Two local customisations are in
> and tested too: the **bottom row defaults to Clip-Stop** and a **Drum/Note mode
> guard** auto-returns the pads to the clip launcher. See
> [`docs/testing.md`](docs/testing.md). Target also includes the **MPC Live III**
> (same MPC OS; see roadmap).

## Quick start

1. On the MPC: enable **Developer** SSH (Preferences → Enhancements, then
   SHIFT+MENU → Developer). Login is `root`, no password; use a trusted network and
   turn it off when done.
2. Deploy: `tools/deploy.sh mpc-xl.local`
3. **Save your project**, restart the MPC app, then plug in the APC.

Full details: [`controllers/apc-mini-mk2/README.md`](controllers/apc-mini-mk2/README.md).

## How it works

MPC OS 3.10.1 scans `/nvme/MPC Documents/Devices/<folder>/` for `.ini` + `.lua`
script pairs and runs them inside the MPC app. The script listens to the MPC's
`clipMatrixAperture` properties (clip colour/state/selection, scene state) to paint
the APC's LEDs, and calls `TriggerClip` / `TriggerRow` / `StopClipsOnTrack` / volume
when you press pads, scene buttons, track buttons, or move faders. The MPC loads a
script only if its `.ini` checksum matches the `.lua`; the committed `.ini` is already
signed for the stock script. See [`docs/`](docs/).

## Repository layout

```
controllers/apc-mini-mk2/
  apcMiniMk2.lua   the controller script (vendored, do not edit - checksummed)
  apcMiniMk2.ini   signed descriptor to deploy (ports + script + checksum)
  device.ini       unsigned template; only needed to re-sign after editing the .lua
  README.md        device usage: install, controls, lights, troubleshooting
tools/
  deploy.sh        scp the signed pair to the MPC (/nvme path); does NOT restart
  sign_scripts.py  re-sign after editing the .lua (needs your own firmware image)
  README.md
docs/
  protocol-apc-mini-mk2.md   APC byte-level MIDI reference
  mpc-controller-scripts.md  MPC Lua API, paths, persistence, performance budget
  testing.md                 two-way test checklist + on-device results
THIRD_PARTY_LICENSES.md      MIT notices for vendored code
```

## Roadmap

- **Phase 0 — de-risk (done).** Proved the whole pipeline on the MPC XL with the
  stock pre-signed script. All device-specific risks retired.
- **Phase 1 — adopt into this repo (done).** Vendored the MIT script + signer with
  attribution, added the Gen2 deploy tooling and the docs above.
- **Phase 2 — customise (done).** Edited `apcMiniMk2.lua` and re-signed from the
  user's firmware: the **bottom track buttons default to Clip-Stop**, and a reactive
  **Drum/Note mode guard** (built from captured SysEx — the APC announces mode changes
  on the Control port) snaps the pads back to the clip launcher with no polling or
  flashing. Possible further polish: tune the colour lookup, or soften the selection
  highlight that masks a selected clip's colour. Any `.lua` edit must be re-signed with
  `tools/sign_scripts.py` using a firmware image **you** supply.
- **Phase 3 — deployment polish.** `tools/deploy.sh` + persistence/uninstall docs
  (done); extend as needed.
- **Phase 4 — MPC Live III.** Same MPC OS and scripting API, so the `.lua` and
  signing carry over; confirm the APC's ALSA port names and the `/nvme` path on the
  Live III and adjust the `.ini` match strings if they differ.

## Credits & licence

The controller script and the signing tool are vendored from **Dara Gallagher's**
[`mpc_tools`](https://github.com/daragallagher/mpc_tools) (MIT); the signer's seed
method is from **Eurikon**'s open-mpc plugin manager (MIT). See
[`THIRD_PARTY_LICENSES.md`](THIRD_PARTY_LICENSES.md). The tooling, docs, and
integration work in this repo are their authors'.
