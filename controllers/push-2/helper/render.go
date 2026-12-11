package main

import (
	"fmt"
	"image"
	"image/color"
	"image/draw"
	"math"
	"slices"
	"strconv"
)

// The screen is eight columns of 120 pixels, one under each encoder and between each pair of
// display buttons:
//
//	top strip     what the upper buttons choose (the encoders' parameter); column 8: tempo, pads
//	middle        each encoder's value for its track, or the Q-Link's name and value
//	flags         mute, solo and record arm of the track
//	bottom strip  the track under each lower button; the line below it is in the colour of what
//	              those buttons do (as their lights are): mute, solo, stop
//
// Where things are is the same in every theme; how they are drawn is the theme's (theme.go).
//
// While the scale page is open (the Scale button) the picture is of that instead: see scalePage.
// While the script offers a choice (Add Track), it is of the choice: see menuPage and listPage.
const (
	columns     = 8
	columnWidth = displayWidth / columns
	topHeight   = 30
	valueTop    = 38
	barTop      = 84
	flagTop     = 101
	flagBottom  = 115
	trackTop    = 122
	trackBottom = 154
	ruleTop     = 156
)

var (
	encoderLabels = []struct{ mode, label string }{
		{"volume", "Volume"}, {"pan", "Pan"}, {"send1", "Send 1"}, {"send2", "Send 2"},
		{"send3", "Send 3"}, {"send4", "Send 4"}, {"qlink", "Q-Links"},
	}
	padLabels = map[string]string{"clip": "Session", "drum": "Drum pads"}

	flatNames  = []string{"C", "D♭", "D", "E♭", "E", "F", "G♭", "G", "A♭", "A", "B♭", "B"}
	sharpNames = []string{"C", "C♯", "D", "D♯", "E", "F", "F♯", "G", "G♯", "A", "A♯", "B"}
	// The scale page's root buttons, upper row then lower, left to right: in fifths, as in
	// push2.lua (keys.BUTTONS; scale_test.go checks that they agree).
	rootButtons  = [2][6]int{{0, 7, 2, 9, 4, 11}, {5, 10, 3, 8, 1, 6}}
	layoutLabels = map[string]string{"inkey": "In key", "chromatic": "Chromatic", "piano": "Piano"}
	rowsLabels   = map[string]string{"fourths": "Fourths", "thirds": "Thirds", "sequential": "Sequential"}
)

func mod12(n int) int { return ((n % 12) + 12) % 12 }

// spelling picks sharps or flats for a scale. On a black key, by the name the key usually
// goes by: C♯, F♯ and G♯ for a scale with a minor third, flats otherwise. On a white key,
// whichever gives the notes more different letters (D major has F♯ and C♯, not G♭ and D♭),
// and flats, as on the root buttons, when it is a draw.
func spelling(root int, notes []int) []string {
	root = mod12(root)
	if flatNames[root] != sharpNames[root] {
		minor := slices.Contains(notes, 3) && !slices.Contains(notes, 4)
		if minor && (root == 1 || root == 6 || root == 8) {
			return sharpNames
		}
		return flatNames
	}
	letters := func(names []string) int {
		seen := map[byte]bool{}
		for _, n := range notes {
			seen[names[mod12(root+n)][0]] = true
		}
		return len(seen)
	}
	if letters(sharpNames) > letters(flatNames) {
		return sharpNames
	}
	return flatNames
}

// noteName is a note with its octave, as "D1" (C1 = 36).
func noteName(names []string, note int) string {
	return fmt.Sprintf("%s%d", names[mod12(note)], (note-mod12(note))/12-2)
}

// keyNames is how the notes of the state's scale are spelled.
func keyNames(s *State) []string {
	if s.Scale == nil {
		return flatNames
	}
	return spelling(s.Root, s.Scale.Notes)
}

// scaleTitle is the root and the scale, as "D Dorian". The scale's name is put in the theme's
// case here, so that the note's letter can stay a capital: draw it with an uncased style.
func scaleTitle(s *State, t *Theme) string {
	return keyNames(s)[mod12(s.Root)] + " " + style{cased: t.Case}.shaped(s.Scale.Name)
}

func uncased(st style) style {
	st.cased = ""
	return st
}

// valueText is the number shown for a knob position.
func valueText(mode string, position float64) string {
	if mode == "pan" {
		side := int(math.Round((position - 0.5) * 100))
		switch {
		case side < 0:
			return fmt.Sprintf("L%d", -side)
		case side > 0:
			return fmt.Sprintf("R%d", side)
		}
		return "C"
	}
	return strconv.Itoa(int(math.Round(position * 100)))
}

type painter struct {
	img *image.RGBA
	t   *Theme
	s   *State
}

func render(s *State, t *Theme) *image.RGBA { return picture(s, t, false) }

// frameTime is when the picture is drawn, in seconds: where the figures of a theme with Wobble
// are just now. The helper's loop sets it.
var frameTime float64

// The ground last drawn, kept: it is the same for every picture of a theme, and some take long
// to draw.
var (
	groundOf *Theme
	groundIs *image.RGBA
)

// ground gives a new picture with nothing on it but the theme's ground: its gradient or drapes,
// then what the theme has over them (motifs.go).
func ground(t *Theme) *image.RGBA {
	img := newCanvas()
	if groundOf == t {
		copy(img.Pix, groundIs.Pix)
		return img
	}
	if t.Backdrop == "curtain" {
		curtain(img, t.BgTo, t.BgFrom)
	} else {
		background(img, t.BgFrom, t.BgTo, t.BgAcross)
	}
	switch t.Backdrop {
	case "stars":
		stars(img, t.Text, t.Accent)
	case "orbits":
		orbits(img, rgb(0x87704c))
	case "halftone":
		halftone(img, t.Text, 0.2)
	case "figures":
		figures(img, style{face(t.numbers(), 10), 0, ""}, mix(t.BgTo, t.Text, 0.13))
	}
	if t.Grain > 0 {
		grain(img, t.Grain)
	}
	// Under the track names; the line that shows what the lower buttons do covers most of it.
	switch t.Trim {
	case "chevrons":
		chevrons(img, trackBottom, displayHeight, 16, 3, t.Text, t.Faint)
	case "triangles":
		triangles(img, trackBottom, displayHeight, 12, t.BgTo, []color.RGBA{t.Accent, t.Record, t.Solo})
	case "hazard":
		hazard(img, trackBottom, displayHeight, 6, t.Accent, t.BgTo)
	}
	if t.Marks {
		for col := 1; col < columns; col++ {
			registration(img, col*columnWidth, 118, t.Accent)
		}
	}
	groundOf, groundIs = t, image.NewRGBA(img.Bounds())
	copy(groundIs.Pix, img.Pix)
	return img
}

// picture draws the state; named puts the theme's name across the middle (see banner).
func picture(s *State, t *Theme, named bool) *image.RGBA {
	p := &painter{ground(t), t, s}
	if s.Page == "menu" && s.Menu != nil {
		p.menuPage()
	} else if s.Page == "scale" && s.Scale != nil {
		p.scalePage()
	} else {
		p.mixPage()
	}
	if named {
		banner(p.img, t)
	}
	if t.Scanlines > 0 {
		scanlines(p.img, t.Scanlines)
	}
	return p.img
}

// mixPage is the usual picture: the encoders' values over the tracks.
func (p *painter) mixPage() {
	t, s := p.t, p.s
	for i, e := range encoderLabels {
		p.tab(t.label(), i, 0, e.label, e.mode == s.Encoders)
	}
	p.status()
	if t.Dividers {
		fill(p.img, 0, topHeight, displayWidth, topHeight+1, t.Faint)
	}

	for col := 0; col < columns; col++ {
		var track *Track
		if col < len(s.Tracks) {
			track = s.Tracks[col]
		}
		var value *Value
		if col < len(s.Values) {
			value = s.Values[col]
		}
		colour := t.Muted
		if track != nil {
			colour = t.trackColour(track.Colour)
		}
		if value != nil {
			bar := t.Bar
			if t.TrackBars && track != nil {
				bar = colour
			}
			p.value(col, value, bar)
			if t.Notes != "" && track != nil && !value.QLink {
				p.note(col, track, value)
			}
		}
		if track != nil {
			p.flags(col, track)
			p.track(col, track, colour)
		}
		if t.Dividers && col > 0 {
			fill(p.img, col*columnWidth, topHeight+7, col*columnWidth+1, flagBottom+1, t.Faint)
		}
	}

	// Under the names: what the lower buttons do, in their lights' colour.
	switch s.Row {
	case "mute":
		fill(p.img, 0, ruleTop, displayWidth, displayHeight, t.Mute)
	case "solo":
		fill(p.img, 0, ruleTop, displayWidth, displayHeight, t.Solo)
	case "stop":
		fill(p.img, 0, ruleTop, displayWidth, displayHeight, t.Stop)
	}
}

// lowerTabs is how far below the top strip's tabs those over the lower buttons are.
const lowerTabs = 124

// scalePage is the picture while the scale page is open. Each thing is by the button that
// changes it:
//
//	columns 1-6  the twelve root notes, over the upper buttons and over the lower ones;
//	             between them the scale's name and its notes
//	column 7     the layout (upper button) and how far apart its rows are (lower button)
//	column 8     the scale before this one (upper button) and the one after (lower button)
func (p *painter) scalePage() {
	t, s, img := p.t, p.s, p.img
	names, root := keyNames(s), mod12(s.Root)
	note := uncased(t.name())
	for row, top := range []int{0, lowerTabs} {
		for col, n := range rootButtons[row] {
			p.tab(note, col, top, flatNames[n], n == root)
		}
	}

	// The scale, large, and its notes with the root marked.
	const middle = 6 * columnWidth
	big := style{face(t.Bold, math.Max(t.ValueSize, t.ReadingSize)), t.Spacing, ""}
	big.centred(img, t.Text, 0, middle, big.baseline(36, 78), 24, scaleTitle(s, t))
	const cell, top, bottom = 46, 84, 106
	x := (middle - len(s.Scale.Notes)*cell) / 2
	for _, interval := range s.Scale.Notes {
		ink := t.Text
		if mod12(interval) == 0 {
			x0, x1, r := float64(x+6), float64(x+cell-6), math.Min(t.Radius, 11)
			switch t.TabStyle { // marked as the chosen tab is, where that is an outline
			case "outline":
				ring(img, x0, top, x1, bottom, r, 1.5, t.Accent)
			case "glow":
				glow(img, x0, top, x1, bottom, r, t.Accent, 0.55)
				outline(img, x0, top, x1, bottom, r, t.stroke(), t.Accent, mix(t.BgFrom, t.Accent, 0.22*t.stroke()/1.5))
				ink = t.OnAccent
			default:
				p.block(x0, top, x1, bottom, r, image.NewUniform(t.Accent))
				ink = t.OnAccent
			}
		}
		note.centred(img, ink, x, cell, note.baseline(top, bottom), 0, names[mod12(root+interval)])
		x += cell
	}

	label, small := t.label(), t.small()
	word := func(col, top int, text string, c color.RGBA) {
		label.centred(img, c, col*columnWidth, columnWidth, label.baseline(top+4, top+26), 6, text)
	}
	caption := func(col, y int, text string) {
		small.centred(img, t.Muted, col*columnWidth, columnWidth, small.baseline(y, y+14), 4, text)
	}
	word(6, 0, layoutLabels[s.Layout], t.Text)
	caption(6, 33, "Layout")
	if s.Layout == "piano" { // a keyboard has its rows where they are
		word(6, lowerTabs, "–", t.Muted)
	} else {
		word(6, lowerTabs, rowsLabels[s.Rows], t.Text)
	}
	caption(6, 109, "Rows")
	// The neighbouring scales are in the smaller type: some have long names.
	for _, n := range []struct {
		top  int
		name string
	}{{0, s.Scale.Prev}, {lowerTabs, s.Scale.Next}} {
		small.centred(img, t.Muted, 7*columnWidth, columnWidth, small.baseline(n.top+4, n.top+26), 3, n.name)
	}
	mid := float64(7*columnWidth + columnWidth/2)
	arrow(img, mid, 34, 9, true, t.Muted)
	arrow(img, mid, 115, 9, false, t.Muted)
	// Between them: where the pads start, which the Octave buttons move.
	uncased(small).centred(img, t.Muted, 6*columnWidth, 2*columnWidth, small.baseline(62, 92), 8,
		small.shaped("Pads from ")+noteName(names, s.KeyBase))

	if t.Dividers {
		fill(img, 0, topHeight, displayWidth, topHeight+1, t.Faint)
		fill(img, 6*columnWidth, topHeight+7, 6*columnWidth+1, flagBottom+1, t.Faint)
	}
}

// menuPage is the picture while a choice is open: each thing to choose over the upper button
// that takes it, and across the middle what is being chosen and how to leave.
func (p *painter) menuPage() {
	t, m, img := p.t, p.s.Menu, p.img
	label := t.label()
	for col, item := range m.Items {
		if col < columns && item != "" {
			p.text(label, t.Text, col*columnWidth, columnWidth, label.baseline(4, 26), 8, item)
		}
	}
	if m.List != nil || m.Mirror != "" {
		p.listPage()
		return
	}
	big := style{face(t.Bold, math.Max(t.ValueSize, t.ReadingSize)), t.Spacing, ""}
	big.centred(img, t.Text, 0, displayWidth, big.baseline(52, 100), 24, m.Title)
	small := t.small()
	small.centred(img, t.Muted, 0, displayWidth, small.baseline(112, 136), 8, m.Hint)
	if t.Dividers {
		fill(img, 0, topHeight, displayWidth, topHeight+1, t.Faint)
	}
}

// Where a list page has its list: between a margin on the left (what the list is of) and one
// on the right (what turns it), under the names over the upper buttons.
const (
	listLeft, listRight = 150, 810
	listTop, listBottom = 34, 158
)

// mirrorBand is the part of the MPC's screen to show on a list page with Mirror, already the
// size of the list (mirror.go); nil while there is none. The helper's loop sets it.
var mirrorBand *image.RGBA

// listPage is menuPage's picture for a menu with a list: the list in the middle, with the
// chosen name in the centre. The script's own names are drawn here; the MPC's list of plugins
// is the MPC's own picture of it.
func (p *painter) listPage() {
	t, m, img := p.t, p.s.Menu, p.img
	label, small := t.label(), t.small()
	label.centred(img, t.Text, 0, listLeft, label.baseline(72, 94), 8, m.Title)
	uncased(small).centred(img, t.Muted, 0, listLeft, small.baseline(98, 114), 8, m.Hint)
	for i, line := range m.Side {
		y := 78 + 16*i
		small.centred(img, t.Muted, listRight, displayWidth-listRight, small.baseline(y, y+16), 8, line)
	}
	if t.Dividers {
		fill(img, 0, topHeight, displayWidth, topHeight+1, t.Faint)
	}
	const width = listRight - listLeft
	switch {
	case m.List != nil && len(m.List.Rows) > 0:
		names := uncased(label)
		height := (listBottom - listTop) / len(m.List.Rows)
		for i, name := range m.List.Rows {
			y0 := listTop + i*height
			y1 := y0 + height - 2
			ink := t.Muted
			if i == m.List.At {
				p.block(listLeft, float64(y0), listRight, float64(y1), math.Min(t.Radius, 8), image.NewUniform(t.Accent))
				ink = t.OnAccent
			}
			names.draw(img, ink, listLeft+14, names.baseline(y0, y1), names.fit(name, width-28))
		}
	case m.Mirror != "" && mirrorBand != nil:
		draw.Draw(img, image.Rect(listLeft, listTop, listRight, listBottom), mirrorBand, image.Point{}, draw.Src)
	case m.Mirror != "":
		small.centred(img, t.Muted, listLeft, width, small.baseline(84, 108), 8, "The list is on the MPC's screen")
	}
}

// tab draws one name over a button: in the top strip, or `top` pixels lower. The chosen one
// stands out.
func (p *painter) tab(st style, i, top int, label string, chosen bool) {
	t := p.t
	x := i * columnWidth
	if !chosen {
		p.text(st, t.Muted, x, columnWidth, st.baseline(top+4, top+26), 8, label)
		return
	}
	x, top = x+t.Jog, top+t.Jog
	y := st.baseline(top+4, top+26)
	x0, x1 := float64(x+5), float64(x+columnWidth-5)
	y0, y1 := float64(top+4), float64(top+26)
	switch t.TabStyle {
	case "underline":
		at, w := p.text(st, t.Text, x, columnWidth, y, 8, label)
		roundRect(p.img, float64(at-3), y1, float64(at+w+3), y1+2, 1, image.NewUniform(t.Accent))
	case "glow":
		glow(p.img, x0+1, y0+1, x1-1, y1-1, t.Radius, t.Accent, 0.55)
		// A thinner line has less of its colour inside it.
		outline(p.img, x0+1, y0+1, x1-1, y1-1, t.Radius, t.stroke(), t.Accent, mix(t.BgFrom, t.Accent, 0.22*t.stroke()/1.5))
		p.text(st, t.OnAccent, x, columnWidth, y, 12, label)
	case "outline":
		ring(p.img, x0, y0, x1, y1, t.Radius, 1.5, t.Accent)
		p.text(st, t.Text, x, columnWidth, y, 12, label)
	case "ramp":
		roundRect(p.img, x0, y0, x1, y1, t.Radius, ramp{int(x0), int(x1), t.Ramp})
		p.text(st, t.OnAccent, x, columnWidth, y, 12, label)
	default: // fill
		p.block(x0, y0, x1, y1, t.Radius, image.NewUniform(t.Accent))
		p.text(st, t.OnAccent, x, columnWidth, y, 12, label)
	}
}

// status fills column 8 of the top strip: the tempo, with a sign while playing or recording,
// and what the pads are.
func (p *painter) status() {
	t, s, st := p.t, p.s, p.t.tempo()
	x := 7 * columnWidth
	tempo := "–"
	if s.BPM != nil {
		tempo = strconv.FormatFloat(*s.BPM, 'f', 1, 64)
	}
	const sign, gap = 9, 5
	y := st.baseline(1, 16)
	w := st.width(tempo)
	switch {
	case s.Recording || s.Overdub:
		at := x + (columnWidth-w-sign-gap)/2
		disc(p.img, float64(at)+sign/2.0, 8.5, sign/2.0, t.Record)
		st.draw(p.img, t.Record, at+sign+gap, y, tempo)
	case s.Playing:
		at := x + (columnWidth-w-sign-gap)/2
		triangle(p.img, float64(at), 4, sign, t.Play)
		st.draw(p.img, t.Play, at+sign+gap, y, tempo)
	default:
		st.draw(p.img, t.Text, x+(columnWidth-w)/2, y, tempo)
	}
	small := t.small()
	pads := small.shaped(padLabels[s.Pads])
	if s.Pads == "keys" && s.Scale != nil {
		pads = scaleTitle(s, t)
	} else if s.Pads == "keys" {
		pads = small.shaped("Keys from ") + noteName(flatNames, s.KeyBase)
	}
	uncased(small).centred(p.img, t.Muted, x, columnWidth, small.baseline(16, 29), 4, pads)
}

// value draws what one encoder is on: a number and a bar, or a Q-Link's name and value.
func (p *painter) value(col int, v *Value, colour color.RGBA) {
	t, img := p.t, p.img
	x := col * columnWidth
	if v.QLink {
		small := t.small()
		p.text(small, t.Muted, x, columnWidth, small.baseline(42, 58), 6, v.Name)
		reading := t.reading()
		p.text(reading, t.Text, x, columnWidth, reading.baseline(62, 94), 6, v.Text)
		return
	}
	position := math.Max(0, math.Min(1, v.Position))
	pan := p.s.Encoders == "pan"
	// The lit part of the bar, as fractions of its length: from the left, or for pan from the
	// middle.
	from, to := 0.0, position
	if pan {
		from, to = math.Min(0.5, position), math.Max(0.5, position)
	}
	number := valueText(p.s.Encoders, position)
	st := t.value()

	switch t.BarStyle {
	case "arc":
		// A knob: three quarters of a circle, open at the bottom.
		const radius, start, sweep = 27.0, 135.0, 270.0
		thickness := 3.0
		if t.BarHeight > 0 {
			thickness = t.BarHeight
		}
		cx, cy := float64(x)+columnWidth/2, 69.0
		arc(img, cx, cy, radius, thickness, start, start+sweep, t.Faint)
		if to-from > 0.004 {
			arc(img, cx, cy, radius, thickness, start+sweep*from, start+sweep*to, colour)
		}
		mx, my := polar(cx, cy, radius, start+sweep*position)
		if t.Orb.A != 0 { // a small world on its orbit
			disc(img, mx, my, thickness/2+3.5, t.BgFrom)
			disc(img, mx, my, thickness/2+2, t.Orb)
		} else if pan || position == 0 {
			disc(img, mx, my, thickness/2+1.5, t.Text)
		}
		st.centred(img, t.Text, x, columnWidth, st.baseline(int(cy)-12, int(cy)+12), 30, number)
		return
	case "meter":
		p.meter(x, position, number, colour)
		return
	case "dial":
		p.dial(x, from, to, position, number, colour)
		return
	case "ridges":
		p.ridges(col, position, pan, number)
		return
	}

	if y := st.baseline(valueTop, 76); t.Wobble {
		p.wobble(st, col, x, columnWidth, y, number)
	} else {
		p.text(st, t.Text, x, columnWidth, y, 6, number)
	}
	x0, x1 := float64(x+14), float64(x+columnWidth-14)
	width := x1 - x0
	a, b := x0+from*width, x0+to*width
	lit := to-from > 0.004
	thick := t.BarHeight // of the round and glow bars, about the same middle line
	if thick == 0 {
		thick = 8
	}
	y0, y1 := float64(barTop)+4-thick/2, float64(barTop)+4+thick/2
	switch t.BarStyle {
	case "segments", "blocks":
		count, w, gap := 12, 6, 2
		if t.BarStyle == "blocks" {
			count, w, gap = 10, 7, 2
		}
		start := x + (columnWidth-count*w-(count-1)*gap)/2
		lo, hi := int(math.Round(from*float64(count))), int(math.Round(to*float64(count)))
		for i := 0; i < count; i++ {
			c := t.Faint
			if i >= lo && i < hi {
				c = colour
				if t.BarStyle == "segments" && !pan && i >= count-2 {
					c = t.Record // the top of a level meter runs hot
				}
			}
			fill(img, start+i*(w+gap), barTop-2, start+i*(w+gap)+w, barTop+10, c)
		}
	case "glow":
		roundRect(img, x0, y0, x1, y1, thick/2, image.NewUniform(t.Faint))
		if lit {
			src := ramp{int(x0), int(x1), t.Ramp}
			glow(img, a, y0, b, y1, thick/2, mix(src.At(int(a), 0).(color.RGBA), src.At(int(b), 0).(color.RGBA), 0.5), 0.5)
			roundRect(img, a, y0, b, y1, thick/2, src)
		}
	case "ramp":
		roundRect(img, x0, y0-1, x1, y1+1, thick/2+1, image.NewUniform(t.Faint))
		if lit {
			roundRect(img, a, y0-1, b, y1+1, thick/2+1, ramp{int(x0), int(x1), t.Ramp})
		}
	case "zigzag": // a chevron line, dark where it isn't lit
		mid := float64(barTop) + 4
		zigzag(img, x0, x0, x1, mid, 3, 10, 2, t.Faint)
		if lit {
			zigzag(img, x0, a, b, mid, 3, 10, 2, colour)
		}
	case "hairline":
		fill(img, int(x0), barTop+4, int(x1), barTop+5, t.Muted)
		if lit {
			fill(img, int(a), barTop+3, int(b), barTop+6, colour)
		}
		disc(img, x0+position*width, float64(barTop)+4.5, 5, t.Accent)
	case "slab": // a box with a border, filled as far as the value
		trough, o := t.Faint, t.Outline
		if t.Light {
			trough = rgb(0xffffff)
		}
		p.block(x0, barTop-3, x1, barTop+11, 0, image.NewUniform(trough))
		if lit {
			inside := width - 2*o
			fill(img, int(math.Round(x0+o+from*inside)), barTop-3+int(o), int(math.Round(x0+o+to*inside)), barTop+11-int(o), colour)
		}
	case "rule": // a thick rule on a thin one
		fill(img, int(x0), barTop+8, int(x1), barTop+9, t.Text)
		if lit {
			fill(img, int(math.Round(a)), barTop, int(math.Round(b)), barTop+9, colour)
		}
	case "barcode": // each column its own code; the bars are lit as far as the value
		for at := int(x0); at < int(x1); {
			w := 1 + int(noise(col, at, 21)*3)
			c := t.Faint
			if mid := (float64(at) + float64(w)/2 - x0) / width; lit && mid >= from && mid <= to {
				c = colour
			}
			fill(img, at, barTop-2, min(at+w, int(x1)), barTop+10, c)
			at += w + 1 + int(noise(col, at, 22)*2)
		}
	case "dots":
		p.dots(x0, x1, from, to, colour)
	case "ruler":
		p.ruler(x0, x1, a, b, x0+position*width, lit, colour)
	default: // round
		roundRect(img, x0, y0, x1, y1, thick/2, image.NewUniform(t.Faint))
		if lit {
			roundRect(img, a, y0, b, y1, thick/2, image.NewUniform(colour))
		}
	}
	if pan && t.BarStyle != "segments" && t.BarStyle != "blocks" && t.BarStyle != "barcode" {
		mid := x + columnWidth/2
		fill(img, mid-1, barTop-3, mid+1, barTop+11, t.Text)
	}
}

// flags shows mute, solo and record arm above the track's name.
func (p *painter) flags(col int, tr *Track) {
	t, st := p.t, p.t.flag()
	type flag struct {
		on    bool
		label string
		c     color.RGBA
	}
	all := []flag{{tr.Mute, "M", t.Mute}, {tr.Solo, "S", t.Solo}, {tr.Arm, "R", t.Record}}
	const w, gap = 20, 4
	n := 0
	for _, f := range all {
		if f.on {
			n++
		}
	}
	at := col*columnWidth + (columnWidth-n*w-(n-1)*gap)/2
	if t.Align == "left" {
		at = col*columnWidth + 14
	}
	for _, f := range all {
		if !f.on {
			continue
		}
		p.block(float64(at), flagTop, float64(at+w), flagBottom, math.Min(t.Radius, 4), image.NewUniform(f.c))
		st.centred(p.img, readableOn(f.c), at, w, st.baseline(flagTop, flagBottom), 0, f.label)
		at += w + gap
	}
}

// track draws the name under a column; the current track stands out.
func (p *painter) track(col int, tr *Track, colour color.RGBA) {
	t, img, st := p.t, p.img, p.t.name()
	x, top, bottom := col*columnWidth, float64(trackTop), float64(trackBottom)
	if tr.Current { // out of line, in a theme that does that
		x, top, bottom = x+t.Jog, top-float64(t.Jog), bottom-float64(t.Jog)
	}
	x0, x1 := float64(x+4), float64(x+columnWidth-4)
	y := st.baseline(int(top), int(bottom))
	ink := t.Text
	mark := t.Mark
	pad := 10
	switch t.TrackStyle {
	case "invert":
		if tr.Current {
			p.block(x0, top, x1, bottom, t.Radius, image.NewUniform(t.Text))
			ink = t.BgTo
		}
	case "underline", "rule":
		if tr.Current {
			if t.TrackStyle == "underline" {
				roundRect(img, x0, trackTop, x1, trackBottom, t.Radius, image.NewUniform(faded(colour, 0.2)))
			}
			fill(img, x+4, trackBottom-3, x+columnWidth-4, trackBottom, colour)
		} else {
			ink = t.Muted
			fill(img, x+4, trackBottom-1, x+columnWidth-4, trackBottom, mix(t.BgTo, colour, 0.7))
		}
	case "glow":
		if tr.Current {
			glow(img, x0+2, trackTop+3, x1-2, trackBottom-3, t.Radius, colour, 0.6)
			outline(img, x0+2, trackTop+3, x1-2, trackBottom-3, t.Radius, t.stroke(), colour, mix(t.BgFrom, colour, 0.25*t.stroke()/1.5))
			pad = 14
		} else {
			ink = mix(colour, t.Text, 0.25)
		}
	case "outline":
		if tr.Current {
			ring(img, x0, top, x1, bottom, t.Radius, 1.5, colour)
			mark, pad = "none", 12
		}
	case "bracket": // held by its corners, as in a viewfinder
		if tr.Current {
			const arm, thick = 9, 2
			a, b, c, d := x+4, x+columnWidth-4, trackTop, trackBottom
			for _, at := range [][4]int{
				{a, c, a + arm, c + thick}, {a, c, a + thick, c + arm}, {b - arm, c, b, c + thick}, {b - thick, c, b, c + arm},
				{a, d - thick, a + arm, d}, {a, d - arm, a + thick, d}, {b - arm, d - thick, b, d}, {b - thick, d - arm, b, d},
			} {
				fill(img, at[0], at[1], at[2], at[3], t.Accent)
			}
			pad = 14
		} else {
			ink = t.Muted
		}
	default: // fill
		if tr.Current {
			p.block(x0, top, x1, bottom, t.Radius, image.NewUniform(colour))
			ink, mark = readableOn(colour), "none"
			pad = 12
		}
	}
	switch mark {
	case "top":
		y += 2
		roundRect(img, x0+float64(pad)-4, trackTop, x1-float64(pad)+4, trackTop+3, 1.5, image.NewUniform(colour))
	case "fade": // a line in the track's colour that fades, from its middle, into what is behind it
		y += 2
		a, b := x+4+pad-4, x+columnWidth-4-pad+4
		behind := img.RGBAAt(x+columnWidth/2, trackTop+1) // the ground, or the current track's box
		roundRect(img, float64(a), trackTop, float64(b), trackTop+3, 0, ramp{a, b, []color.RGBA{behind, colour, behind}})
	case "bottom":
		roundRect(img, x0+float64(pad)-4, bottom-3, x1-float64(pad)+4, bottom, 1.5, image.NewUniform(colour))
	case "dot":
		const dot = 14 // room for the dot and its gap, left of the name
		name := st.fit(st.shaped(tr.Name), columnWidth-2*pad-dot)
		at := x + (columnWidth-st.width(name)-dot)/2
		disc(img, float64(at)+4.5, float64(trackTop+trackBottom)/2, 4.5, colour)
		st.draw(img, ink, at+dot, y, name)
		return
	}
	at, w := p.text(st, ink, x, columnWidth, y, pad, tr.Name)
	if t.Strike && tr.Mute {
		mid := y - st.capitals()/2
		fill(img, at-3, mid-1, at+w+3, mid+1, t.Accent)
	}
}

// banner names the theme across the middle of the picture, for a moment after it changes.
func banner(img *image.RGBA, t *Theme) {
	const w, h = 340, 92
	fill(img, 0, 0, displayWidth, displayHeight, faded(t.BgTo, 0.7))
	x0, y0 := float64(displayWidth-w)/2, float64(displayHeight-h)/2
	radius := math.Min(t.Radius+4, 20)
	outline(img, x0, y0, x0+w, y0+h, radius, 2, t.Accent, mix(t.BgFrom, t.BgTo, 0.5))
	small := t.small()
	small.centred(img, t.Muted, int(x0), w, small.baseline(int(y0)+12, int(y0)+30), 10, "Theme")
	// A long name is set smaller, not cut short; a theme of small type has its name larger.
	size := math.Max(t.ValueSize, 17)
	title := style{face(t.Bold, size), t.Spacing, t.Case}
	for ; size > 12 && title.width(title.shaped(t.Label)) > w-24; size-- {
		title = style{face(t.Bold, size-1), t.Spacing, t.Case}
	}
	title.centred(img, t.Text, int(x0), w, title.baseline(int(y0)+32, int(y0)+h-12), 12, t.Label)
}
