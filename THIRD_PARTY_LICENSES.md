# Third-party licenses

This repository vendors third-party code, and holds a built program
(`controllers/push-2/push2-helper`) that contains third-party code. Their license and
copyright notices are reproduced below as required.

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

## The Go Authors — `golang.org/x/image`, `golang.org/x/text`, and Go's standard library

Sources: <https://pkg.go.dev/golang.org/x/image> (v0.49.0),
<https://pkg.go.dev/golang.org/x/text> (v0.45.0), <https://go.dev> (Go 1.27.4)

Not vendored as source. They are compiled into the Push 2's display helper, which this
repository holds as a built file:
- `controllers/push-2/push2-helper` (built from `controllers/push-2/helper/` by its
  `build.sh`; `go version -m` on the file lists what is in it)

`golang.org/x/image` draws the display's text, and uses `golang.org/x/text`. Go's
standard library and runtime are part of every Go program. All three are under the same
licence:

```
Copyright 2009 The Go Authors.

Redistribution and use in source and binary forms, with or without
modification, are permitted provided that the following conditions are
met:

   * Redistributions of source code must retain the above copyright
notice, this list of conditions and the following disclaimer.
   * Redistributions in binary form must reproduce the above
copyright notice, this list of conditions and the following disclaimer
in the documentation and/or other materials provided with the
distribution.
   * Neither the name of Google LLC nor the names of its
contributors may be used to endorse or promote products derived from
this software without specific prior written permission.

THIS SOFTWARE IS PROVIDED BY THE COPYRIGHT HOLDERS AND CONTRIBUTORS
"AS IS" AND ANY EXPRESS OR IMPLIED WARRANTIES, INCLUDING, BUT NOT
LIMITED TO, THE IMPLIED WARRANTIES OF MERCHANTABILITY AND FITNESS FOR
A PARTICULAR PURPOSE ARE DISCLAIMED. IN NO EVENT SHALL THE COPYRIGHT
OWNER OR CONTRIBUTORS BE LIABLE FOR ANY DIRECT, INDIRECT, INCIDENTAL,
SPECIAL, EXEMPLARY, OR CONSEQUENTIAL DAMAGES (INCLUDING, BUT NOT
LIMITED TO, PROCUREMENT OF SUBSTITUTE GOODS OR SERVICES; LOSS OF USE,
DATA, OR PROFITS; OR BUSINESS INTERRUPTION) HOWEVER CAUSED AND ON ANY
THEORY OF LIABILITY, WHETHER IN CONTRACT, STRICT LIABILITY, OR TORT
(INCLUDING NEGLIGENCE OR OTHERWISE) ARISING IN ANY WAY OUT OF THE USE
OF THIS SOFTWARE, EVEN IF ADVISED OF THE POSSIBILITY OF SUCH DAMAGE.
```

## Fonts in the Push 2's display helper

The fonts in `controllers/push-2/helper/fonts/` are built into the same program. Each is
under the SIL Open Font License 1.1, and its licence text is the file beside it. The
list, with where each came from, is in
[`controllers/push-2/helper/fonts/README.md`](controllers/push-2/helper/fonts/README.md).
