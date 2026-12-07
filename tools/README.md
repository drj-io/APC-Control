# tools

## deploy.sh

Copy the signed controller script to a standalone MPC over SSH.

```
tools/deploy.sh [host]        # host defaults to mpc-xl.local
```

It creates `/nvme/MPC Documents/Devices/APC mini mk2/` on the MPC, copies
`controllers/apc-mini-mk2/apcMiniMk2.ini` and `apcMiniMk2.lua` there, and verifies
the `.lua` hash. It does **not** restart the MPC (that discards unsaved work):
save your project, then restart the MPC app yourself so it loads the script.

The MPC needs its "Developer" SSH on (Menu → Preferences → Enhancements → enable
Enhancements + Developer, then hold **SHIFT + MENU** → Developer; login is `root`,
no password). Turn it off again when you're done — it is root access to anyone on
your network who knows the MPC's address.

## sign_scripts.py

You only need this if you **edit** `apcMiniMk2.lua`. The committed `apcMiniMk2.ini`
is already signed for the stock, unmodified script, so plain deployment needs no
signing.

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
`checksum=`) beside the `.lua`. Then run `tools/deploy.sh` to push it.

### Credit

`sign_scripts.py` is vendored from **Dara Gallagher's** `mpc_tools`
(<https://github.com/daragallagher/mpc_tools>, MIT). The method for locating the
seed in the firmware comes from **Eurikon**'s open-mpc plugin manager
(<https://github.com/Eurikon/plugin-manager-usb-for-open-mpc>, MIT). The seed
itself is decoded from Akai's firmware at runtime; the tool holds only its offset,
XOR key and sha256, not the seed. See `../THIRD_PARTY_LICENSES.md`.
