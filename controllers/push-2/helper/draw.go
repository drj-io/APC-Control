package main

// Drawing: anti-aliased shapes, gradients and text on the 960x160 picture.

import (
	"embed"
	"image"
	"image/color"
	"image/draw"
	"math"
	"strings"
	"unicode/utf8"

	"golang.org/x/image/font"
	"golang.org/x/image/font/opentype"
	"golang.org/x/image/math/fixed"
	"golang.org/x/image/vector"
)

//go:embed fonts/*/*.ttf
var fontFiles embed.FS

type faceKey struct {
	file string
	size float64
}

var faces = map[faceKey]font.Face{}

// face gives a font from fonts/ at a size in pixels. The fonts are part of the program, so a
// file that can't be read is a build mistake.
func face(file string, size float64) font.Face {
	key := faceKey{file, size}
	if f, ok := faces[key]; ok {
		return f
	}
	data, err := fontFiles.ReadFile("fonts/" + file)
	if err != nil {
		panic(err)
	}
	parsed, err := opentype.Parse(data)
	if err != nil {
		panic(err)
	}
	f, err := opentype.NewFace(parsed, &opentype.FaceOptions{Size: size, DPI: 72, Hinting: font.HintingFull})
	if err != nil {
		panic(err)
	}
	faces[key] = f
	return f
}

func rgb(hex uint32) color.RGBA {
	return color.RGBA{uint8(hex >> 16), uint8(hex >> 8), uint8(hex), 255}
}

// mix blends from a to b: t = 0 gives a, t = 1 gives b.
func mix(a, b color.RGBA, t float64) color.RGBA {
	t = math.Max(0, math.Min(1, t))
	f := func(x, y uint8) uint8 { return uint8(math.Round(float64(x) + (float64(y)-float64(x))*t)) }
	return color.RGBA{f(a.R, b.R), f(a.G, b.G), f(a.B, b.B), 255}
}

// faded is c at the given opacity, for drawing over what is there.
func faded(c color.RGBA, opacity float64) color.NRGBA {
	return color.NRGBA{c.R, c.G, c.B, uint8(math.Round(255 * math.Max(0, math.Min(1, opacity))))}
}

func fill(img *image.RGBA, x0, y0, x1, y1 int, c color.Color) {
	draw.Draw(img, image.Rect(x0, y0, x1, y1), image.NewUniform(c), image.Point{}, draw.Over)
}

// A 16-bit picture has only 32 levels of red and blue, so a slow gradient would show as bands.
// The background is dithered to the display's own levels instead.
var bayer = [4][4]float64{{0, 8, 2, 10}, {12, 4, 14, 6}, {3, 11, 1, 9}, {15, 7, 13, 5}}

func dither(v float64, bits uint, x, y int) uint8 {
	levels := float64(int(1)<<bits - 1)
	q := math.Floor(v/255*levels + (bayer[y&3][x&3]+0.5)/16)
	q = math.Max(0, math.Min(levels, q))
	return uint8(math.Round(q * 255 / levels))
}

// background fills the picture with a gradient from one colour to another: top to bottom when
// across is 0, left to right when it is 1, and slanted in between.
func background(img *image.RGBA, from, to color.RGBA, across float64) {
	b := img.Bounds()
	for y := b.Min.Y; y < b.Max.Y; y++ {
		for x := b.Min.X; x < b.Max.X; x++ {
			t := across*float64(x)/float64(b.Dx()-1) + (1-across)*float64(y)/float64(b.Dy()-1)
			f := func(a, b uint8) float64 { return float64(a) + (float64(b)-float64(a))*t }
			img.SetRGBA(x, y, color.RGBA{
				dither(f(from.R, to.R), 5, x, y), dither(f(from.G, to.G), 6, x, y), dither(f(from.B, to.B), 5, x, y), 255})
		}
	}
}

// curtain fills the picture with heavy drapes: upright folds of uneven width between a shadow
// and a highlight colour, darker towards the bottom. Dithered as background is.
func curtain(img *image.RGBA, shadow, light color.RGBA) {
	b := img.Bounds()
	for x := b.Min.X; x < b.Max.X; x++ {
		fx := float64(x)
		fold := 0.5 + 0.5*math.Sin(2*math.Pi*fx/38+1.6*math.Sin(2*math.Pi*fx/131)+0.7*math.Sin(2*math.Pi*fx/57))
		fold = math.Pow(fold, 1.6)
		for y := b.Min.Y; y < b.Max.Y; y++ {
			fall := 1 - 0.5*float64(y)/float64(b.Dy()-1)
			f := func(a, c uint8) float64 { return (float64(a) + (float64(c)-float64(a))*fold) * fall }
			img.SetRGBA(x, y, color.RGBA{
				dither(f(shadow.R, light.R), 5, x, y), dither(f(shadow.G, light.G), 6, x, y), dither(f(shadow.B, light.B), 5, x, y), 255})
		}
	}
}

// chevrons fills the rows from y0 to y1 with zigzag stripes of two colours, as a chevron floor:
// `period` pixels to a chevron, each stripe `stripe` pixels deep.
func chevrons(img *image.RGBA, y0, y1, period, stripe int, a, b color.RGBA) {
	for y := y0; y < y1; y++ {
		for x := img.Bounds().Min.X; x < img.Bounds().Max.X; x++ {
			up := x % period
			if up > period/2 {
				up = period - up
			}
			c := a
			if ((y-y0+up)/stripe)%2 == 1 {
				c = b
			}
			img.SetRGBA(x, y, c)
		}
	}
}

// zigzag strokes a chevron line from xa to xb about the height cy, `thick` deep, reaching amp
// above and below, `period` pixels to a chevron counted from x0 (so that two strokes with the
// same x0 lie on each other).
func zigzag(img *image.RGBA, x0, xa, xb, cy, amp, period, thick float64, c color.Color) {
	if xb <= xa {
		return
	}
	half := period / 2
	at := func(x float64) float64 {
		p := math.Mod(x-x0, period)
		if p < 0 {
			p += period
		}
		if p < half {
			return cy + amp - 2*amp*p/half
		}
		return cy - amp + 2*amp*(p-half)/half
	}
	shape(img, xa, cy-amp-thick, xb, cy+amp+thick, image.NewUniform(c), func(z *vector.Rasterizer, dx, dy float32) {
		for x := xa; x < xb; {
			next := math.Min(xb, x0+(math.Floor((x-x0)/half+1e-9)+1)*half) // the next corner, or the end
			ya, yb := at(x+1e-6), at(next-1e-6)
			z.MoveTo(float32(x)+dx, float32(ya-thick/2)+dy)
			z.LineTo(float32(next)+dx, float32(yb-thick/2)+dy)
			z.LineTo(float32(next)+dx, float32(yb+thick/2)+dy)
			z.LineTo(float32(x)+dx, float32(ya+thick/2)+dy)
			z.ClosePath()
			x = next
		}
	})
}

// ramp is a colour that changes from left to right between x0 and x1, through the stops.
type ramp struct {
	x0, x1 int
	stops  []color.RGBA
}

func (g ramp) ColorModel() color.Model { return color.RGBAModel }
func (g ramp) Bounds() image.Rectangle { return image.Rect(-1e6, -1e6, 1e6, 1e6) }
func (g ramp) At(x, _ int) color.Color {
	t := float64(x-g.x0) / math.Max(1, float64(g.x1-g.x0))
	t = math.Max(0, math.Min(1, t)) * float64(len(g.stops)-1)
	i := int(t)
	if i >= len(g.stops)-1 {
		return g.stops[len(g.stops)-1]
	}
	return mix(g.stops[i], g.stops[i+1], t-float64(i))
}

// shape rasterises a path, given in picture coordinates inside the box, and paints it with src.
func shape(img *image.RGBA, x0, y0, x1, y1 float64, src image.Image, path func(z *vector.Rasterizer, dx, dy float32)) {
	box := image.Rect(int(math.Floor(x0))-1, int(math.Floor(y0))-1, int(math.Ceil(x1))+1, int(math.Ceil(y1))+1)
	z := vector.NewRasterizer(box.Dx(), box.Dy())
	path(z, float32(-box.Min.X), float32(-box.Min.Y))
	// Through a mask, so that a shape may reach past the edge of the picture.
	mask := image.NewAlpha(image.Rect(0, 0, box.Dx(), box.Dy()))
	z.Draw(mask, mask.Bounds(), image.Opaque, image.Point{})
	r := box.Intersect(img.Bounds())
	draw.DrawMask(img, r, src, r.Min, mask, r.Min.Sub(box.Min), draw.Over)
}

// roundRect fills a rectangle with corners of radius r (r of half the height makes a pill).
func roundRect(img *image.RGBA, x0, y0, x1, y1, r float64, src image.Image) {
	if x1 <= x0 || y1 <= y0 {
		return
	}
	r = math.Max(0, math.Min(r, math.Min((x1-x0)/2, (y1-y0)/2)))
	const k = 0.5523 // a quarter circle as one cubic curve
	shape(img, x0, y0, x1, y1, src, func(z *vector.Rasterizer, dx, dy float32) {
		p := func(x, y float64) (float32, float32) { return float32(x) + dx, float32(y) + dy }
		move := func(x, y float64) { a, b := p(x, y); z.MoveTo(a, b) }
		line := func(x, y float64) { a, b := p(x, y); z.LineTo(a, b) }
		curve := func(ax, ay, bx, by, cx, cy float64) {
			a1, a2 := p(ax, ay)
			b1, b2 := p(bx, by)
			c1, c2 := p(cx, cy)
			z.CubeTo(a1, a2, b1, b2, c1, c2)
		}
		move(x0+r, y0)
		line(x1-r, y0)
		curve(x1-r+r*k, y0, x1, y0+r-r*k, x1, y0+r)
		line(x1, y1-r)
		curve(x1, y1-r+r*k, x1-r+r*k, y1, x1-r, y1)
		line(x0+r, y1)
		curve(x0+r-r*k, y1, x0, y1-r+r*k, x0, y1-r)
		line(x0, y0+r)
		curve(x0, y0+r-r*k, x0+r-r*k, y0, x0+r, y0)
		z.ClosePath()
	})
}

// outline draws the border of a rounded rectangle, `width` thick, inside the given box.
func outline(img *image.RGBA, x0, y0, x1, y1, r, width float64, c color.Color, inside color.Color) {
	roundRect(img, x0, y0, x1, y1, r, image.NewUniform(c))
	roundRect(img, x0+width, y0+width, x1-width, y1-width, math.Max(0, r-width), image.NewUniform(inside))
}

// ring draws only the border of a rounded rectangle, `width` thick: what is inside it stays
// as it was.
func ring(img *image.RGBA, x0, y0, x1, y1, r, width float64, c color.Color) {
	before := image.NewRGBA(img.Bounds())
	copy(before.Pix, img.Pix)
	roundRect(img, x0, y0, x1, y1, r, image.NewUniform(c))
	roundRect(img, x0+width, y0+width, x1-width, y1-width, math.Max(0, r-width), before)
}

func disc(img *image.RGBA, cx, cy, radius float64, c color.Color) {
	roundRect(img, cx-radius, cy-radius, cx+radius, cy+radius, radius, image.NewUniform(c))
}

// arc strokes part of a circle with round ends. Angles are in degrees, clockwise from three
// o'clock (the picture's y grows downwards).
func arc(img *image.RGBA, cx, cy, radius, thickness, from, to float64, c color.Color) {
	if to <= from {
		return
	}
	outer, inner := radius+thickness/2, radius-thickness/2
	at := func(r, deg float64) (float64, float64) {
		rad := deg * math.Pi / 180
		return cx + r*math.Cos(rad), cy + r*math.Sin(rad)
	}
	shape(img, cx-outer, cy-outer, cx+outer, cy+outer, image.NewUniform(c), func(z *vector.Rasterizer, dx, dy float32) {
		steps := int(math.Ceil((to-from)/3)) + 1
		for i := 0; i <= steps; i++ {
			x, y := at(outer, from+(to-from)*float64(i)/float64(steps))
			if i == 0 {
				z.MoveTo(float32(x)+dx, float32(y)+dy)
			} else {
				z.LineTo(float32(x)+dx, float32(y)+dy)
			}
		}
		for i := steps; i >= 0; i-- {
			x, y := at(inner, from+(to-from)*float64(i)/float64(steps))
			z.LineTo(float32(x)+dx, float32(y)+dy)
		}
		z.ClosePath()
	})
	for _, deg := range []float64{from, to} {
		x, y := at(radius, deg)
		disc(img, x, y, thickness/2, c)
	}
}

// glow puts a soft halo of colour c around a rounded rectangle.
func glow(img *image.RGBA, x0, y0, x1, y1, r float64, c color.RGBA, strength float64) {
	for i := 4; i >= 1; i-- {
		g := float64(i) * 1.6
		roundRect(img, x0-g, y0-g, x1+g, y1+g, r+g, image.NewUniform(faded(c, strength/float64(i+1))))
	}
}

// triangle fills a "play" sign pointing right, in the box from (x, y) of the given size.
func triangle(img *image.RGBA, x, y, size float64, c color.Color) {
	shape(img, x, y, x+size, y+size, image.NewUniform(c), func(z *vector.Rasterizer, dx, dy float32) {
		z.MoveTo(float32(x)+dx, float32(y)+dy)
		z.LineTo(float32(x+size*0.9)+dx, float32(y+size/2)+dy)
		z.LineTo(float32(x)+dx, float32(y+size)+dy)
		z.ClosePath()
	})
}

// arrow fills a small triangle that points up or down, `size` wide, with (cx, y) the middle
// of its top edge.
func arrow(img *image.RGBA, cx, y, size float64, up bool, c color.Color) {
	h := size * 0.6
	tip, base := y, y+h
	if !up {
		tip, base = y+h, y
	}
	shape(img, cx-size/2, y, cx+size/2, y+h, image.NewUniform(c), func(z *vector.Rasterizer, dx, dy float32) {
		z.MoveTo(float32(cx-size/2)+dx, float32(base)+dy)
		z.LineTo(float32(cx)+dx, float32(tip)+dy)
		z.LineTo(float32(cx+size/2)+dx, float32(base)+dy)
		z.ClosePath()
	})
}

// scanlines darkens every third line, as on an old monitor.
func scanlines(img *image.RGBA, keep float64) {
	b := img.Bounds()
	for y := b.Min.Y + 2; y < b.Max.Y; y += 3 {
		row := img.Pix[y*img.Stride : y*img.Stride+4*b.Dx()]
		for i := 0; i < len(row); i += 4 {
			row[i] = uint8(float64(row[i]) * keep)
			row[i+1] = uint8(float64(row[i+1]) * keep)
			row[i+2] = uint8(float64(row[i+2]) * keep)
		}
	}
}

// style is how one kind of text is set: its font and size, extra space between the letters,
// and whether it is put in capitals or small letters.
type style struct {
	face    font.Face
	spacing int
	cased   string // "upper", "lower" or as written
}

func (st style) shaped(s string) string {
	switch st.cased {
	case "upper":
		return strings.ToUpper(s)
	case "lower":
		return strings.ToLower(s)
	}
	return s
}

// The flat and sharp signs of note names are drawn as shapes (see sign): only one of the fonts
// has them.
const signs = "♭♯"

// capitals is the height of the font's capital letters, in pixels.
func (st style) capitals() int {
	m := st.face.Metrics()
	if c := m.CapHeight.Round(); c > 0 {
		return c
	}
	return m.Ascent.Round() * 7 / 10
}

// signWidth is the room a flat or sharp sign takes.
func (st style) signWidth() int { return int(math.Round(float64(st.capitals())*0.62)) + 2 }

// width of s as drawn. s is taken as already shaped.
func (st style) width(s string) int {
	n := utf8.RuneCountInString(s)
	if n == 0 {
		return 0
	}
	w := st.spacing * (n - 1)
	for len(s) > 0 {
		i := strings.IndexAny(s, signs)
		if i < 0 {
			i = len(s)
		}
		w += font.MeasureString(st.face, s[:i]).Ceil()
		if s = s[i:]; len(s) > 0 {
			_, size := utf8.DecodeRuneInString(s)
			w += st.signWidth()
			s = s[size:]
		}
	}
	return w
}

// baseline gives the y at which text sits centred, by the height of its capitals, between y0
// and y1.
func (st style) baseline(y0, y1 int) int { return (y0 + y1 + st.capitals() + 1) / 2 }

// draw puts s (already shaped) at x with its baseline at y.
func (st style) draw(img *image.RGBA, c color.Color, x, y int, s string) {
	d := font.Drawer{Dst: img, Src: image.NewUniform(c), Face: st.face, Dot: fixed.P(x, y)}
	text := func(s string) {
		if st.spacing == 0 {
			d.DrawString(s)
			return
		}
		for _, r := range s {
			d.DrawString(string(r))
			d.Dot.X += fixed.I(st.spacing)
		}
	}
	for len(s) > 0 {
		i := strings.IndexAny(s, signs)
		if i < 0 {
			i = len(s)
		}
		text(s[:i])
		if s = s[i:]; len(s) > 0 {
			r, size := utf8.DecodeRuneInString(s)
			sign(img, c, r, float64(d.Dot.X)/64, float64(y), float64(st.capitals()))
			d.Dot.X += fixed.I(st.signWidth() + st.spacing)
			s = s[size:]
		}
	}
}

// drawAt is draw at a place between pixels, for text that moves smoothly. Plain text only: no
// spacing, no signs.
func (st style) drawAt(img *image.RGBA, c color.Color, x, y float64, s string) {
	at := fixed.Point26_6{X: fixed.Int26_6(math.Round(x * 64)), Y: fixed.Int26_6(math.Round(y * 64))}
	d := font.Drawer{Dst: img, Src: image.NewUniform(c), Face: st.face, Dot: at}
	d.DrawString(s)
}

// sign draws a flat or a sharp at x, for capitals of height h that stand on the line y.
func sign(img *image.RGBA, c color.Color, r rune, x, y, h float64) {
	x += 1.5
	stem := math.Max(1.1, h*0.12)
	shape(img, x-1, y-h*1.3, x+h*0.7, y+h*0.3, image.NewUniform(c), func(z *vector.Rasterizer, dx, dy float32) {
		// Points are in capital heights, right of x and above (negative) or below the line.
		move := func(u, v float64) { z.MoveTo(float32(x+u*h)+dx, float32(y+v*h)+dy) }
		line := func(u, v float64) { z.LineTo(float32(x+u*h)+dx, float32(y+v*h)+dy) }
		curve := func(cu, cv, u, v float64) {
			z.QuadTo(float32(x+cu*h)+dx, float32(y+cv*h)+dy, float32(x+u*h)+dx, float32(y+v*h)+dy)
		}
		s := stem / h
		if r == '♯' {
			const w = 0.56
			for _, at := range []float64{0.29, 0.71} { // two uprights
				a := w*at - s/2
				move(a, -1.02)
				line(a+s, -1.02)
				line(a+s, 0.1)
				line(a, 0.1)
				z.ClosePath()
			}
			thick := math.Max(1.5, h*0.17) / h
			for _, mid := range []float64{-0.66, -0.26} { // two bars that rise to the right
				move(0, mid+0.07-thick/2)
				line(w, mid-0.07-thick/2)
				line(w, mid-0.07+thick/2)
				line(0, mid+0.07+thick/2)
				z.ClosePath()
			}
			return
		}
		move(0, -1.2) // the stem
		line(s, -1.2)
		line(s, 0)
		line(0, 0)
		z.ClosePath()
		move(0, -0.5) // the bowl: its outside, then its inside the other way round, as a hole
		curve(0.28, -0.76, 0.5, -0.55)
		curve(0.66, -0.32, 0, 0.03)
		z.ClosePath()
		move(s, -0.13)
		curve(0.45, -0.34, 0.36, -0.49)
		curve(0.24, -0.62, s, -0.41)
		z.ClosePath()
	})
}

// fit shortens s until it is no wider than width, marking the cut with an ellipsis (or with
// dots, in a font that has no ellipsis).
func (st style) fit(s string, width int) string {
	if st.width(s) <= width {
		return s
	}
	mark := "…"
	if _, ok := st.face.GlyphAdvance('…'); !ok {
		mark = ".."
	}
	r := []rune(s)
	for len(r) > 0 {
		r = r[:len(r)-1]
		for len(r) > 0 && r[len(r)-1] == ' ' {
			r = r[:len(r)-1]
		}
		if t := string(r) + mark; st.width(t) <= width {
			return t
		}
	}
	return ""
}

// centred shapes s, shortens it to fit [x0, x0+width) with a margin of pad on each side, and
// draws it in the middle with its baseline at y. It returns where the text starts and its width.
func (st style) centred(img *image.RGBA, c color.Color, x0, width, y, pad int, s string) (int, int) {
	s = st.fit(st.shaped(s), width-2*pad)
	w := st.width(s)
	x := x0 + (width-w)/2
	st.draw(img, c, x, y, s)
	return x, w
}
