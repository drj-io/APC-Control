package main

import "image"

// The Push 2 display, as Ableton's "MIDI and Display Interface Manual" (rev. 1.1) describes it.
//
// A frame is a fixed 16-byte header sent as its own USB transfer, then 160 lines of 2048 bytes:
// 960 pixels of 16 bits (low byte first; red in bits 0-4, green in 5-10, blue in 11-15) and 128
// filler bytes. Every line is XORed with the repeating bytes E7 F3 E7 FF before it is sent.
//
// The manual warns that any other header or message size is reserved (diagnostics, firmware
// flashing) and can leave the Push unusable. Nothing in this program may send anything to the
// display interface except frameHeader and a whole frame's pixel data.
//
// The picture is only visible with the display's backlight on, which is a MIDI command
// (sysex 08) and so the controller script's job, not this program's.

const (
	displayWidth  = 960
	displayHeight = 160
	lineBytes     = 2048
	frameBytes    = displayHeight * lineBytes // 327,680
)

var frameHeader = [16]byte{0xFF, 0xCC, 0xAA, 0x88}

var shaping = [4]byte{0xE7, 0xF3, 0xE7, 0xFF}

// rgb565 gives the Push's 16-bit value for an 8-bit-per-channel colour.
func rgb565(r, g, b uint8) uint16 {
	return uint16(b>>3)<<11 | uint16(g>>2)<<5 | uint16(r>>3)
}

func newCanvas() *image.RGBA {
	return image.NewRGBA(image.Rect(0, 0, displayWidth, displayHeight))
}

// encodeFrame writes a 960x160 picture into out as the pixel data of one frame, ready to send.
func encodeFrame(img *image.RGBA, out *[frameBytes]byte) {
	for y := 0; y < displayHeight; y++ {
		line := out[y*lineBytes : (y+1)*lineBytes]
		row := img.Pix[y*img.Stride : y*img.Stride+4*displayWidth]
		for x := 0; x < displayWidth; x++ {
			v := rgb565(row[4*x], row[4*x+1], row[4*x+2])
			line[2*x] = byte(v)
			line[2*x+1] = byte(v >> 8)
		}
		for i := 2 * displayWidth; i < lineBytes; i++ {
			line[i] = 0
		}
		for i := range line {
			line[i] ^= shaping[i%4]
		}
	}
}
