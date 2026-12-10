package main

import (
	"image"
	"strings"
	"testing"
	"time"
)

// The ground of a theme is kept from one picture to the next: it must come out the same, and
// drawing on a picture must not spoil the copy that is kept.
func TestGroundIsKept(t *testing.T) {
	for _, th := range themes {
		first := ground(th)
		fill(first, 0, 0, displayWidth, displayHeight, rgb(0xff00ff))
		again := ground(th)
		groundOf = nil
		fresh := ground(th)
		if differ(again, fresh, fresh.Bounds()) != 0 {
			t.Errorf("%s: the ground that was kept is not the ground", th.ID)
		}
	}
}

// Only a theme with Wobble moves by itself, and only its numbers do.
func TestWobble(t *testing.T) {
	defer func() { frameTime = 0 }()
	var which []string
	s := load(t, "volume.json")
	for _, th := range themes {
		frameTime = 0
		a := render(s, th)
		frameTime = 0.4
		b := render(s, th)
		moved := differ(a, b, a.Bounds())
		if !th.Wobble {
			if moved != 0 {
				t.Errorf("%s: the picture should hold still", th.ID)
			}
			continue
		}
		which = append(which, th.ID)
		numbers := image.Rect(0, valueTop-4, displayWidth, 80)
		if in := differ(a, b, numbers); in < 100 || in != moved {
			t.Errorf("%s: %d pixels moved among the numbers, %d in all", th.ID, in, moved)
		}
		// Never far: a number stays in its column.
		for col := 0; col < columns; col++ {
			if s.Values[col] == nil {
				if differ(a, b, image.Rect(col*columnWidth, 0, (col+1)*columnWidth, displayHeight)) != 0 {
					t.Errorf("%s: column %d has no number to move", th.ID, col+1)
				}
			}
		}
	}
	if got := strings.Join(which, " "); got != "refinement" {
		t.Errorf("only refinement should move, got %q", got)
	}
}

// A moving picture is drawn at most eleven times a second, and less often on a slow machine.
func TestWobbleWait(t *testing.T) {
	if w := wobbleWait(2 * time.Millisecond); w != 90*time.Millisecond {
		t.Errorf("a quick picture: next after %v", w)
	}
	if w := wobbleWait(40 * time.Millisecond); w != 320*time.Millisecond {
		t.Errorf("a slow picture: next after %v", w)
	}
}

// What a theme asks for by name must be something the painter knows.
func TestThemeStyles(t *testing.T) {
	known := map[string]string{
		"TabStyle":   " fill ramp outline underline glow ",
		"BarStyle":   " round arc segments glow blocks hairline ramp zigzag slab rule barcode dots ruler meter dial ridges ",
		"TrackStyle": " fill invert underline rule outline bracket glow ",
		"Mark":       " top fade bottom dot none ",
		"Backdrop":   "  curtain stars orbits halftone figures ",
		"Trim":       "  chevrons triangles hazard ",
		"Notes":      "  ch unit fig roman ",
		"Align":      "  left ",
		"Case":       "  upper lower ",
	}
	for _, th := range themes {
		for field, value := range map[string]string{
			"TabStyle": th.TabStyle, "BarStyle": th.BarStyle, "TrackStyle": th.TrackStyle, "Mark": th.Mark,
			"Backdrop": th.Backdrop, "Trim": th.Trim, "Notes": th.Notes, "Align": th.Align, "Case": th.Case,
		} {
			if !strings.Contains(known[field], " "+value+" ") {
				t.Errorf("%s: no %s %q", th.ID, field, value)
			}
		}
		if th.BarStyle == "slab" && th.Outline == 0 {
			t.Errorf("%s: a slab needs an outline", th.ID)
		}
	}
	for n, want := range map[int]string{1: "I", 4: "IV", 8: "VIII", 9: "IX", 14: "XIV", 40: "XL", 64: "LXIV"} {
		if got := roman(n); got != want {
			t.Errorf("roman(%d) = %s, want %s", n, got, want)
		}
	}
}

// The small marking over a value is only there with a value, and never for a Q-Link.
func TestNotes(t *testing.T) {
	for _, th := range themes {
		if th.Notes == "" {
			continue
		}
		plain := *th
		plain.Notes = ""
		at := image.Rect(2, 31, columnWidth-2, 37) // above where the number and the bar are
		if differ(render(load(t, "volume.json"), th), render(load(t, "volume.json"), &plain), at) == 0 {
			t.Errorf("%s: no marking over the first value", th.ID)
		}
		if differ(render(load(t, "qlinks.json"), th), render(load(t, "qlinks.json"), &plain), image.Rect(0, 0, displayWidth, displayHeight)) != 0 {
			t.Errorf("%s: a Q-Link should have no marking", th.ID)
		}
	}
}
