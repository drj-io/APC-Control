package main

import (
	"fmt"
	"image"
	"os"
	"regexp"
	"strings"
	"testing"
)

func TestSpelling(t *testing.T) {
	major := []int{0, 2, 4, 5, 7, 9, 11}
	minor := []int{0, 2, 3, 5, 7, 8, 10}
	blues := []int{0, 3, 5, 6, 7, 10}
	for _, c := range []struct {
		what  string
		root  int
		notes []int
		want  string
	}{
		{"C major", 0, major, "C D E F G A B"},
		{"D major", 2, major, "D E F♯ G A B C♯"},
		{"F major", 5, major, "F G A B♭ C D E"},
		{"B major", 11, major, "B C♯ D♯ E F♯ G♯ A♯"},
		{"E flat major", 3, major, "E♭ F G A♭ B♭ C D"},
		{"C minor", 0, minor, "C D E♭ F G A♭ B♭"},
		{"the D flat button's minor is C sharp minor", 1, minor, "C♯ D♯ E F♯ G♯ A B"},
		{"F sharp minor", 6, minor, "F♯ G♯ A B C♯ D E"},
		{"E flat minor", 3, minor, "E♭ F G♭ A♭ B♭ B D♭"},
		{"G flat major", 6, major, "G♭ A♭ B♭ B D♭ E♭ F"},
		{"E flat phrygian dominant", 3, []int{0, 1, 4, 5, 7, 8, 10}, "E♭ E G A♭ B♭ B D♭"},
		{"E minor", 4, minor, "E F♯ G A B C D"},
		{"C blues", 0, blues, "C E♭ F G♭ G B♭"},
		{"chromatic: flats, as on the buttons", 0, []int{0, 1, 2, 3}, "C D♭ D E♭"},
	} {
		names := spelling(c.root, c.notes)
		var got []string
		for _, n := range c.notes {
			got = append(got, names[mod12(c.root+n)])
		}
		if strings.Join(got, " ") != c.want {
			t.Errorf("%s: got %s, want %s", c.what, strings.Join(got, " "), c.want)
		}
	}
	if got := noteName(flatNames, 36) + " " + noteName(flatNames, 99) + " " + noteName(sharpNames, 25); got != "C1 E♭6 C♯0" {
		t.Errorf("note names: %s", got)
	}
}

// The scale page in every theme: each thing is drawn by the button that changes it, and the
// chosen root stands out.
func TestScalePage(t *testing.T) {
	s := load(t, "scale.json")
	box := func(col, top int) image.Rectangle {
		return image.Rect(col*columnWidth+2, top+2, (col+1)*columnWidth-2, top+28)
	}
	for _, th := range themes {
		empty := newCanvas() // the theme's ground with nothing on it
		background(empty, th.BgFrom, th.BgTo, th.BgAcross)
		if th.Scanlines > 0 {
			scanlines(empty, th.Scanlines)
		}
		img := render(s, th)
		if differ(img, render(load(t, "keys.json"), th), img.Bounds()) < 5000 {
			t.Errorf("%s: the scale page should not look like the usual one", th.ID)
		}
		for col := 0; col < columns; col++ {
			for _, top := range []int{0, lowerTabs} {
				if differ(img, empty, box(col, top)) == 0 {
					t.Errorf("%s: nothing by the button of column %d, %d pixels down", th.ID, col+1, top)
				}
			}
		}
		if differ(img, empty, image.Rect(100, 36, 620, 110)) < 300 {
			t.Errorf("%s: the scale's name and notes are missing", th.ID)
		}
		// Root D is the third upper button; with C it is the first, and D is as the others.
		other := *s
		other.Root = 0
		c := render(&other, th)
		if differ(img, c, box(2, 0)) == 0 || differ(img, c, box(0, 0)) == 0 {
			t.Errorf("%s: the chosen root should stand out", th.ID)
		}
		if differ(img, c, box(3, 0)) != 0 || differ(img, c, box(1, lowerTabs)) != 0 {
			t.Errorf("%s: a root that isn't chosen should not change", th.ID)
		}
		// Piano: no row spacing to show.
		piano := *s
		piano.Layout = "piano"
		if differ(img, render(&piano, th), box(6, lowerTabs)) == 0 {
			t.Errorf("%s: the rows should give way to a dash for the piano", th.ID)
		}
		// The usual page names the key where it said where the keys start.
		if differ(render(load(t, "keys.json"), th), render(load(t, "volume.json"), th), image.Rect(7*columnWidth, 16, displayWidth, 30)) == 0 {
			t.Errorf("%s: the usual page should name the key", th.ID)
		}
	}
	// A scale page without a scale (a script from before scales) is the usual page.
	old := load(t, "volume.json")
	old.Page = "scale"
	if differ(render(old, themes[0]), render(load(t, "volume.json"), themes[0]), image.Rect(0, 0, displayWidth, displayHeight)) != 0 {
		t.Error("without a scale the usual page should be drawn")
	}
}

// A flat or sharp sign is drawn in the room that is kept for it.
func TestSigns(t *testing.T) {
	for _, th := range themes {
		for _, st := range []style{th.small(), th.name(), {face(th.Bold, th.ValueSize), 0, ""}} {
			for _, text := range []string{"B♭", "F♯", "♭", "D♭ Dorian"} {
				img := newCanvas()
				st.draw(img, rgb(0xffffff), 20, 100, text)
				w := st.width(text)
				if n := differ(img, newCanvas(), image.Rect(20+w+1, 0, displayWidth, displayHeight)); n > 0 {
					t.Errorf("%s: %q is drawn wider than its width of %d (%d pixels beyond)", th.ID, text, w, n)
				}
			}
			a, b := newCanvas(), newCanvas()
			st.draw(a, rgb(0xffffff), 20, 100, "B♭")
			st.draw(b, rgb(0xffffff), 20, 100, "B")
			if differ(a, b, a.Bounds()) < 4 {
				t.Errorf("%s: the flat sign is not drawn", th.ID)
			}
		}
	}
}

// What the script and the helper must agree on: the root buttons' notes, and the names of the
// layouts and row spacings (which the helper lets through to settings.txt).
func TestKeysAgreeWithScript(t *testing.T) {
	lua, err := os.ReadFile("../push2.lua")
	if err != nil {
		t.Fatal(err)
	}
	find := func(pattern string) string {
		m := regexp.MustCompile(pattern).FindSubmatch(lua)
		if m == nil {
			t.Fatalf("push2.lua: nothing matches %s", pattern)
		}
		return strings.Join(strings.FieldsFunc(string(m[1]), func(r rune) bool { return r == ',' || r == ' ' || r == '"' }), " ")
	}
	list := func(v any) string { return strings.Trim(fmt.Sprint(v), "[]") }
	if got := find(`keys\.BUTTONS = \{ upper = \{([^}]*)\}`); got != list(rootButtons[0]) {
		t.Errorf("upper root buttons: push2.lua has %s, render.go has %s", got, list(rootButtons[0]))
	}
	if got := find(`keys\.BUTTONS = \{[^}]*\}, lower = \{([^}]*)\}`); got != list(rootButtons[1]) {
		t.Errorf("lower root buttons: push2.lua has %s, render.go has %s", got, list(rootButtons[1]))
	}
	if got := find(`local LAYOUTS = \{([^}]*)\}`); got != list(keyLayouts) {
		t.Errorf("layouts: push2.lua has %s, sources.go has %s", got, list(keyLayouts))
	}
	if got := find(`local ROWS = \{([^}]*)\}`); got != list(keyRows) {
		t.Errorf("rows: push2.lua has %s, sources.go has %s", got, list(keyRows))
	}
	if got := find(`local ROOT_NAMES = \{ \[0\] = ([^}]*)\}`); got != strings.ReplaceAll(list(flatNames), "♭", "b") {
		t.Errorf("root names: push2.lua has %s, render.go has %s", got, list(flatNames))
	}
	for _, l := range keyLayouts {
		if layoutLabels[l] == "" {
			t.Errorf("layout %s has no label", l)
		}
	}
	for _, r := range keyRows {
		if rowsLabels[r] == "" {
			t.Errorf("rows %s has no label", r)
		}
	}
	// Every scale's id is one the helper will save.
	ids := regexp.MustCompile(`\{ id = "([^"]+)", label = "[^"]+", 0,`).FindAllSubmatch(lua, -1)
	if len(ids) != 24 {
		t.Errorf("push2.lua should have 24 scales, found %d", len(ids))
	}
	for _, m := range ids {
		if _, ok := saveRequest("push2: @display save scale=" + string(m[1])); !ok {
			t.Errorf("scale %s would not be saved", m[1])
		}
	}
}

// A menu in every theme: each thing to choose is over its button, a button without one has
// nothing over it, and the title is across the middle.
func TestMenuPage(t *testing.T) {
	s := load(t, "menu.json")
	box := func(col int) image.Rectangle {
		return image.Rect(col*columnWidth+2, 2, (col+1)*columnWidth-2, 28)
	}
	for _, th := range themes {
		blank := *s // the same page with nothing to choose and no title
		blank.Menu = &Menu{}
		empty := render(&blank, th)
		img := render(s, th)
		for _, other := range []string{"keys.json", "scale.json"} {
			if differ(img, render(load(t, other), th), img.Bounds()) < 3000 {
				t.Errorf("%s: the menu should not look like %s", th.ID, other)
			}
		}
		for col, item := range s.Menu.Items {
			if got := differ(img, empty, box(col)); (got > 0) != (item != "") {
				t.Errorf("%s: column %d (%q): %d pixels drawn", th.ID, col+1, item, got)
			}
		}
		if differ(img, empty, image.Rect(300, 50, 660, 104)) < 200 {
			t.Errorf("%s: the title is missing", th.ID)
		}
		named := *s
		named.Menu = &Menu{Title: "Add track", Items: []string{"Drum", "Keygroup", "Synth"}}
		if differ(img, render(&named, th), box(2)) == 0 {
			t.Errorf("%s: another name over the third button looks the same", th.ID)
		}
	}
	// A state that says menu but has none is drawn as the usual page, not a crash.
	bare := *s
	bare.Menu = nil
	render(&bare, themes[0])
}
