package main

// The picture of some themes (Theme.Glitch) glitches for a moment every so often, as a worn
// monitor does.

import (
	"image"
	"math/rand"
	"time"
)

const (
	glitchGapMin, glitchGapMax   = 7 * time.Second, 25 * time.Second              // between glitches
	glitchLastMin, glitchLastMax = 120 * time.Millisecond, 420 * time.Millisecond // how long one lasts
	glitchFrame                  = 60 * time.Millisecond                          // each of its pictures
)

// glitcher decides when the picture glitches.
type glitcher struct {
	rng   *rand.Rand
	next  time.Time // when the next glitch starts
	until time.Time // during one: when it ends
	drawn time.Time // during one: when its last picture was drawn
}

func newGlitcher(seed int64) *glitcher { return &glitcher{rng: rand.New(rand.NewSource(seed))} }

func (g *glitcher) between(low, high time.Duration) time.Duration {
	return low + time.Duration(g.rng.Int63n(int64(high-low)))
}

// step is called on every round of the helper's loop; on says whether the theme glitches.
// glitching: the picture is to be drawn glitched now. redraw: it is time for a new picture,
// the next glitched one or, when a glitch has just ended, the clean one.
func (g *glitcher) step(now time.Time, on bool) (glitching, redraw bool) {
	if !on {
		was := !g.until.IsZero()
		g.next, g.until = time.Time{}, time.Time{}
		return false, was
	}
	if g.next.IsZero() {
		g.next = now.Add(g.between(glitchGapMin, glitchGapMax))
	}
	if g.until.IsZero() {
		if now.Before(g.next) {
			return false, false
		}
		g.until = now.Add(g.between(glitchLastMin, glitchLastMax))
		g.drawn = time.Time{}
	}
	if !now.Before(g.until) {
		g.until = time.Time{}
		g.next = now.Add(g.between(glitchGapMin, glitchGapMax))
		return false, true
	}
	if now.Sub(g.drawn) >= glitchFrame {
		g.drawn = now
		return true, true
	}
	return true, false
}

// glitch spoils a picture: a few bands of it slip sideways, one of them leaving a ghost, a line
// or two of noise in the theme's accent colour, and now and then the whole picture a line or
// two down. In a theme with Split the colours come apart first: red slips one way and blue the
// other, in a band or over the whole picture. A theme with Backwards has a glitch of its own.
func glitch(img *image.RGBA, rng *rand.Rand, t *Theme) {
	b := img.Bounds()
	w, h := b.Dx(), b.Dy()
	row := func(y int) []byte { return img.Pix[y*img.Stride : y*img.Stride+4*w] }
	line := make([]byte, 4*w)

	if t.Backwards { // another kind of glitch: the picture left to right, the light unsteady
		gain := 0.5 + rng.Float64()
		for y := 0; y < h; y++ {
			r := row(y)
			copy(line, r)
			for x := 0; x < w; x++ {
				from := line[4*(w-1-x):]
				for i := 0; i < 3; i++ {
					r[4*x+i] = uint8(min(255, float64(from[i])*gain))
				}
			}
		}
		return
	}

	if t.Split {
		top, height := 0, h
		if rng.Intn(3) > 0 {
			top, height = rng.Intn(h), 10+rng.Intn(70)
		}
		by := 2 + rng.Intn(6)
		for y := top; y < top+height && y < h; y++ {
			r := row(y)
			copy(line, r)
			for x := 0; x < w; x++ {
				r[4*x], r[4*x+2] = 0, 0
				if x+by < w {
					r[4*x] = line[4*(x+by)]
				}
				if x >= by {
					r[4*x+2] = line[4*(x-by)+2]
				}
			}
		}
	}

	if rng.Intn(3) == 0 { // the whole picture slips down
		by := 1 + rng.Intn(3)
		for y := h - 1; y >= by; y-- {
			copy(row(y), row(y-by))
		}
	}
	for n := 2 + rng.Intn(4); n > 0; n-- { // bands slip sideways
		top, height := rng.Intn(h), 2+rng.Intn(22)
		shift := (6 + rng.Intn(70)) * (1 - 2*rng.Intn(2))
		ghost := rng.Intn(3) == 0
		for y := top; y < top+height && y < h; y++ {
			r := row(y)
			copy(line, r)
			for x := 0; x < w; x++ {
				from := x - shift
				px := r[4*x : 4*x+4]
				if from < 0 || from >= w {
					px[0], px[1], px[2] = 0, 0, 0
					continue
				}
				src := line[4*from : 4*from+4]
				if ghost { // the band where it was, dimmed, under where it went
					px[0], px[1], px[2] = max(src[0], px[0]/3), max(src[1], px[1]/3), max(src[2], px[2]/3)
				} else {
					copy(px, src)
				}
			}
		}
	}
	for n := 1 + rng.Intn(2); n > 0; n-- { // a line of noise
		r := row(rng.Intn(h))
		for x := rng.Intn(w / 2); x < w; x++ {
			if rng.Intn(3) > 0 {
				v := 60 + rng.Intn(196)
				r[4*x], r[4*x+1], r[4*x+2] = uint8(int(t.Accent.R)*v/255), uint8(int(t.Accent.G)*v/255), uint8(int(t.Accent.B)*v/255)
			}
			if rng.Intn(40) == 0 {
				x += rng.Intn(120)
			}
		}
	}
}
