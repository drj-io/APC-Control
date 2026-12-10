#!/usr/bin/env python3
"""Talk MIDI to a controller that is plugged into the MPC, from this computer.

For working out a controller's protocol and trying LED messages without editing (and
re-signing) a device script. It runs the MPC's own aplaymidi / arecordmidi over ssh, through
the ALSA sequencer, which works while the MPC software has the device open.

    python3 tools/mpc_midi.py ports   mpc-xl.local
    python3 tools/mpc_midi.py send    mpc-xl.local "Push 2 Live" B0 2C 7F
    python3 tools/mpc_midi.py send    mpc-xl.local 24:0 "F0 00 21 1D 01 01 05 F7" "90 24 7E"
    python3 tools/mpc_midi.py capture mpc-xl.local "Push 2 Live" 10

PORT is client:port as `ports` lists it (e.g. 24:0), or part of its "client name + port name".
send:    hex bytes, any number of messages (note, CC, sysex ...), sent in order.
capture: records what the controller sends for SECONDS, then prints each message. A message
         the MPC maps to a device script is still seen here.

Needs ssh/scp and Developer SSH on the MPC (see the main README). Standard library only.
"""
from __future__ import annotations

import struct
import subprocess
import sys

SSH = ["ssh", "-o", "ConnectTimeout=10"]
REMOTE_FILE = "/tmp/mpc-midi-tool.mid"
# Data bytes that follow each channel-message status nibble.
DATA_BYTES = {0x8: 2, 0x9: 2, 0xA: 2, 0xB: 2, 0xC: 1, 0xD: 1, 0xE: 2}
NAMES = {0x8: "note off", 0x9: "note on", 0xA: "poly pressure", 0xB: "CC", 0xC: "program",
         0xD: "channel pressure", 0xE: "pitch bend"}


def ssh(host: str, command: str, **kwargs) -> subprocess.CompletedProcess:
    return subprocess.run(SSH + [f"root@{host}", command], capture_output=True, **kwargs)


def list_ports(host: str) -> list[tuple[str, str]]:
    """[(client:port, "client name port name")] from aplaymidi -l."""
    got = ssh(host, "aplaymidi -l")
    if got.returncode != 0:
        sys.exit(f"couldn't list MIDI ports on {host}: {got.stderr.decode().strip()}")
    ports = []
    for line in got.stdout.decode().splitlines()[1:]:
        if len(line) > 42 and ":" in line[:8]:
            ports.append((line[:8].strip(), " ".join((line[9:42].strip(), line[42:].strip()))))
    return ports


def find_port(host: str, wanted: str) -> str:
    ports = list_ports(host)
    for address, _ in ports:
        if address == wanted:
            return address
    matches = [address for address, name in ports if wanted.lower() in name.lower()]
    if len(matches) != 1:
        listing = "\n".join(f"  {a:8} {n}" for a, n in ports)
        sys.exit(f"'{wanted}' matches {len(matches)} ports; the MPC has:\n{listing}")
    return matches[0]


def vlq(n: int) -> bytes:
    out = [n & 0x7F]
    n >>= 7
    while n:
        out.insert(0, (n & 0x7F) | 0x80)
        n >>= 7
    return bytes(out)


def split_messages(data: bytes) -> list[bytes]:
    """Split raw MIDI bytes into messages. Exits on anything that isn't a whole message."""
    messages, i = [], 0
    while i < len(data):
        status = data[i]
        if status == 0xF0:
            end = data.find(b"\xF7", i)
            if end == -1:
                sys.exit("sysex without its closing F7")
            messages.append(data[i:end + 1])
            i = end + 1
        elif status >> 4 in DATA_BYTES:
            n = 1 + DATA_BYTES[status >> 4]
            if i + n > len(data) or any(b > 0x7F for b in data[i + 1:i + n]):
                sys.exit(f"incomplete message at byte {i}: {data[i:i + n].hex(' ')}")
            messages.append(data[i:i + n])
            i += n
        else:
            sys.exit(f"byte {i} ({status:02X}) doesn't start a message")
    return messages


def midi_file(messages: list[bytes]) -> bytes:
    """A one-track MIDI file that plays the messages 20 ms apart."""
    track = b""
    for message in messages:
        track += vlq(4)   # 4 ticks at 96 ticks per beat, 120 bpm = about 20 ms
        if message[0] == 0xF0:
            track += b"\xF0" + vlq(len(message) - 1) + message[1:]
        else:
            track += message
    track += vlq(4) + b"\xFF\x2F\x00"
    return b"MThd" + struct.pack(">IHHH", 6, 0, 1, 96) + b"MTrk" + struct.pack(">I", len(track)) + track


def send(host: str, port: str, hex_words: list[str]) -> None:
    try:
        data = bytes.fromhex(" ".join(hex_words))
    except ValueError as e:
        sys.exit(f"not hex bytes: {e}")
    messages = split_messages(data)
    address = find_port(host, port)
    put = subprocess.run(SSH + [f"root@{host}", f"cat > {REMOTE_FILE}"], input=midi_file(messages), capture_output=True)
    if put.returncode != 0:
        sys.exit(f"couldn't copy to the MPC: {put.stderr.decode().strip()}")
    got = ssh(host, f"aplaymidi -p {address} {REMOTE_FILE}; s=$?; rm -f {REMOTE_FILE}; exit $s")
    if got.returncode != 0:
        sys.exit(f"aplaymidi failed: {got.stderr.decode().strip()}")
    print(f"sent {len(messages)} message(s) to {address}")


def describe(message: bytes) -> str:
    kind = message[0] >> 4
    if message[0] == 0xF0:
        return "sysex"
    text = f"{NAMES.get(kind, '?')} ch{(message[0] & 0x0F) + 1}"
    if kind == 0xE:
        return f"{text} {(message[2] << 7 | message[1]) - 8192:+d}"
    return text + " " + " ".join(str(b) for b in message[1:])


def read_midi_file(data: bytes) -> list[tuple[float, bytes]]:
    """[(seconds, message)] from a MIDI file as arecordmidi writes it."""
    if data[:4] != b"MThd":
        sys.exit("the MPC didn't return a MIDI file")
    division = struct.unpack(">H", data[12:14])[0]
    events, pos = [], 14
    seconds_per_tick = 0.5 / division      # 120 bpm until a tempo event says otherwise
    while pos < len(data):
        length = struct.unpack(">I", data[pos + 4:pos + 8])[0]
        chunk, pos = data[pos + 8:pos + 8 + length], pos + 8 + length
        i, now, running = 0, 0.0, 0
        while i < len(chunk):
            delta = 0
            while True:
                delta = (delta << 7) | (chunk[i] & 0x7F)
                i += 1
                if not chunk[i - 1] & 0x80:
                    break
            now += delta * seconds_per_tick
            status = chunk[i]
            if status == 0xFF:                                   # meta event
                kind, n, i = chunk[i + 1], chunk[i + 2], i + 3   # lengths here are always short
                if kind == 0x51:
                    seconds_per_tick = int.from_bytes(chunk[i:i + n], "big") / 1e6 / division
                i += n
            elif status in (0xF0, 0xF7):                         # sysex: length, then the data
                n, i = 0, i + 1
                while True:
                    n = (n << 7) | (chunk[i] & 0x7F)
                    i += 1
                    if not chunk[i - 1] & 0x80:
                        break
                events.append((now, bytes([0xF0]) + chunk[i:i + n]))
                i += n
            else:
                if status & 0x80:
                    running, i = status, i + 1
                n = DATA_BYTES[running >> 4]
                events.append((now, bytes([running]) + chunk[i:i + n]))
                i += n
    return events


def capture(host: str, port: str, seconds: float) -> None:
    address = find_port(host, port)
    print(f"recording {address} for {seconds:g} s - use the controller now ...", flush=True)
    got = ssh(host, f"arecordmidi -p {address} {REMOTE_FILE} & pid=$!; sleep {seconds:g}; kill -INT $pid; wait $pid; "
                    f"cat {REMOTE_FILE}; rm -f {REMOTE_FILE}")
    if got.returncode != 0 or not got.stdout:
        sys.exit(f"capture failed: {got.stderr.decode().strip()}")
    events = read_midi_file(got.stdout)
    for when, message in events:
        print(f"{when:8.3f}  {message.hex(' ').upper():<30} {describe(message)}")
    print(f"{len(events)} message(s)")


def main() -> None:
    args = sys.argv[1:]
    if len(args) == 2 and args[0] == "ports":
        for address, name in list_ports(args[1]):
            print(f"{address:8} {name}")
    elif len(args) >= 4 and args[0] == "send":
        send(args[1], args[2], args[3:])
    elif len(args) == 4 and args[0] == "capture":
        capture(args[1], args[2], float(args[3]))
    else:
        sys.exit(__doc__.strip())


if __name__ == "__main__":
    main()
