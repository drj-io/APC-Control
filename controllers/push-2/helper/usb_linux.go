package main

// The display is USB interface 0 of the Push 2, a vendor-specific interface with one bulk OUT
// endpoint. It is reached through the kernel's usbfs (/dev/bus/usb/BBB/DDD) directly, so the
// program needs no libusb and no C library.

import (
	"fmt"
	"os"
	"path/filepath"
	"runtime"
	"strconv"
	"strings"
	"syscall"
	"unsafe"
)

const (
	abletonVendor   = "2982"
	push2Product    = "1967"
	displayIface    = 0
	displayEndpoint = 0x01 // bulk OUT

	// ioctl numbers from <linux/usbdevice_fs.h>, for 64-bit Linux.
	usbdevfsBulk             = 0xC0185502 // _IOWR('U', 2, struct usbdevfs_bulktransfer)
	usbdevfsClaimInterface   = 0x8004550F // _IOR('U', 15, unsigned int)
	usbdevfsReleaseInterface = 0x80045510 // _IOR('U', 16, unsigned int)

	transferTimeoutMs = 1000
	// usbfs has historically limited one synchronous bulk transfer to 16384 bytes. It is also a
	// multiple of the 512-byte packet size, so a frame's pixel data never ends a transfer early.
	chunkBytes = 16384
)

type bulkTransfer struct {
	endpoint uint32
	length   uint32
	timeout  uint32
	_        uint32
	data     unsafe.Pointer
}

type display struct {
	file *os.File
	path string
}

// findPush returns the usbfs node of the first Push 2 on the bus.
func findPush() (string, error) {
	devices, _ := filepath.Glob("/sys/bus/usb/devices/*/idVendor")
	for _, vendorFile := range devices {
		dir := filepath.Dir(vendorFile)
		if readTrimmed(vendorFile) != abletonVendor || readTrimmed(filepath.Join(dir, "idProduct")) != push2Product {
			continue
		}
		bus, err1 := strconv.Atoi(readTrimmed(filepath.Join(dir, "busnum")))
		dev, err2 := strconv.Atoi(readTrimmed(filepath.Join(dir, "devnum")))
		if err1 != nil || err2 != nil {
			continue
		}
		return fmt.Sprintf("/dev/bus/usb/%03d/%03d", bus, dev), nil
	}
	return "", fmt.Errorf("no Ableton Push 2 found on USB")
}

func readTrimmed(path string) string {
	b, err := os.ReadFile(path)
	if err != nil {
		return ""
	}
	return strings.TrimSpace(string(b))
}

func openDisplay() (*display, error) {
	path, err := findPush()
	if err != nil {
		return nil, err
	}
	file, err := os.OpenFile(path, os.O_RDWR, 0)
	if err != nil {
		return nil, err
	}
	iface := uint32(displayIface)
	if _, _, errno := syscall.Syscall(syscall.SYS_IOCTL, file.Fd(), usbdevfsClaimInterface, uintptr(unsafe.Pointer(&iface))); errno != 0 {
		file.Close()
		return nil, fmt.Errorf("claiming the display interface of %s: %v", path, errno)
	}
	return &display{file: file, path: path}, nil
}

func (d *display) close() {
	iface := uint32(displayIface)
	syscall.Syscall(syscall.SYS_IOCTL, d.file.Fd(), usbdevfsReleaseInterface, uintptr(unsafe.Pointer(&iface)))
	d.file.Close()
}

// transfer sends buf as one bulk transfer. Only sendFrame may call it.
func (d *display) transfer(buf []byte) error {
	t := bulkTransfer{endpoint: displayEndpoint, length: uint32(len(buf)), timeout: transferTimeoutMs, data: unsafe.Pointer(&buf[0])}
	for {
		n, _, errno := syscall.Syscall(syscall.SYS_IOCTL, d.file.Fd(), usbdevfsBulk, uintptr(unsafe.Pointer(&t)))
		runtime.KeepAlive(buf)
		if errno == syscall.EINTR {
			continue
		}
		if errno != 0 {
			return errno
		}
		if int(n) != len(buf) {
			return fmt.Errorf("short transfer: %d of %d bytes", n, len(buf))
		}
		return nil
	}
}

// sendFrame sends the header and one frame's pixel data: the only two things the display
// interface may be sent.
func (d *display) sendFrame(pixels *[frameBytes]byte) error {
	header := frameHeader
	if err := d.transfer(header[:]); err != nil {
		return fmt.Errorf("frame header: %w", err)
	}
	for at := 0; at < frameBytes; at += chunkBytes {
		if err := d.transfer(pixels[at : at+chunkBytes]); err != nil {
			return fmt.Errorf("pixel data at byte %d: %w", at, err)
		}
	}
	return nil
}
