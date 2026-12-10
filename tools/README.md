# tools

Installing doesn't need anything here: use `install.sh` / `install.bat` in the
project root (see the [main README](../README.md#install)).

## sign_scripts.py

You only need this if you **edit** a controller's `.lua` (or a future MPC OS changes
the checksum seed). The committed `.ini` files are already signed for the committed
`.lua` files on MPC OS 3.10.1.12, so plain installation needs no signing.

The MPC loads a device script only if its `.ini` carries a `checksum=` that matches
the `.lua`. The checksum is `sha256(<lua bytes> + <seed>)`, where the 36-byte seed
is baked, obfuscated, into the MPC program. So any edit to the `.lua` (even a
comment) needs its `.ini` re-signed. Editing `.ini` *fields* (port names, etc.)
does **not** need re-signing — the checksum covers only the `.lua`.

`sign_scripts.py` reads the seed from a **stock MPC OS 3.10.1 Gen2 firmware image
you supply** and writes a signed `.ini` for each device folder. The seed is never
written to disk.

### Requirements

- Python 3.10+ (standard library only).
- `7zz` (the 7-Zip CLI), to read the image's root filesystem. macOS: `brew install
  sevenzip`. Debian/Ubuntu: `apt install 7zip`.
- A legally obtained MPC OS 3.10.1 Gen2 firmware image (`MPC-3.10.1-Gen2-update.img`).
  Use it only with firmware you obtained legally, and only on your own device — it
  decodes a value from Akai's proprietary firmware purely to satisfy the MPC's own
  check on which scripts it will load (interoperability on hardware you own).

### Use

A device folder holds `device.ini` (every field except `checksum=`) and the
`<script>.lua` that its `script=` line names:

```
python3 tools/sign_scripts.py --img MPC-3.10.1-Gen2-update.img controllers/apc-mini-mk2
```

This writes `controllers/apc-mini-mk2/apcMiniMk2.ini` (the template plus
`checksum=`) beside the `.lua`. Then run `./install.sh` to push it. Several folders can
be given at once.

To check instead of sign, add `--check`: it writes nothing and reports whether each
signed `.ini` still matches its `.lua` and `device.ini` (exit status 1 if not). A script
edited after signing is otherwise only noticed when the MPC silently ignores it.
`tests/run.sh` runs this check for you when `MPC_IMG` points at the image.

```
python3 tools/sign_scripts.py --img MPC-3.10.1-Gen2-update.img --check controllers/push-2
```

Keep the firmware image outside the repo (or rely on `.gitignore`, which ignores
`*.img`): it's Akai's copyrighted software and must never be committed or shared.

## mpc_midi.py

For working out a controller's MIDI and trying light messages without editing and
re-signing a script. It sends to, and records from, a controller that is plugged into
the MPC, using the MPC's own `aplaymidi` / `arecordmidi` over ssh. That works while the
MPC software has the controller open. Python 3 standard library only.

```
python3 tools/mpc_midi.py ports   mpc-xl.local                         # what is plugged in
python3 tools/mpc_midi.py send    mpc-xl.local "Push 2 Live" B0 2C 36  # hex bytes, any number of messages
python3 tools/mpc_midi.py capture mpc-xl.local "Push 2 Live" 10        # print what it sends for 10 s
```

The port is `client:port` as `ports` lists it, or part of its name. A light set this way
stays until the script next repaints it.

## Credit (sign_scripts.py)

`sign_scripts.py` is vendored from **Dara Gallagher's** `mpc_tools`
(<https://github.com/daragallagher/mpc_tools>, MIT). The method for locating the
seed in the firmware comes from **Eurikon**'s open-mpc plugin manager
(<https://github.com/Eurikon/plugin-manager-usb-for-open-mpc>, MIT). The seed
itself is decoded from Akai's firmware at runtime; the tool holds only its offset,
XOR key and sha256, not the seed. See `../THIRD_PARTY_LICENSES.md`.
