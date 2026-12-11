package main

import (
	"errors"
	"image"
	"image/color"
	"testing"
	"time"
)

// fakeScreen is the MPC's screen as the display driver holds it (a quarter turn clockwise,
// blue first), with the plugin list on it: `chosen` is the top of the chosen row (none if
// negative), and there is one red pixel at mark.
func fakeScreen(chosen int, mark image.Point) *screen {
	const pitch = screenHeight*4 + 64 // lines are longer than their pixels, as they may be
	s := &screen{mem: make([]byte, pitch*screenWidth), width: screenHeight, height: screenWidth, pitch: pitch}
	set := func(x, y int, c color.RGBA) {
		o := x*pitch + (screenHeight-1-y)*4
		s.mem[o], s.mem[o+1], s.mem[o+2] = c.B, c.G, c.R
	}
	l := screenLists["plugins"]
	for y := 0; y < screenHeight; y++ {
		for x := 0; x < screenWidth; x++ {
			c := color.RGBA{23, 23, 23, 255} // the title bar and what is around the window
			switch {
			case !image.Pt(x, y).In(l.area):
			case chosen >= 0 && y >= chosen && y < chosen+l.row-1:
				c = color.RGBA{199, 205, 225, 255}
			case (y-99)%l.row == l.row-1:
				c = color.RGBA{60, 60, 66, 255} // the line between two rows
			default:
				c = l.ground
			}
			set(x, y, c)
		}
	}
	set(mark.X, mark.Y, color.RGBA{255, 0, 0, 255})
	return s
}

func TestScreenTheRightWayUp(t *testing.T) {
	l := screenLists["plugins"]
	s := fakeScreen(449, image.Pt(300, 480))
	if err := s.check(); err != nil {
		t.Fatal(err)
	}
	if got := s.at(300, 480); got != (color.RGBA{255, 0, 0, 255}) {
		t.Errorf("the marked pixel reads %v", got)
	}
	if got := s.at(300, 481); got != (color.RGBA{199, 205, 225, 255}) {
		t.Errorf("the pixel under it reads %v", got)
	}
	top, bottom, ok := s.chosen(l)
	if !ok || top != 449 || bottom != 518 {
		t.Errorf("the chosen row: %d to %d (%v), want 449 to 518", top, bottom, ok)
	}

	// The band has the chosen row in its middle, and what is around it where it is.
	const height = 178
	band := s.band(l, s.top(l, height), height)
	if band.Bounds().Dx() != l.area.Dx() || band.Bounds().Dy() != height {
		t.Fatalf("the band is %v", band.Bounds())
	}
	from := (449+518)/2 - height/2
	if got := band.RGBAAt(300-l.area.Min.X, 480-from); got != (color.RGBA{255, 0, 0, 255}) {
		t.Errorf("the marked pixel is not where it should be in the band: %v", got)
	}
	for _, c := range []struct {
		y    int
		want color.RGBA
		what string
	}{{height / 2, color.RGBA{199, 205, 225, 255}, "the middle"}, {4, l.ground, "the row above"}, {height - 5, l.ground, "the row below"}} {
		if got := band.RGBAAt(40, c.y); got != c.want {
			t.Errorf("%s of the band is %v, want %v", c.what, got, c.want)
		}
	}

	// The first row chosen: above the list the band is the list's ground, not the title bar.
	first := fakeScreen(99, image.Pt(0, 0))
	band = first.band(l, first.top(l, height), height)
	if got := band.RGBAAt(40, 2); got != l.ground {
		t.Errorf("above the list the band is %v", got)
	}
	if got := band.RGBAAt(40, height/2); got != (color.RGBA{199, 205, 225, 255}) {
		t.Errorf("the first row is not in the middle: %v", got)
	}
	// No row chosen: the top of the list, its first row in the middle of the band.
	none := fakeScreen(-1, image.Pt(0, 0))
	if _, _, ok := none.chosen(l); ok {
		t.Error("a row is found where none is chosen")
	}
	if got, want := none.top(l, height), l.area.Min.Y+l.row/2-height/2; got != want {
		t.Errorf("without a chosen row the band starts at %d, want %d", got, want)
	}
	// Every list this program knows fits the screen, and its line is inside it.
	for name, l := range screenLists {
		if !l.area.In(image.Rect(0, 0, screenWidth, screenHeight)) || l.probe < l.area.Min.X || l.probe >= l.area.Max.X || l.row <= 0 {
			t.Errorf("the list %q is not on the screen: %+v", name, *l)
		}
	}
	if got := none.band(l, none.top(l, height), height).RGBAAt(40, 10); got != l.ground {
		t.Errorf("without a chosen row the band is %v", got)
	}

	// A screen laid out another way is refused, not misread.
	other := &screen{mem: make([]byte, screenWidth*screenHeight*4), width: screenWidth, height: screenHeight, pitch: screenWidth * 4}
	if other.check() == nil {
		t.Error("an upright picture should be refused: it has not been seen on an MPC")
	}
	short := &screen{mem: make([]byte, 100), width: screenHeight, height: screenWidth, pitch: screenHeight * 4}
	if short.check() == nil {
		t.Error("a picture with too little memory should be refused")
	}
}

// The helper's loop: the screen is looked at while a page shows it, no more often than it
// should be, and the page is drawn again only when what it shows has changed.
func TestMirror(t *testing.T) {
	defer func(was func() (*screen, error)) { grabScreen, mirrorBand = was, nil }(grabScreen)
	reads, chosen, closed := 0, 449, 0
	var fail error
	grabScreen = func() (*screen, error) {
		reads++
		if fail != nil {
			return nil, fail
		}
		s := fakeScreen(chosen, image.Pt(0, 0))
		s.release = func() { closed++ }
		return s, nil
	}
	var m mirror
	now := time.Unix(1000, 0)
	plugins, presets := load(t, "plugins.json"), load(t, "presets.json")

	if m.look(presets, now) || reads != 0 || mirrorBand != nil {
		t.Fatal("a page that shows nothing of the MPC's screen should not read it")
	}
	if !m.look(plugins, now) || reads != 1 || mirrorBand == nil {
		t.Fatalf("the plugin list should be read at once (reads: %d)", reads)
	}
	if b := mirrorBand.Bounds(); b.Dx() != listRight-listLeft || b.Dy() != listBottom-listTop {
		t.Errorf("the picture is %v, not the size of the list", b)
	}
	if got := mirrorBand.RGBAAt(100, (listBottom-listTop)/2); got != (color.RGBA{199, 205, 225, 255}) {
		t.Errorf("the chosen row is not in the middle of the picture: %v", got)
	}
	if m.look(plugins, now.Add(mirrorEvery/2)) || reads != 1 {
		t.Error("it should not be read again so soon")
	}
	now = now.Add(mirrorEvery)
	if m.look(plugins, now) || reads != 2 {
		t.Errorf("read again after a while, and nothing has changed (reads: %d)", reads)
	}
	chosen = -1
	now = now.Add(mirrorEvery)
	if !m.look(plugins, now) {
		t.Error("a change on the MPC's screen should be drawn")
	}
	if closed != reads {
		t.Errorf("%d pictures read, %d let go of", reads, closed)
	}

	// It can't be read: the page says so (see TestListPages), and it is tried again later.
	fail = errors.New("no such device")
	now = now.Add(mirrorEvery)
	if !m.look(plugins, now) || mirrorBand != nil {
		t.Error("a screen that can't be read: the picture should go")
	}
	before := reads
	if m.look(plugins, now.Add(mirrorRetry/2)) || reads != before {
		t.Error("it should not be tried again so soon")
	}
	fail = nil
	if !m.look(plugins, now.Add(mirrorRetry)) || mirrorBand == nil {
		t.Error("it should be tried again after a while")
	}
	// The page is left: the picture is dropped.
	if !m.look(presets, now) || mirrorBand != nil {
		t.Error("leaving the page should drop the picture")
	}
	unknown := *plugins
	unknown.Menu = &Menu{Title: "Files", Mirror: "browser"}
	if m.look(&unknown, now) || mirrorBand != nil {
		t.Error("a list this program doesn't know shows nothing")
	}
	if m.look(nil, now) {
		t.Error("no state: nothing to draw")
	}
}

// The list pages in every theme: the presets as a list with the chosen one marked, the plugins
// as the MPC's own picture, and the buttons' names over the buttons as on any menu.
func TestListPages(t *testing.T) {
	defer func() { mirrorBand = nil }()
	list := image.Rect(listLeft, listTop, listRight, listBottom)
	presets, plugins := load(t, "presets.json"), load(t, "plugins.json")
	band := image.NewRGBA(image.Rect(0, 0, list.Dx(), list.Dy()))
	for i := range band.Pix {
		band.Pix[i] = uint8(40 + i%4*50)
	}
	for _, th := range themes {
		mirrorBand = nil
		img := render(presets, th)
		blank := *presets
		blank.Menu = &Menu{}
		empty := render(&blank, th)
		for col, item := range presets.Menu.Items {
			box := image.Rect(col*columnWidth+2, 2, (col+1)*columnWidth-2, 28)
			if got := differ(img, empty, box); (got > 0) != (item != "") {
				t.Errorf("%s: column %d (%q): %d pixels drawn", th.ID, col+1, item, got)
			}
		}
		if differ(img, empty, image.Rect(0, 60, listLeft, 120)) < 60 {
			t.Errorf("%s: the title is missing from the left margin", th.ID)
		}
		if differ(img, empty, image.Rect(listRight, 60, displayWidth, 120)) < 60 {
			t.Errorf("%s: the right margin is empty", th.ID)
		}
		// The chosen preset is marked, and it is the one the state says.
		other := *presets
		other.Menu = &Menu{Title: "Preset", Items: presets.Menu.Items, List: &List{Rows: presets.Menu.List.Rows, At: 1}}
		rows := list.Dy() / len(presets.Menu.List.Rows)
		changed := render(&other, th)
		for row, want := range []bool{false, true, true, false, false} {
			box := image.Rect(listLeft, listTop+row*rows, listRight, listTop+(row+1)*rows)
			switch row { // a theme's box may reach a little over its edge: the far half of its neighbours
			case 0:
				box.Max.Y -= rows / 2
			case 3:
				box.Min.Y += rows / 2
			}
			if got := differ(img, changed, box); (got > 0) != want {
				t.Errorf("%s: another preset chosen: row %d differs by %d pixels", th.ID, row+1, got)
			}
		}
		// A name too long for the list is cut, not drawn over the margin.
		short := *presets
		short.Menu = &Menu{Title: "Preset", Hint: presets.Menu.Hint, Items: presets.Menu.Items, Side: presets.Menu.Side,
			List: &List{Rows: []string{"Awakening", "Melancholy Octaves", "Glass", "Low Tide", ""}, At: 2}}
		if differ(img, render(&short, th), image.Rect(listRight+12, 0, displayWidth, displayHeight)) != 0 {
			t.Errorf("%s: a long name runs into the right margin", th.ID)
		}
		if differ(img, render(&short, th), image.Rect(listLeft+200, listTop+2*rows, listRight, listTop+3*rows)) == 0 {
			t.Errorf("%s: a long name is not drawn across the list", th.ID)
		}

		// The plugins: without the MPC's picture the page says where the list is; with it, it is shown.
		without := render(plugins, th)
		if differ(without, empty, list) < 100 {
			t.Errorf("%s: nothing says that the list is on the MPC's screen", th.ID)
		}
		mirrorBand = band
		with := render(plugins, th)
		if th.Scanlines == 0 && !th.Glitch {
			for _, at := range []image.Point{{0, 0}, {list.Dx() - 1, list.Dy() - 1}, {321, 77}} {
				if got, want := with.RGBAAt(listLeft+at.X, listTop+at.Y), band.RGBAAt(at.X, at.Y); got != want {
					t.Errorf("%s: the MPC's picture at %v is %v, want %v", th.ID, at, got, want)
				}
			}
		}
		if differ(with, without, image.Rect(0, 0, listLeft, displayHeight)) != 0 || differ(with, without, image.Rect(listRight, 0, displayWidth, displayHeight)) != 0 {
			t.Errorf("%s: the MPC's picture changes something outside the list", th.ID)
		}
	}
}
