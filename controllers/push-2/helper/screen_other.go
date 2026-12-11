//go:build !linux

package main

import "errors"

// The MPC's screen can only be read on the MPC (screen_linux.go).
func readScreen() (*screen, error) {
	return nil, errors.New("the MPC's screen can only be read on the MPC")
}
