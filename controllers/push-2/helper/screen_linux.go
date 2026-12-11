package main

// The MPC's screen, read from the kernel's display driver (DRM, /dev/dri/card0): which picture
// the screen's plane shows just now, and that picture's memory, mapped read-only. It needs no
// C library. The MPC software stays the display's master: this program asks for nothing but
// the picture, and if it should ever be the one to open the display first, it gives the
// master's place straight back.

import (
	"errors"
	"fmt"
	"syscall"
	"unsafe"
)

const (
	drmCard              = "/dev/dri/card0"
	drmDropMaster        = 0x641f
	drmSetClientCap      = 0x4010640d
	drmGetPlaneResources = 0xc01064b5
	drmGetPlane          = 0xc02064b6
	drmGetFB             = 0xc01c64ad
	drmPrimeHandleToFD   = 0xc00c642d
	drmGemClose          = 0x40086409
	drmCapUniversal      = 2 // list every plane, the screen's own among them
)

func drmIoctl(fd int, request uintptr, arg unsafe.Pointer) error {
	for {
		_, _, errno := syscall.Syscall(syscall.SYS_IOCTL, uintptr(fd), request, uintptr(arg))
		if errno == 0 {
			return nil
		}
		if errno != syscall.EINTR && errno != syscall.EAGAIN {
			return errno
		}
	}
}

// readScreen maps the picture on the screen now. The caller closes it.
func readScreen() (*screen, error) {
	fd, err := syscall.Open(drmCard, syscall.O_RDWR|syscall.O_CLOEXEC, 0)
	if err != nil {
		return nil, fmt.Errorf("%s: %w", drmCard, err)
	}
	defer syscall.Close(fd)
	drmIoctl(fd, drmDropMaster, nil) // refused unless this program was made master: as it should be

	universal := struct{ capability, value uint64 }{drmCapUniversal, 1}
	if err := drmIoctl(fd, drmSetClientCap, unsafe.Pointer(&universal)); err != nil {
		return nil, fmt.Errorf("%s: planes: %w", drmCard, err)
	}
	ids := make([]uint32, 64)
	planes := struct {
		ids   uint64
		count uint32
		_     uint32
	}{uint64(uintptr(unsafe.Pointer(&ids[0]))), uint32(len(ids)), 0}
	if err := drmIoctl(fd, drmGetPlaneResources, unsafe.Pointer(&planes)); err != nil {
		return nil, fmt.Errorf("%s: planes: %w", drmCard, err)
	}
	seen := ""
	for _, id := range ids[:min(int(planes.count), len(ids))] {
		plane := struct {
			plane, crtc, fb, possible, gamma, formatCount uint32
			formats                                       uint64
		}{plane: id}
		if drmIoctl(fd, drmGetPlane, unsafe.Pointer(&plane)) != nil || plane.fb == 0 {
			continue
		}
		fb := struct{ id, width, height, pitch, bpp, depth, handle uint32 }{id: plane.fb}
		if drmIoctl(fd, drmGetFB, unsafe.Pointer(&fb)) != nil {
			continue
		}
		seen += fmt.Sprintf(" %dx%d/%d", fb.width, fb.height, fb.bpp)
		if fb.width != screenHeight || fb.height != screenWidth || fb.bpp != 32 || fb.handle == 0 {
			if fb.handle != 0 {
				closing := struct{ handle, pad uint32 }{fb.handle, 0}
				drmIoctl(fd, drmGemClose, unsafe.Pointer(&closing))
			}
			continue
		}
		prime := struct {
			handle, flags uint32
			fd            int32
		}{fb.handle, syscall.O_CLOEXEC, -1}
		err := drmIoctl(fd, drmPrimeHandleToFD, unsafe.Pointer(&prime))
		closing := struct{ handle, pad uint32 }{fb.handle, 0}
		drmIoctl(fd, drmGemClose, unsafe.Pointer(&closing))
		if err != nil {
			return nil, fmt.Errorf("%s: the screen's picture: %w", drmCard, err)
		}
		mem, err := syscall.Mmap(int(prime.fd), 0, int(fb.pitch*fb.height), syscall.PROT_READ, syscall.MAP_SHARED)
		syscall.Close(int(prime.fd))
		if err != nil {
			return nil, fmt.Errorf("%s: the screen's picture: %w", drmCard, err)
		}
		return &screen{mem: mem, width: int(fb.width), height: int(fb.height), pitch: int(fb.pitch),
			release: func() { syscall.Munmap(mem) }}, nil
	}
	if seen == "" {
		return nil, errors.New(drmCard + ": no plane shows a picture this program may read")
	}
	return nil, fmt.Errorf("%s: no picture of %d x %d (there:%s)", drmCard, screenHeight, screenWidth, seen)
}
