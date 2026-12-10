package main

// Motifs: the textures and recurring shapes that make some themes what they are. A theme asks
// for them by name (theme.go); where they go is still the same in every theme.

import (
	"fmt"
	"image"
	"image/color"
	"math"
	"math/rand"

	"golang.org/x/image/vector"
)

// noise is a fixed number from 0 to 1 for a place: the same each time, so that a texture stays
// still from one picture to the next.
func noise(a, b, c int) float64 {
	n := uint32(a)*0x9E3779B1 ^ uint32(b)*0x85EBCA77 ^ uint32(c)*0xC2B2AE3D
	n ^= n >> 15
	n *= 0x2C1B3C6D
	n ^= n >> 12
	n *= 0x297A2D39
	n ^= n >> 15
	return float64(n&0xFFFFFF) / float64(0x1000000)
}

// grain roughens a picture, as film or a photocopy does: each pixel a little lighter or darker,
// by up to `amount` levels.
func grain(img *image.RGBA, amount float64) {
	b := img.Bounds()
	for y := 0; y < b.Dy(); y++ {
		row := img.Pix[y*img.Stride : y*img.Stride+4*b.Dx()]
		for x := 0; x < b.Dx(); x++ {
			d := (noise(x, y, 7)*2 - 1) * amount
			for i := 0; i < 3; i++ {
				row[4*x+i] = uint8(math.Max(0, math.Min(255, float64(row[4*x+i])+d)))
			}
		}
	}
}

// stroke draws a straight line `width` thick.
func stroke(img *image.RGBA, x0, y0, x1, y1, width float64, c color.Color) {
	dx, dy := x1-x0, y1-y0
	l := math.Hypot(dx, dy)
	if l == 0 {
		return
	}
	nx, ny := -dy/l*width/2, dx/l*width/2
	shape(img, math.Min(x0, x1)-width, math.Min(y0, y1)-width, math.Max(x0, x1)+width, math.Max(y0, y1)+width,
		image.NewUniform(c), func(z *vector.Rasterizer, ox, oy float32) {
			z.MoveTo(float32(x0+nx)+ox, float32(y0+ny)+oy)
			z.LineTo(float32(x1+nx)+ox, float32(y1+ny)+oy)
			z.LineTo(float32(x1-nx)+ox, float32(y1-ny)+oy)
			z.LineTo(float32(x0-nx)+ox, float32(y0-ny)+oy)
			z.ClosePath()
		})
}

// polar is the point at a distance and an angle (degrees, clockwise from three o'clock) from a
// centre.
func polar(cx, cy, r, deg float64) (float64, float64) {
	rad := deg * math.Pi / 180
	return cx + r*math.Cos(rad), cy + r*math.Sin(rad)
}

// stars scatters a night sky over the picture, some stars in a second colour, with the rim of
// a ringed world low on the right.
func stars(img *image.RGBA, white, gold color.RGBA) {
	rng := rand.New(rand.NewSource(7))
	arc(img, 905, 262, 176, 1.2, 180, 360, faded(gold, 0.4))
	arc(img, 905, 262, 204, 1, 180, 360, faded(gold, 0.2))
	for i := 0; i < 170; i++ {
		x, y := rng.Float64()*displayWidth, rng.Float64()*displayHeight
		c, bright := white, 0.15+0.45*rng.Float64()
		if i%6 == 0 {
			c = gold
		}
		if i%11 == 0 {
			disc(img, x, y, 1.2, faded(c, bright+0.25))
		} else {
			fill(img, int(x), int(y), int(x)+1, int(y)+1, faded(c, bright))
		}
	}
}

// orbits draws, very faintly, part of a chart of the heavens: great circles about a point far
// below the picture, and a few fixed stars.
func orbits(img *image.RGBA, c color.RGBA) {
	for i, r := range []float64{372, 396, 452, 470} {
		arc(img, 480, 500, r, 1, 180, 360, faded(c, 0.26-0.04*float64(i)))
	}
	for i := 0; i < 36; i++ { // the degrees of the outer circle
		ax, ay := polar(480, 500, 470, 180+float64(i)*5)
		bx, by := polar(480, 500, 476, 180+float64(i)*5)
		stroke(img, ax, ay, bx, by, 1, faded(c, 0.3))
	}
	rng := rand.New(rand.NewSource(3))
	for i := 0; i < 26; i++ {
		disc(img, rng.Float64()*displayWidth, 32+rng.Float64()*84, 0.9, faded(c, 0.25+0.3*rng.Float64()))
	}
}

// halftone prints a screen of dots that grow towards the bottom of the picture, as a
// photograph does in a photocopied magazine.
func halftone(img *image.RGBA, ink color.RGBA, strength float64) {
	const pitch = 7.0
	for y := 64; y < displayHeight; y++ {
		radius := 2.9 * math.Pow(float64(y-64)/float64(displayHeight-64), 1.3)
		for x := 0; x < displayWidth; x++ {
			// The nearest dot of a screen turned 45 degrees.
			u, v := (float64(x)+float64(y))/pitch, (float64(x)-float64(y))/pitch
			du, dv := (u-math.Round(u))*pitch, (v-math.Round(v))*pitch
			cover := math.Max(0, math.Min(1, radius-math.Hypot(du, dv)/math.Sqrt2+0.5))
			if cover > 0 {
				img.SetRGBA(x, y, mix(img.RGBAAt(x, y), ink, cover*strength))
			}
		}
	}
}

// figures fills the picture with rows of small dim digits, as a screen of numbers to be sorted.
func figures(img *image.RGBA, st style, c color.Color) {
	rng := rand.New(rand.NewSource(11))
	for y := 11; y < displayHeight; y += 13 {
		for x := 6; x < displayWidth; x += 15 {
			st.draw(img, c, x, y, string(rune('0'+rng.Intn(10))))
		}
	}
}

// triangles fills the rows from y0 to y1 with a band of triangles standing side by side, in
// the colours given, one after another.
func triangles(img *image.RGBA, y0, y1, period int, ground color.RGBA, colours []color.RGBA) {
	for y := y0; y < y1; y++ {
		for x := 0; x < displayWidth; x++ {
			c := ground
			side := x % period
			if side > period/2 {
				side = period - side
			}
			// The triangle is widest at the bottom row.
			if period/2-side <= (y-y0+1)*period/(2*(y1-y0)) {
				c = colours[(x/period)%len(colours)]
			}
			img.SetRGBA(x, y, c)
		}
	}
}

// hazard fills the rows from y0 to y1 with slanted warning stripes.
func hazard(img *image.RGBA, y0, y1, stripe int, a, b color.RGBA) {
	for y := y0; y < y1; y++ {
		for x := 0; x < displayWidth; x++ {
			c := a
			if ((x+y)/stripe)%2 == 1 {
				c = b
			}
			img.SetRGBA(x, y, c)
		}
	}
}

// registration draws a printer's registration mark: a small circle on a cross.
func registration(img *image.RGBA, cx, cy int, c color.Color) {
	arc(img, float64(cx)+0.5, float64(cy)+0.5, 2.5, 1, 0, 360, c)
	fill(img, cx-5, cy, cx+6, cy+1, c)
	fill(img, cx, cy-5, cx+1, cy+6, c)
}

// roughRect fills a box cut out by hand: its edges wander by up to `rough` pixels. The same
// box is always cut the same way.
func roughRect(img *image.RGBA, x0, y0, x1, y1, rough float64, src image.Image) {
	if x1 <= x0 || y1 <= y0 {
		return
	}
	const step = 13.0
	seed, i := int(x0)*31+int(y0)*17+int(x1)*7, 0
	wander := func() float64 { i++; return (noise(seed, i, 3)*2 - 1) * rough }
	var pts [][2]float64
	for x := x0; x < x1; x += step {
		pts = append(pts, [2]float64{x, y0 + wander()})
	}
	for y := y0; y < y1; y += step {
		pts = append(pts, [2]float64{x1 + wander(), y})
	}
	for x := x1; x > x0; x -= step {
		pts = append(pts, [2]float64{x, y1 + wander()})
	}
	for y := y1; y > y0; y -= step {
		pts = append(pts, [2]float64{x0 + wander(), y})
	}
	shape(img, x0-rough, y0-rough, x1+rough, y1+rough, src, func(z *vector.Rasterizer, dx, dy float32) {
		for n, pt := range pts {
			if n == 0 {
				z.MoveTo(float32(pt[0])+dx, float32(pt[1])+dy)
			} else {
				z.LineTo(float32(pt[0])+dx, float32(pt[1])+dy)
			}
		}
		z.ClosePath()
	})
}

// block fills a box the way the theme makes its boxes: cut by hand (Rough), with a hard shadow
// (Shadow) and a border (Outline), both in the text colour.
func (p *painter) block(x0, y0, x1, y1, r float64, src image.Image) {
	t := p.t
	box := func(x0, y0, x1, y1, r float64, src image.Image) {
		if t.Rough > 0 {
			roughRect(p.img, x0, y0, x1, y1, t.Rough, src)
		} else {
			roundRect(p.img, x0, y0, x1, y1, r, src)
		}
	}
	ink := image.NewUniform(t.Text)
	if s := float64(t.Shadow); s > 0 {
		box(x0+s, y0+s, x1+s, y1+s, r, ink)
	}
	if o := t.Outline; o > 0 {
		box(x0, y0, x1, y1, r, ink)
		box(x0+o, y0+o, x1-o, y1-o, math.Max(0, r-o), src)
		return
	}
	box(x0, y0, x1, y1, r, src)
}

// text puts a label, a number or a name in its column: in the middle, or at the left in a
// theme that sets its type on a grid (Align). It returns where the text starts and its width.
func (p *painter) text(st style, c color.Color, x0, width, y, pad int, s string) (int, int) {
	if p.t.Align != "left" {
		return st.centred(p.img, c, x0, width, y, pad, s)
	}
	const margin = 14 // where the bars start
	s = st.fit(st.shaped(s), width-margin-6)
	st.draw(p.img, c, x0+margin, y, s)
	return x0 + margin, st.width(s)
}

func roman(n int) string {
	if n <= 0 || n >= 4000 {
		return fmt.Sprint(n)
	}
	out := ""
	for _, r := range []struct {
		v int
		s string
	}{{1000, "M"}, {900, "CM"}, {500, "D"}, {400, "CD"}, {100, "C"}, {90, "XC"}, {50, "L"}, {40, "XL"}, {10, "X"}, {9, "IX"}, {5, "V"}, {4, "IV"}, {1, "I"}} {
		for n >= r.v {
			out += r.s
			n -= r.v
		}
	}
	return out
}

// note writes a theme's small technical marking over a column: the track's number as a channel,
// a unit, a figure or a Roman numeral, and for some the value as a measurement on the right.
func (p *painter) note(col int, tr *Track, v *Value) {
	t := p.t
	st := style{face("JetBrainsMono/JetBrainsMono-Regular.ttf", 9), 0, ""}
	x, y := col*columnWidth, st.baseline(32, 42)
	left, right := "", ""
	measured := v != nil && !v.QLink
	switch t.Notes {
	case "ch":
		left = fmt.Sprintf("CH.%02d", tr.Index+1)
	case "unit":
		left = fmt.Sprintf("UNIT-%02d", tr.Index+1)
		if measured {
			right = fmt.Sprintf("%03d", int(math.Round(v.Position*127)))
		}
	case "fig":
		left = fmt.Sprintf("FIG.%02d", tr.Index+1)
		if measured {
			right = fmt.Sprintf("%.2f", v.Position)
		}
	case "roman":
		left = roman(tr.Index + 1)
	}
	st.draw(p.img, t.Muted, x+8, y, left)
	if right != "" {
		st.draw(p.img, t.Muted, x+columnWidth-8-st.width(right), y, right)
	}
}

// meter draws a value as an analog meter: a scale with a red end, and a needle.
func (p *painter) meter(x int, position float64, number string, colour color.RGBA) {
	t, img, st := p.t, p.img, p.t.value()
	const radius, from, sweep = 36.0, 218.0, 104.0
	cx, cy := float64(x)+columnWidth/2, 96.0
	st.centred(img, t.Text, x, columnWidth, st.baseline(valueTop-1, 57), 6, number)
	arc(img, cx, cy, radius, 1.2, from, from+sweep, t.Muted)
	arc(img, cx, cy, radius-1.5, 3, from+sweep*0.8, from+sweep, t.Record)
	for i := 0; i <= 10; i++ {
		inner := radius - 4
		if i%5 == 0 {
			inner = radius - 8
		}
		deg := from + sweep*float64(i)/10
		ax, ay := polar(cx, cy, inner, deg)
		bx, by := polar(cx, cy, radius, deg)
		stroke(img, ax, ay, bx, by, 1, t.Muted)
	}
	nx, ny := polar(cx, cy, radius-2, from+sweep*position)
	stroke(img, cx, cy, nx, ny, 1.8, colour)
	disc(img, cx, cy, 3.5, t.Text)
}

// dial draws a value as an old instrument for the sky does: a graduated ring, the part that is
// lit along its rim, and an index where the value is, the number inside.
func (p *painter) dial(x int, from, to, position float64, number string, colour color.RGBA) {
	t, img, st := p.t, p.img, p.t.value()
	const radius, start, sweep = 28.0, 135.0, 270.0
	cx, cy := float64(x)+columnWidth/2, 69.0
	arc(img, cx, cy, radius, 1, 0, 360, t.Muted)
	arc(img, cx, cy, radius-7, 1, 0, 360, t.Faint)
	for i := 0; i < 24; i++ {
		inner := radius - 3
		if i%3 == 0 {
			inner = radius - 6
		}
		ax, ay := polar(cx, cy, inner, float64(i)*15)
		bx, by := polar(cx, cy, radius, float64(i)*15)
		stroke(img, ax, ay, bx, by, 1, t.Muted)
	}
	if to-from > 0.004 {
		arc(img, cx, cy, radius, 2.4, start+sweep*from, start+sweep*to, colour)
	}
	deg := start + sweep*position
	ax, ay := polar(cx, cy, radius-11, deg)
	bx, by := polar(cx, cy, radius, deg)
	stroke(img, ax, ay, bx, by, 1.6, t.Accent)
	disc(img, bx, by, 3.2, t.Accent)
	st.centred(img, t.Text, x, columnWidth, st.baseline(int(cy)-12, int(cy)+12), 34, number)
}

// ruler draws a value as a measurement: a graduated rule, the measured length along it, and a
// pointer where the value is.
func (p *painter) ruler(x0, x1, a, b, at float64, lit bool, colour color.RGBA) {
	t, img := p.t, p.img
	const base = barTop + 9
	for i := 0; i <= 20; i++ {
		h := 3
		switch {
		case i%10 == 0:
			h = 8
		case i%5 == 0:
			h = 5
		}
		xi := int(math.Round(x0 + (x1-x0)*float64(i)/20))
		fill(img, xi, base-h, xi+1, base, t.Muted)
	}
	fill(img, int(x0), base, int(x1)+1, base+1, t.Muted)
	if lit {
		fill(img, int(math.Round(a)), base, int(math.Round(b))+1, base+3, colour)
	}
	arrow(img, at+0.5, base-14, 8, false, colour)
}

// dots draws a value as a row of printed dots: large where it is lit, small where it isn't.
func (p *painter) dots(x0, x1, from, to float64, colour color.RGBA) {
	const count = 12
	for i := 0; i < count; i++ {
		mid := (float64(i) + 0.5) / count
		cx := x0 + (x1-x0)*mid
		if mid >= from && mid <= to && to-from > 0.004 {
			disc(p.img, cx, barTop+4, 4.3, colour)
		} else {
			disc(p.img, cx, barTop+4, 1.5, p.t.Muted)
		}
	}
}

// ridges draws a value as a stack of ridgelines, the plot of a pulsar's pulses: the higher the
// value, the higher the range of hills in the middle. For pan the hills stand where the pan is.
func (p *painter) ridges(col int, position float64, pan bool, number string) {
	t, img, st := p.t, p.img, p.t.value()
	x := col * columnWidth
	st.draw(img, t.Muted, x+12, st.baseline(34, 46), number)
	const lines, first, apart, step = 9, 60.0, 4.75, 2.0
	x0, x1 := float64(x+12), float64(x+columnWidth-12)
	height, centre := 19*position, (x0+x1)/2
	if pan {
		height, centre = 9, x0+(x1-x0)*position
	}
	ground := image.NewUniform(t.BgFrom)
	for k := 0; k < lines; k++ {
		base := first + float64(k)*apart
		// Hills from smoothed noise, held down away from the centre.
		var ys []float64
		for xi := x0; xi <= x1; xi += step {
			cell := (xi - x0) / 6
			i := int(math.Floor(cell))
			f := cell - float64(i)
			f = f * f * (3 - 2*f)
			rough := noise(col*97+k, i, 5)*(1-f) + noise(col*97+k, i+1, 5)*f
			u := (xi - centre) / ((x1 - x0) * 0.2)
			ys = append(ys, base-height*math.Exp(-u*u)*(0.3+0.7*rough)*(0.65+0.35*noise(col, k, 9)))
		}
		path := func(offset, floor float64) func(z *vector.Rasterizer, dx, dy float32) {
			return func(z *vector.Rasterizer, dx, dy float32) {
				z.MoveTo(float32(x0)+dx, float32(ys[0]-offset)+dy)
				for i, y := range ys {
					z.LineTo(float32(x0+float64(i)*step)+dx, float32(y-offset)+dy)
				}
				if floor != 0 { // down to a level floor: all that is behind this line is hidden
					z.LineTo(float32(x1)+dx, float32(floor)+dy)
					z.LineTo(float32(x0)+dx, float32(floor)+dy)
				} else {
					for i := len(ys) - 1; i >= 0; i-- {
						z.LineTo(float32(x0+float64(i)*step)+dx, float32(ys[i]+offset)+dy)
					}
				}
				z.ClosePath()
			}
		}
		shape(img, x0, base-height-2, x1, base+apart, ground, path(0, base+apart))
		shape(img, x0, base-height-2, x1, base+2, image.NewUniform(t.Text), path(0.6, 0))
	}
}

// wobble draws a number whose figures will not hold still: each drifts a little, in its own time.
func (p *painter) wobble(st style, col, x, width, y int, number string) {
	at := float64(x) + float64(width-st.width(number))/2
	for i, r := range number {
		phase := float64(col)*1.3 + float64(i)*2.1
		dx := 1.9 * math.Sin(frameTime*2.3+phase)
		dy := 1.9 * math.Cos(frameTime*1.7+phase*1.9)
		st.drawAt(p.img, p.t.Text, at+dx, float64(y)+dy, string(r))
		at += float64(st.width(string(r)))
	}
}
