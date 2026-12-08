# Third-party licenses

This repository vendors third-party code. Their license and copyright notices are
reproduced below as required.

## Dara Gallagher — `mpc_tools`

Source: <https://github.com/daragallagher/mpc_tools>

Vendored files:
- `controllers/apc-mini-mk2/apcMiniMk2.lua` (vendored from `mpc_tools`, then **modified**
  here — Clip-Stop default, a script drum mode, native note-mode routing, direct-mapped
  Device faders, a volume taper, and faders off by default; see the repo README roadmap.
  MIT permits modification. The file is re-signed from the user's own firmware, so its
  `apcMiniMk2.ini` checksum matches the modified bytes.)
- `controllers/apc-mini-mk2/apcMiniMk2.ini` (the signed descriptor, regenerated for the
  modified script)
- `controllers/apc-mini-mk2/device.ini` (derived: the `.ini` fields minus `checksum=`)
- `tools/sign_scripts.py`

```
MIT License

Copyright (c) 2026 Dara Gallagher

Permission is hereby granted, free of charge, to any person obtaining a copy
of this software and associated documentation files (the "Software"), to deal
in the Software without restriction, including without limitation the rights
to use, copy, modify, merge, publish, distribute, sublicense, and/or sell
copies of the Software, and to permit persons to whom the Software is
furnished to do so, subject to the following conditions:

The above copyright notice and this permission notice shall be included in all
copies or substantial portions of the Software.

THE SOFTWARE IS PROVIDED "AS IS", WITHOUT WARRANTY OF ANY KIND, EXPRESS OR
IMPLIED, INCLUDING BUT NOT LIMITED TO THE WARRANTIES OF MERCHANTABILITY,
FITNESS FOR A PARTICULAR PURPOSE AND NONINFRINGEMENT. IN NO EVENT SHALL THE
AUTHORS OR COPYRIGHT HOLDERS BE LIABLE FOR ANY CLAIM, DAMAGES OR OTHER
LIABILITY, WHETHER IN AN ACTION OF CONTRACT, TORT OR OTHERWISE, ARISING FROM,
OUT OF OR IN CONNECTION WITH THE SOFTWARE OR THE USE OR OTHER DEALINGS IN THE
SOFTWARE.
```

### Further credit

`sign_scripts.py`'s method for locating the firmware seed comes from **Eurikon**'s
open-mpc plugin manager
(<https://github.com/Eurikon/plugin-manager-usb-for-open-mpc>, MIT).
