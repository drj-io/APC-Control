// push2-helper runs on the MPC, beside the MPC software, and draws on the Ableton Push 2's
// display, which a controller script cannot reach. The Push 2 script writes what there is to
// show to a file (see state.go); this program draws it. For one page it also reads the MPC's own
// screen, to show a part of it on the Push (mirror.go).
//
//	push2-helper run [-theme NAME] [-state FILE] [-settings FILE]
//	                                                     draw the state on the display, until stopped
//	push2-helper render -png OUT [-theme NAME] [-banner] [-glitch N] [-state FILE]
//	                                                     draw it into a PNG (on any computer)
//	push2-helper themes -out DIR [-state FILE]           one PNG per theme, and all.png with all
//	                                                     (<theme>-scale.png and all-scale.png
//	                                                     for a state with the scale page open)
//	push2-helper testpattern [-seconds N]                colour bars, to check the display itself
//	push2-helper mirror -png OUT [-list NAME]            the part of the MPC's screen that a list
//	                                                     page would show now, into a PNG (on the MPC)
//
// -theme picks the look whatever the script asks for; without it the script's theme is used.
// -settings is the script's settings.txt, where run saves the theme and the keys chosen on the
// Push ("" for nowhere).
package main

import (
	"flag"
	"fmt"
	"image"
	"image/color"
	"image/draw"
	"image/png"
	"os"
	"os/signal"
	"path/filepath"
	"strings"
	"syscall"
	"time"
)

const defaultState = "/tmp/push2-display.json"

func main() {
	if len(os.Args) < 2 {
		usage()
	}
	flags := flag.NewFlagSet(os.Args[1], flag.ExitOnError)
	state := flags.String("state", defaultState, "the file the Push 2 script writes")
	out := flags.String("png", "", "render: the PNG file to write")
	dir := flags.String("out", "", "themes: the folder to write the pictures into")
	theme := flags.String("theme", "", "the look to use, whatever the script asks for ("+themeNames()+")")
	settings := flags.String("settings", defaultSettings, "run: the script's settings.txt, where the theme and keys chosen on the Push are saved")
	named := flags.Bool("banner", false, "render: with the theme's name across the picture, as shown when it changes")
	glitched := flags.Int64("glitch", 0, "render: glitched, as some themes are now and then; the number picks which glitch")
	seconds := flags.Int("seconds", 20, "testpattern: how long to show it")
	list := flags.String("list", "plugins", "mirror: which list on the MPC's screen")
	flags.Parse(os.Args[2:])

	if *theme != "" && !knownTheme(*theme) {
		fmt.Fprintf(os.Stderr, "push2-helper: no theme %q; there are: %s\n", *theme, themeNames())
		os.Exit(2)
	}
	var err error
	switch os.Args[1] {
	case "run":
		err = run(*state, *theme, *settings)
	case "render":
		err = renderPNG(*state, *out, *theme, *named, *glitched)
	case "themes":
		err = renderThemes(*state, *dir)
	case "testpattern":
		err = testPattern(time.Duration(*seconds) * time.Second)
	case "mirror":
		err = mirrorPNG(*list, *out)
	default:
		usage()
	}
	if err != nil {
		fmt.Fprintln(os.Stderr, "push2-helper:", err)
		os.Exit(1)
	}
}

func usage() {
	fmt.Fprintln(os.Stderr, "usage: push2-helper run [-theme NAME] [-state FILE] [-settings FILE] |")
	fmt.Fprintln(os.Stderr, "       render -png OUT [-theme NAME] [-banner] [-glitch N] [-state FILE] |")
	fmt.Fprintln(os.Stderr, "       themes -out DIR [-state FILE] | testpattern [-seconds N] |")
	fmt.Fprintln(os.Stderr, "       mirror -png OUT [-list NAME]")
	os.Exit(2)
}

func stopSignal() chan os.Signal {
	stop := make(chan os.Signal, 1)
	signal.Notify(stop, syscall.SIGINT, syscall.SIGTERM)
	return stop
}

const (
	pollEvery   = 25 * time.Millisecond
	bannerFor   = 1500 * time.Millisecond // how long a new theme's name is shown
	resendEvery = 500 * time.Millisecond  // the Push blanks its display after 2 s without a frame
	retryEvery  = time.Second
	wobbleEvery = 90 * time.Millisecond // a theme whose figures move: a new picture this often
	wobbleShare = 8                     // and at most one part in this many of the time spent drawing
)

// wobbleWait is how long to leave a moving picture before the next, given how long one took to
// draw: the helper must never take much of the MPC's processor.
func wobbleWait(took time.Duration) time.Duration {
	return max(wobbleEvery, wobbleShare*took)
}

// run draws the state on the display whenever it changes. It keeps going through the script
// being unloaded (nothing is shown), the Push being unplugged and the MPC software restarting.
func run(statePath, theme, settingsPath string) error {
	stop := stopSignal()
	states := make(chan *State, 16)
	saves := make(chan setting, 4)
	go watchFile(statePath, pollEvery, states)
	go followLog(states, saves)
	fmt.Println("reading", statePath, "and the MPC software's log")

	var (
		d        *display
		state    *State
		pixels   [frameBytes]byte
		dirty    bool
		lastSent time.Time
		lastErr  string
		retryAt  time.Time
		named    time.Time // until when the theme's name is shown
		settings = saver{path: settingsPath}
		glitches = newGlitcher(time.Now().UnixNano())
		started  = time.Now()
		moveAt   time.Time         // a theme whose figures move: when its next picture is due
		mirrored mirror            // the part of the MPC's own screen a page shows (mirror.go)
		played   = startKeyboard() // the keys, as a MIDI keyboard on the MPC (keys.go)
	)
	defer played.stop()
	save := func(force bool) {
		if written, err := settings.flush(time.Now(), force); err != nil {
			fmt.Println("settings:", err)
		} else if written != "" {
			fmt.Printf("saved %s in %s\n", written, settingsPath)
		}
	}
	complain := func(err error) {
		if msg := err.Error(); msg != lastErr {
			lastErr = msg
			fmt.Println(msg)
		}
	}
	defer func() {
		if d != nil {
			d.close()
		}
	}()
	tick := time.NewTicker(pollEvery)
	defer tick.Stop()
	for {
		select {
		case <-stop:
			save(true)
			return nil
		case s := <-states:
			if state != nil && state.Alive && s.Alive && themeFor(s, theme) != themeFor(state, theme) {
				named = time.Now().Add(bannerFor)
			}
			state, dirty = s, true
			played.set(s)
			continue // take everything that is waiting before drawing
		case sv := <-saves:
			if settingsPath != "" {
				settings.add(sv, time.Now())
			}
			continue
		case <-tick.C:
		}
		save(false)
		if !named.IsZero() && time.Now().After(named) {
			named, dirty = time.Time{}, true
		}
		if mirrored.look(state, time.Now()) {
			dirty = true
		}
		if state == nil || !state.Alive {
			if d != nil {
				d.close() // nothing to show: let go of the display, which then goes dark by itself
				d = nil
			}
			continue
		}
		if d == nil {
			if time.Now().Before(retryAt) {
				continue
			}
			var err error
			if d, err = openDisplay(); err != nil {
				complain(err)
				d, retryAt = nil, time.Now().Add(retryEvery)
				continue
			}
			fmt.Println("display:", d.path)
			lastErr, dirty = "", true
		}
		look := themeFor(state, theme)
		glitching, redraw := glitches.step(time.Now(), look.Glitch)
		if redraw || (look.Wobble && !time.Now().Before(moveAt)) {
			dirty = true
		}
		if dirty || time.Since(lastSent) >= resendEvery {
			if dirty {
				began := time.Now()
				frameTime = began.Sub(started).Seconds()
				img := picture(state, look, !named.IsZero())
				if glitching {
					glitch(img, glitches.rng, look)
				}
				encodeFrame(img, &pixels)
				moveAt = began.Add(wobbleWait(time.Since(began)))
			}
			if err := d.sendFrame(&pixels); err != nil {
				complain(err)
				d.close()
				d, retryAt = nil, time.Now().Add(retryEvery)
				continue
			}
			dirty, lastSent = false, time.Now()
		}
	}
}

// themeFor is the look to draw a state in: the one asked for on the command line, else the
// script's, else the default.
func themeFor(s *State, override string) *Theme {
	if override != "" {
		return themeByID(override)
	}
	return themeByID(s.Theme)
}

func themeNames() string {
	names := make([]string, len(themes))
	for i, t := range themes {
		names[i] = t.ID
	}
	return strings.Join(names, ", ")
}

func readState(path string) (*State, error) {
	data, err := os.ReadFile(path)
	if err != nil {
		return nil, err
	}
	return parseState(data)
}

func writePNG(path string, img image.Image) error {
	f, err := os.Create(path)
	if err != nil {
		return err
	}
	if err := png.Encode(f, img); err != nil {
		f.Close()
		return err
	}
	return f.Close()
}

func renderPNG(statePath, out, theme string, named bool, glitched int64) error {
	if out == "" {
		return fmt.Errorf("render needs -png OUT")
	}
	state, err := readState(statePath)
	if err != nil {
		return err
	}
	look := themeFor(state, theme)
	img := picture(state, look, named)
	if glitched != 0 {
		glitch(img, newGlitcher(glitched).rng, look)
	}
	return writePNG(out, img)
}

// mirrorPNG reads the MPC's screen once, as a list page with Mirror does, and writes what the
// page would show: to check on an MPC that the screen can be read and where the list is.
func mirrorPNG(list, out string) error {
	if out == "" {
		return fmt.Errorf("mirror needs -png OUT")
	}
	began := time.Now()
	band, sum, err := readBand(screenLists[list], 0)
	if err != nil {
		return err
	}
	read := time.Now()
	img := scaleBand(band)
	scaled := time.Now()
	if _, _, err := readBand(screenLists[list], sum); err != nil {
		return err
	}
	ms := func(d time.Duration) string { return d.Round(100 * time.Microsecond).String() }
	fmt.Printf("read in %s, scaled in %s; looked at again in %s\n", ms(read.Sub(began)), ms(scaled.Sub(read)), ms(time.Since(scaled)))
	return writePNG(out, img)
}

// renderThemes draws one state in every theme: DIR/<theme>.png for each, and DIR/all.png with
// all of them under one another, each under its name. For a state with the scale page open
// the files are <theme>-scale.png and all-scale.png, so that both can be in one folder.
func renderThemes(statePath, dir string) error {
	if dir == "" {
		return fmt.Errorf("themes needs -out DIR")
	}
	state, err := readState(statePath)
	if err != nil {
		return err
	}
	if err := os.MkdirAll(dir, 0o755); err != nil {
		return err
	}
	suffix := ".png"
	if state.Page == "menu" {
		suffix = "-menu.png"
	} else if state.Page == "scale" {
		suffix = "-scale.png"
	}
	const caption, gap, margin = 26, 14, 16
	sheet := image.NewRGBA(image.Rect(0, 0, displayWidth+2*margin, margin+len(themes)*(caption+displayHeight+gap)-gap+margin))
	fill(sheet, 0, 0, sheet.Bounds().Dx(), sheet.Bounds().Dy(), rgb(0x2b2d31))
	title := style{face("Inter/Inter-Bold.ttf", 15), 0, ""}
	for i, t := range themes {
		img := render(state, t)
		if err := writePNG(filepath.Join(dir, t.ID+suffix), img); err != nil {
			return err
		}
		y := margin + i*(caption+displayHeight+gap)
		title.draw(sheet, rgb(0xe8e9eb), margin, title.baseline(y, y+caption-4), t.Label)
		draw.Draw(sheet, image.Rect(margin, y+caption, margin+displayWidth, y+caption+displayHeight), img, image.Point{}, draw.Src)
	}
	return writePNG(filepath.Join(dir, "all"+suffix), sheet)
}

// testPattern shows a picture that says whether the geometry, the colour order and the frame
// timing are right: a white border, a yellow square in the top-left corner, three bars (red,
// green, blue from left to right), a white line from the top-left to the bottom-right corner,
// and a white stripe that crosses from left to right every two seconds.
func testPattern(duration time.Duration) error {
	d, err := openDisplay()
	if err != nil {
		return err
	}
	defer d.close()
	fmt.Println("display:", d.path)
	stop := stopSignal()

	var pixels [frameBytes]byte
	img := newCanvas()
	frames, start := 0, time.Now()
	third := displayWidth / 3
	for time.Since(start) < duration {
		white := rgb(0xffffff)
		fill(img, 0, 0, third, displayHeight, color.RGBA{255, 0, 0, 255})
		fill(img, third, 0, 2*third, displayHeight, color.RGBA{0, 255, 0, 255})
		fill(img, 2*third, 0, displayWidth, displayHeight, color.RGBA{0, 0, 255, 255})
		for x := 0; x < displayWidth; x++ {
			y := x * displayHeight / displayWidth
			fill(img, x, y-1, x+1, y+2, white)
		}
		sweep := int(time.Since(start).Milliseconds()%2000) * displayWidth / 2000
		fill(img, sweep, 0, sweep+12, displayHeight, white)
		fill(img, 0, 0, displayWidth, 3, white)
		fill(img, 0, displayHeight-3, displayWidth, displayHeight, white)
		fill(img, 0, 0, 3, displayHeight, white)
		fill(img, displayWidth-3, 0, displayWidth, displayHeight, white)
		fill(img, 3, 3, 43, 43, color.RGBA{255, 255, 0, 255})

		encodeFrame(img, &pixels)
		if err := d.sendFrame(&pixels); err != nil {
			return err
		}
		frames++
		select {
		case <-stop: // between frames: the Push is never left with part of one
			return nil
		case <-time.After(100 * time.Millisecond):
		}
	}
	fmt.Printf("%d frames in %.1f s\n", frames, time.Since(start).Seconds())
	return nil
}
