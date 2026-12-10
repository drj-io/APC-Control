package main

import (
	"image/color"
	"strings"
	"testing"
	"time"
)

// A glitch comes after 7 to 25 seconds, lasts under half a second with a new picture every
// 60 ms, and ends with one clean picture; a theme that doesn't glitch never does.
func TestGlitcher(t *testing.T) {
	g := newGlitcher(1)
	start := time.Now()
	var began, ended []time.Duration
	pictures, was := 0, false
	for at := time.Duration(0); at < 5*time.Minute; at += 25 * time.Millisecond {
		glitching, redraw := g.step(start.Add(at), true)
		if glitching && !was {
			began = append(began, at)
		}
		if !glitching && was {
			ended = append(ended, at)
			if !redraw {
				t.Fatalf("at %v: the clean picture must be drawn when a glitch ends", at)
			}
		}
		if glitching && redraw {
			pictures++
		}
		if !glitching && !was && redraw {
			t.Fatalf("at %v: nothing to redraw between glitches", at)
		}
		was = glitching
	}
	if len(began) < 10 || len(began) > 45 || len(ended) < len(began)-1 {
		t.Fatalf("%d glitches began and %d ended in five minutes", len(began), len(ended))
	}
	for i, e := range ended {
		if d := e - began[i]; d < 100*time.Millisecond || d > 450*time.Millisecond {
			t.Errorf("glitch %d lasted %v", i, d)
		}
		if i > 0 {
			if gap := began[i] - ended[i-1]; gap < 7*time.Second || gap > 25*time.Second+25*time.Millisecond {
				t.Errorf("glitch %d came %v after the one before", i, gap)
			}
		}
	}
	if pictures < 2*len(ended) || pictures > 8*len(began) {
		t.Errorf("%d glitched pictures for %d glitches", pictures, len(began))
	}

	off := newGlitcher(1)
	for at := time.Duration(0); at < time.Minute; at += 25 * time.Millisecond {
		if glitching, redraw := off.step(start.Add(at), false); glitching || redraw {
			t.Fatal("a theme that doesn't glitch must be left alone")
		}
	}
	// Leaving the theme in the middle of a glitch: one clean picture.
	for at := time.Duration(0); ; at += 25 * time.Millisecond {
		if glitching, _ := off.step(start.Add(at), true); glitching {
			if glitching, redraw := off.step(start.Add(at), false); glitching || !redraw {
				t.Error("changing theme during a glitch should redraw the clean picture")
			}
			break
		}
	}
}

func TestGlitch(t *testing.T) {
	var which []string
	for _, th := range themes {
		if !th.Glitch {
			if th.Split || th.Backwards {
				t.Errorf("%s: Split and Backwards are kinds of glitch", th.ID)
			}
			continue
		}
		which = append(which, th.ID)
		clean := render(load(t, "volume.json"), th)
		for seed := int64(1); seed <= 40; seed++ {
			img := render(load(t, "volume.json"), th)
			glitch(img, newGlitcher(seed).rng, th)
			if img.Bounds() != clean.Bounds() {
				t.Fatal("a glitch must not change the picture's size")
			}
			n := differ(img, clean, img.Bounds())
			if n < 50 { // (a picture that slips down changes nearly every pixel, with its scanlines)
				t.Errorf("%s: glitch %d changed %d pixels", th.ID, seed, n)
			}
			for i := 3; i < len(img.Pix); i += 4 {
				if img.Pix[i] != 255 {
					t.Fatalf("%s: glitch %d left a pixel that isn't opaque", th.ID, seed)
				}
			}
		}
	}
	if got := strings.Join(which, " "); got != "terminal darknet redroom" {
		t.Errorf("the terminal, darknet and redroom themes should glitch, got %q", got)
	}
	// Backwards: the picture is its own mirror image, however the light flickers.
	red := themeByID("redroom")
	img := render(load(t, "volume.json"), red)
	lit := func(c color.RGBA) bool { return int(c.R)+int(c.G)+int(c.B) > 500 }
	clean := render(load(t, "volume.json"), red)
	glitch(img, newGlitcher(3).rng, red)
	same := 0
	for x := 0; x < displayWidth; x++ {
		if lit(clean.RGBAAt(x, 60)) == lit(img.RGBAAt(displayWidth-1-x, 60)) {
			same++
		}
	}
	if same < displayWidth*9/10 {
		t.Errorf("redroom's glitch should mirror the picture; %d of %d pixels of a row agree", same, displayWidth)
	}
}
