package main

// The MPC gives a controller script no list of its plugins: their names are on the MPC's own
// screen only. So while the Push 2 script works that list (push2.lua, "Choosing a plugin"), this
// program shows the part of the MPC's screen around the chosen row on the Push: the row, with
// its neighbours above and below.
//
// The screen is read from the display driver (screen_linux.go). It is only read: nothing is
// drawn on it and nothing about the display is changed.

import (
	"errors"
	"fmt"
	"hash/fnv"
	"image"
	"image/color"
	"time"

	xdraw "golang.org/x/image/draw"
)

// The MPC's screen the right way up, as its software draws it.
const screenWidth, screenHeight = 1280, 800

// screenList is a list on the MPC's screen, in pixels of the upright screen. The script names
// the one to show (Menu.Mirror).
type screenList struct {
	area   image.Rectangle // its rows
	probe  int             // x of a line down the list that crosses every row and no text
	row    int             // the height of a row, with the line that divides it from the next
	ground color.RGBA      // what is behind a row that is not the chosen one
}

// "plugins" is the MPC's "New Plugin" window, measured on the MPC XL (MPC OS 3.10.1): the rows
// are from x 211 to 1157, 70 pixels each, and the chosen one is light (199, 205, 225) on a
// ground of (36, 36, 40). The line at x 1140 is right of the names and of the tick.
//
// "files" is the Browser's list of files and folders, measured the same way: rows from x 426
// to 1268 (the scroll bar is right of that) and y 301 to 737, 65 pixels each, on a ground of
// (23, 23, 23). The line at x 432 is left of the rows' icons.
var screenLists = map[string]*screenList{
	"plugins": {area: image.Rect(211, 81, 1158, 728), probe: 1140, row: 70, ground: color.RGBA{36, 36, 40, 255}},
	"files":   {area: image.Rect(426, 301, 1269, 738), probe: 432, row: 65, ground: color.RGBA{23, 23, 23, 255}},
}

// screen is the MPC's screen as the display driver holds it. On the MPC XL that is a picture
// of 800 x 1280 with four bytes to a pixel (blue, green, red and one unused): the upright
// screen turned a quarter turn clockwise.
type screen struct {
	mem           []byte
	width, height int // of the picture in mem
	pitch         int // bytes from one of its lines to the next
	release       func()
}

func (s *screen) close() {
	if s.release != nil {
		s.release()
		s.release = nil
	}
}

// check says whether the picture is laid out the one way this program knows.
func (s *screen) check() error {
	if s.width != screenHeight || s.height != screenWidth || s.pitch < 4*s.width || len(s.mem) < s.pitch*s.height {
		return fmt.Errorf("the MPC's screen is %d x %d here (%d bytes a line, %d in all), not a layout this program knows",
			s.width, s.height, s.pitch, len(s.mem))
	}
	return nil
}

// at is the pixel at (x, y) of the upright screen.
func (s *screen) at(x, y int) color.RGBA {
	o := x*s.pitch + (s.width-1-y)*4
	return color.RGBA{s.mem[o+2], s.mem[o+1], s.mem[o], 255}
}

// column copies the upright screen's column x from y0 up to y1 into buf, and returns it as
// the driver has it: four bytes a pixel, blue first, from the bottom (y1-1) upwards. A column
// of the screen is one unbroken stretch of the driver's memory, which is slow to read in any
// other order.
func (s *screen) column(buf []byte, x, y0, y1 int) []byte {
	from := x*s.pitch + (s.width-y1)*4
	return buf[:copy(buf, s.mem[from:from+(y1-y0)*4])]
}

func apart(a, b color.RGBA) bool {
	d := func(x, y uint8) bool { return x > y+40 || y > x+40 }
	return d(a.R, b.R) || d(a.G, b.G) || d(a.B, b.B)
}

// chosen finds the list's chosen row: the tallest stretch of the probe line that is not the
// ground's colour, if it is about a row tall (the lines between rows are a pixel or two). It
// returns the row's top and the line after its bottom.
func (s *screen) chosen(l *screenList) (top, bottom int, ok bool) {
	line := s.column(make([]byte, l.area.Dy()*4), l.probe, l.area.Min.Y, l.area.Max.Y)
	start := -1
	for y := l.area.Min.Y; y <= l.area.Max.Y; y++ {
		in := false
		if y < l.area.Max.Y {
			o := (l.area.Max.Y - 1 - y) * 4
			in = apart(color.RGBA{line[o+2], line[o+1], line[o], 255}, l.ground)
		}
		if in && start < 0 {
			start = y
		} else if !in && start >= 0 {
			if y-start > bottom-top {
				top, bottom = start, y
			}
			start = -1
		}
	}
	return top, bottom, bottom-top >= l.row/2 && bottom-top <= l.row
}

// top is where a band `height` pixels tall starts that has the chosen row in its middle (the
// list's first row, if no row is chosen: a folder just opened).
func (s *screen) top(l *screenList, height int) int {
	middle := l.area.Min.Y + l.row/2
	if top, bottom, ok := s.chosen(l); ok {
		middle = (top + bottom) / 2
	}
	return middle - height/2
}

// sampleEvery: to see whether a band has changed, one column in this many is read. The
// driver's memory is slow to read (about 10 ms for a whole band on the MPC XL), and a name
// that changes is wider than this.
const sampleEvery = 8

// sample is a number that changes when the band from `from` does: where it is, and what is in
// some of its columns.
func (s *screen) sample(l *screenList, from, height int) uint64 {
	h := fnv.New64a()
	h.Write([]byte{byte(from), byte(from >> 8)})
	y0, y1 := max(from, l.area.Min.Y), min(from+height, l.area.Max.Y)
	buf := make([]byte, max(0, y1-y0)*4)
	for x := l.area.Min.X; x < l.area.Max.X && y1 > y0; x += sampleEvery {
		h.Write(s.column(buf, x, y0, y1))
	}
	return h.Sum64()
}

// band is the part of the list from `from`, `height` pixels tall. Above and below the list it
// is the ground's colour.
func (s *screen) band(l *screenList, from, height int) *image.RGBA {
	width := l.area.Dx()
	out := image.NewRGBA(image.Rect(0, 0, width, height))
	for i := 0; i < len(out.Pix); i += 4 {
		out.Pix[i], out.Pix[i+1], out.Pix[i+2], out.Pix[i+3] = l.ground.R, l.ground.G, l.ground.B, 255
	}
	y0, y1 := max(from, l.area.Min.Y), min(from+height, l.area.Max.Y) // the part of the band inside the list
	buf := make([]byte, max(0, y1-y0)*4)
	for x := 0; x < width && y1 > y0; x++ {
		line := s.column(buf, l.area.Min.X+x, y0, y1)
		for y := y0; y < y1; y++ {
			in, o := (y1-1-y)*4, ((y-from)*width+x)*4
			out.Pix[o], out.Pix[o+1], out.Pix[o+2] = line[in+2], line[in+1], line[in]
		}
	}
	return out
}

// grabScreen is how the screen is read: the display driver on the MPC, something else in a
// test.
var grabScreen = readScreen

// readBand reads the MPC's screen and gives the band of the list around its chosen row, as it
// is there: as wide as the list, and as tall as fits a list page's list at that width. With
// it comes its sample; if that is `last`, the band has not changed and is not read (nil).
func readBand(l *screenList, last uint64) (*image.RGBA, uint64, error) {
	if l == nil {
		return nil, 0, errors.New("the script asks for a list on the MPC's screen that this program doesn't know")
	}
	s, err := grabScreen()
	if err != nil {
		return nil, 0, err
	}
	defer s.close()
	if err := s.check(); err != nil {
		return nil, 0, err
	}
	height := (listBottom - listTop) * l.area.Dx() / (listRight - listLeft)
	from := s.top(l, height)
	sum := s.sample(l, from, height)
	if sum == last {
		return nil, sum, nil
	}
	return s.band(l, from, height), sum, nil
}

// scaleBand makes a band the size of a list page's list.
func scaleBand(band *image.RGBA) *image.RGBA {
	out := image.NewRGBA(image.Rect(0, 0, listRight-listLeft, listBottom-listTop))
	xdraw.BiLinear.Scale(out, out.Bounds(), band, band.Bounds(), xdraw.Src, nil)
	return out
}

const (
	mirrorEvery = 120 * time.Millisecond // how often the MPC's screen is looked at while it is shown
	mirrorRetry = 2 * time.Second        // and how long after it could not be read
)

// mirror keeps mirrorBand, the picture a list page with Mirror draws, up to date.
type mirror struct {
	next   time.Time
	sum    uint64
	failed string
}

// look reads the screen again if it is time to, for the list the state asks for (none: the
// picture is dropped). It says whether the page has to be drawn again.
func (m *mirror) look(s *State, now time.Time) bool {
	if s == nil || !s.Alive || s.Page != "menu" || s.Menu == nil || s.Menu.Mirror == "" {
		was := mirrorBand != nil
		mirrorBand, m.next, m.sum = nil, time.Time{}, 0
		return was
	}
	if now.Before(m.next) {
		return false
	}
	last := m.sum
	if mirrorBand == nil {
		last = 0
	}
	band, sum, err := readBand(screenLists[s.Menu.Mirror], last)
	if err != nil {
		if msg := err.Error(); msg != m.failed {
			m.failed = msg
			fmt.Println("the MPC's screen:", msg)
		}
		was := mirrorBand != nil
		mirrorBand, m.next, m.sum = nil, now.Add(mirrorRetry), 0
		return was
	}
	m.failed, m.next = "", now.Add(mirrorEvery)
	if band == nil {
		return false
	}
	mirrorBand, m.sum = scaleBand(band), sum
	return true
}
