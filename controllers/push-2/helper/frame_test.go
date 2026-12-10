package main

import (
	"image/color"
	"testing"
)

func TestHeaderIsTheDocumentedOne(t *testing.T) {
	want := [16]byte{0xFF, 0xCC, 0xAA, 0x88, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0}
	if frameHeader != want {
		t.Fatalf("frame header % X", frameHeader)
	}
	if frameBytes != 640*512 {
		t.Fatalf("a frame must be 640 buffers of 512 bytes, got %d bytes", frameBytes)
	}
}

func TestColourEncoding(t *testing.T) {
	cases := []struct {
		r, g, b uint8
		want    uint16
	}{
		{255, 0, 0, 0x001F}, // red in the low five bits
		{0, 255, 0, 0x07E0},
		{0, 0, 255, 0xF800}, // blue in the top five
		{255, 255, 255, 0xFFFF},
		{0, 0, 0, 0},
	}
	for _, c := range cases {
		if got := rgb565(c.r, c.g, c.b); got != c.want {
			t.Errorf("rgb565(%d,%d,%d) = %04X, want %04X", c.r, c.g, c.b, got, c.want)
		}
	}
}

func TestEncodeFrame(t *testing.T) {
	img := newCanvas()
	img.SetRGBA(0, 0, color.RGBA{0xA0, 0x44, 0x10, 0xFF}) // 565: r=20 g=17 b=2 -> 0x1234
	img.SetRGBA(1, 0, color.RGBA{0xFF, 0xFF, 0xFF, 0xFF})
	img.SetRGBA(959, 159, color.RGBA{0xFF, 0, 0, 0xFF})
	var out [frameBytes]byte
	encodeFrame(img, &out)

	// First pixel 0x1234: low byte 0x34 ^ E7, high byte 0x12 ^ F3; second pixel FFFF ^ E7 FF.
	want := []byte{0x34 ^ 0xE7, 0x12 ^ 0xF3, 0xFF ^ 0xE7, 0xFF ^ 0xFF}
	for i, w := range want {
		if out[i] != w {
			t.Errorf("byte %d = %02X, want %02X", i, out[i], w)
		}
	}
	// A black pixel is the bare pattern.
	if out[4] != 0xE7 || out[5] != 0xF3 || out[6] != 0xE7 || out[7] != 0xFF {
		t.Errorf("black pixel sent as % X", out[4:8])
	}
	// Last pixel of the last line sits just before that line's 128 filler bytes.
	at := 159*lineBytes + 2*959
	if out[at] != 0x1F^0xE7 || out[at+1] != 0x00^0xFF {
		t.Errorf("last pixel sent as % X", out[at:at+2])
	}
	// Filler is zero before shaping.
	for i := 159*lineBytes + 1920; i < 160*lineBytes; i++ {
		if out[i] != shaping[i%4] {
			t.Fatalf("filler byte %d = %02X", i, out[i])
		}
	}
}
