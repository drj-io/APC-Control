//go:build !linux

package main

// The keyboard needs the MPC's MIDI (seq_linux.go). Elsewhere there is none.
func openMidiPort() (midiPort, error) { return nil, errNoMidi }
