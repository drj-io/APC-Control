package main

// The keyboard's MIDI port: a client of the kernel's MIDI sequencer (ALSA, /dev/snd/seq), which
// is where the MPC software finds its MIDI devices. It needs no C library.
//
// The client is called "Push 2" and has two ports:
//   Keys   readable. The MPC software lists every readable port as a MIDI input and connects to
//          it by itself; it calls this one "Push 2 Keys". The notes go out here.
//   (in)   hidden from other programs. It is connected to the Push's own port, the one the MPC
//          software also reads: the sequencer hands a port's messages to everyone connected.
//
// Only notes are asked for, so pressure and the Push's other traffic never
// wake this program.

import (
	"errors"
	"fmt"
	"strings"
	"syscall"
	"unsafe"
)

const (
	seqDevice     = "/dev/snd/seq"
	seqClientName = "Push 2"
	seqPortName   = "Keys"
	// The Push's port, as the kernel names it: the one the script's .ini names too.
	seqPushClient, seqPushPort = "Push 2", "Live Port"

	seqEventSize = 28 // struct snd_seq_event

	seqNoteOn, seqNoteOff = 6, 7 // event types

	seqCapRead, seqCapWrite, seqCapSubsRead, seqCapNoExport = 1 << 0, 1 << 1, 1 << 5, 1 << 7
	seqTypeMidiGeneric, seqTypeApplication                  = 1 << 1, 1 << 20

	seqQueueDirect      = 253 // no queue: deliver now
	seqSubscribers      = 254 // to whoever is connected to the port
	seqUnknown          = 253
	seqFilterUseEvent   = 1 << 31
	seqLengthMask       = 3 << 2 // in an event's flags
	seqLengthVariable   = 1 << 2 // the event is followed by data (sysex)
	seqIoctlClientID    = 0x80045301
	seqIoctlGetClient   = 0xc0bc5310
	seqIoctlSetClient   = 0x40bc5311
	seqIoctlCreatePort  = 0xc0a85320
	seqIoctlSubscribe   = 0x40505330
	seqIoctlNextClient  = 0xc0bc5351
	seqIoctlNextPort    = 0xc0a85352
	seqClientInfoSize   = 188
	seqPortInfoSize     = 168
	seqSubscriptionSize = 80
)

// struct snd_seq_client_info
type seqClientInfo struct {
	Client      int32
	Type        int32
	Name        [64]byte
	Filter      uint32
	Multicast   [8]byte
	EventFilter [32]byte
	NumPorts    int32
	EventLost   int32
	Card        int32
	Pid         int32
	MidiVersion uint32
	GroupFilter uint32
	_           [48]byte
}

// struct snd_seq_port_info
type seqPortInfo struct {
	Client, Port byte
	Name         [64]byte
	_            [2]byte
	Capability   uint32
	Type         uint32
	MidiChannels int32
	MidiVoices   int32
	SynthVoices  int32
	ReadUse      int32
	WriteUse     int32
	Kernel       uintptr
	Flags        uint32
	TimeQueue    byte
	_            [59]byte
}

// struct snd_seq_port_subscribe
type seqSubscription struct {
	SenderClient, SenderPort byte
	DestClient, DestPort     byte
	Voices                   uint32
	Flags                    uint32
	Queue                    byte
	_                        [3 + 64]byte
}

type sequencer struct {
	fd      int
	client  byte
	out, in byte
	buf     [seqEventSize * 256]byte
}

func seqIoctl(fd int, request uintptr, arg unsafe.Pointer) error {
	for {
		_, _, errno := syscall.Syscall(syscall.SYS_IOCTL, uintptr(fd), request, uintptr(arg))
		if errno == 0 {
			return nil
		}
		if errno != syscall.EINTR {
			return errno
		}
	}
}

func seqName(b []byte) string {
	if i := strings.IndexByte(string(b), 0); i >= 0 {
		b = b[:i]
	}
	return string(b)
}

func openMidiPort() (midiPort, error) {
	if unsafe.Sizeof(seqClientInfo{}) != seqClientInfoSize || unsafe.Sizeof(seqPortInfo{}) != seqPortInfoSize ||
		unsafe.Sizeof(seqSubscription{}) != seqSubscriptionSize {
		return nil, errNoMidi // built for a processor this was not written for
	}
	fd, err := syscall.Open(seqDevice, syscall.O_RDWR|syscall.O_CLOEXEC, 0)
	if err != nil {
		return nil, fmt.Errorf("%s: %w", seqDevice, err)
	}
	s := &sequencer{fd: fd}
	fail := func(what string, err error) (midiPort, error) {
		syscall.Close(fd)
		return nil, fmt.Errorf("%s: %s: %w", seqDevice, what, err)
	}
	var id int32
	if err := seqIoctl(fd, seqIoctlClientID, unsafe.Pointer(&id)); err != nil {
		return fail("client id", err)
	}
	s.client = byte(id)
	var me seqClientInfo
	me.Client = id
	if err := seqIoctl(fd, seqIoctlGetClient, unsafe.Pointer(&me)); err != nil {
		return fail("client info", err)
	}
	me.Name = [64]byte{}
	copy(me.Name[:], seqClientName)
	me.Filter |= seqFilterUseEvent
	me.EventFilter = [32]byte{}
	for _, kind := range []int{seqNoteOn, seqNoteOff} {
		me.EventFilter[kind/8] |= 1 << (kind % 8)
	}
	if err := seqIoctl(fd, seqIoctlSetClient, unsafe.Pointer(&me)); err != nil {
		return fail("naming the client", err)
	}
	port := func(name string, capability uint32) (byte, error) {
		var p seqPortInfo
		p.Client = s.client
		copy(p.Name[:], name)
		p.Capability = capability
		p.Type = seqTypeMidiGeneric | seqTypeApplication
		p.MidiChannels = 16
		err := seqIoctl(fd, seqIoctlCreatePort, unsafe.Pointer(&p))
		return p.Port, err
	}
	if s.out, err = port(seqPortName, seqCapRead|seqCapSubsRead); err != nil {
		return fail("making the port", err)
	}
	if s.in, err = port("From the Push", seqCapWrite|seqCapNoExport); err != nil {
		return fail("making the port for the Push", err)
	}
	return s, nil
}

func (s *sequencer) close() { syscall.Close(s.fd) }

// listen connects the hidden port to the Push's port, if there is a Push. Being connected
// already is fine: the connection ends by itself when the Push is unplugged.
func (s *sequencer) listen() (bool, error) {
	var c seqClientInfo
	c.Client = -1
	for seqIoctl(s.fd, seqIoctlNextClient, unsafe.Pointer(&c)) == nil {
		if byte(c.Client) == s.client || !strings.Contains(seqName(c.Name[:]), seqPushClient) {
			continue
		}
		var p seqPortInfo
		p.Client, p.Port = byte(c.Client), 255 // the search starts one port on
		for seqIoctl(s.fd, seqIoctlNextPort, unsafe.Pointer(&p)) == nil {
			if !strings.Contains(seqName(p.Name[:]), seqPushPort) || p.Capability&seqCapSubsRead == 0 {
				continue
			}
			sub := seqSubscription{SenderClient: p.Client, SenderPort: p.Port, DestClient: s.client, DestPort: s.in}
			err := seqIoctl(s.fd, seqIoctlSubscribe, unsafe.Pointer(&sub))
			if err != nil && !errors.Is(err, syscall.EBUSY) {
				return false, err
			}
			return true, nil
		}
	}
	return false, nil
}

// hurry puts the calling thread in the lowest real-time class: ahead of all ordinary work on the
// MPC, behind everything the MPC software runs in real time itself.
func (s *sequencer) hurry() error {
	const schedFIFO = 1
	priority := int32(1)
	_, _, errno := syscall.Syscall(syscall.SYS_SCHED_SETSCHEDULER, 0, schedFIFO, uintptr(unsafe.Pointer(&priority)))
	if errno != 0 {
		return errno
	}
	return nil
}

// read waits for the Push's next messages. It always sleeps or fails: a caller's loop can't
// spin on it.
func (s *sequencer) read() ([]midiMsg, error) {
	var n int
	for lost := 0; ; {
		var err error
		if n, err = syscall.Read(s.fd, s.buf[:]); err == nil {
			break
		} else if err == syscall.ENOSPC && lost < 100 { // messages were lost; carry on
			lost++
		} else if err != syscall.EINTR {
			return nil, err
		}
	}
	if n < seqEventSize {
		return nil, fmt.Errorf("%s: read %d bytes, less than one message", seqDevice, n)
	}
	var msgs []midiMsg
	for i := 0; i+seqEventSize <= n; i += seqEventSize {
		ev := s.buf[i : i+seqEventSize]
		if ev[1]&seqLengthMask == seqLengthVariable {
			// Its data follows, filled up to whole events.
			length := int(uint32(ev[16]) | uint32(ev[17])<<8 | uint32(ev[18])<<16 | uint32(ev[19])<<24)
			i += (length + seqEventSize - 1) / seqEventSize * seqEventSize
			continue
		}
		if ev[15] != s.in {
			continue
		}
		switch ev[0] {
		case seqNoteOn: // channel, note, velocity
			msgs = append(msgs, midiMsg{kind: noteOn, channel: ev[16], number: ev[17], value: ev[18]})
		case seqNoteOff:
			msgs = append(msgs, midiMsg{kind: noteOff, channel: ev[16], number: ev[17]})
		}
	}
	return msgs, nil
}

// send plays a note on the Keys port, now, to whoever is connected to it.
func (s *sequencer) send(m midiMsg) error {
	var ev [seqEventSize]byte
	switch m.kind {
	case noteOn:
		ev[0] = seqNoteOn
	case noteOff:
		ev[0] = seqNoteOff
	default:
		return nil
	}
	ev[3] = seqQueueDirect
	ev[12], ev[13] = s.client, s.out
	ev[14], ev[15] = seqSubscribers, seqUnknown
	ev[16], ev[17], ev[18] = m.channel, m.number, m.value
	for {
		_, err := syscall.Write(s.fd, ev[:])
		if err != syscall.EINTR {
			return err
		}
	}
}
