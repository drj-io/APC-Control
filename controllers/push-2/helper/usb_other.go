//go:build !linux

package main

import "errors"

// The helper only runs on the MPC (Linux). This stand-in lets the rest build and be tested
// elsewhere.
type display struct{ path string }

func openDisplay() (*display, error) {
	return nil, errors.New("the display helper runs on the MPC only")
}
func (d *display) close() {}
func (d *display) sendFrame(pixels *[frameBytes]byte) error {
	return errors.New("the display helper runs on the MPC only")
}
