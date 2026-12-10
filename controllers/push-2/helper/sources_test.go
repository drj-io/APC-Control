package main

import (
	"os"
	"path/filepath"
	"testing"
	"time"
)

func TestLogState(t *testing.T) {
	var l logState
	if s := l.line("some other line"); s != nil {
		t.Error("an unrelated line must change nothing")
	}
	if s := l.line(`push2: @display status "pads":"clip","row":"select","encoders":"pan","keyBase":36,"bpm":120.0000,"playing":false,"recording":false,"overdub":false`); s != nil {
		t.Error("one part of three is not a state yet")
	}
	l.line(`push2: @display tracks [{"index":0,"name":"Drums","colour":"FF0000","current":true,"mute":false,"solo":false,"arm":false},null]`)
	s := l.line(`push2: @display values [0.5000,null]`)
	if s == nil || !s.Alive || s.Encoders != "pan" || s.Tracks[0].Name != "Drums" || s.Values[0].Position != 0.5 {
		t.Fatalf("three parts should make a state, got %+v", s)
	}
	s = l.line(`push2: @display values [0.2500,null]`)
	if s == nil || s.Values[0].Position != 0.25 || s.Tracks[0].Name != "Drums" {
		t.Errorf("a changed part should update the state and keep the rest")
	}
	if s = l.line("push2: @display off"); s == nil || s.Alive {
		t.Errorf("off should give a state that shows nothing")
	}
	if s = l.line(`push2: @display values [0.1000,null]`); s != nil {
		t.Errorf("after off, one part is not a state")
	}
	l.line(`push2: @display status "pads":"clip"`)
	l.line(`push2: @display tracks [null]`)
	if s = l.line("push2: script file loaded"); s == nil || s.Alive {
		t.Errorf("an MPC software start should clear the display")
	}
	// What systemd logs when the MPC software stops, crashes or starts: the script may not have
	// had the chance to say "off".
	for _, line := range []string{
		"acvs.service: Main process exited, code=killed, status=11/SEGV",
		"acvs.service: Failed with result 'signal'.",
		"acvs.service: Deactivated successfully.",
		"Stopping InMusic MPC Application...",
		"Stopped InMusic MPC Application.",
		"Started InMusic MPC Application.",
	} {
		l.line(`push2: @display status "pads":"clip"`)
		l.line(`push2: @display tracks [null]`)
		if s = l.line(`push2: @display values [null]`); s == nil || !s.Alive {
			t.Fatalf("before %q: three parts should make a state", line)
		}
		if s = l.line(line); s == nil || s.Alive {
			t.Errorf("%q should clear the display", line)
		}
	}
	for _, line := range []string{"acvs.service: Consumed 8min 36.695s CPU time, 24.5M memory peak.", "LibXtract compiled with ooura FFT", "push2: ready"} {
		if s = l.line(line); s != nil {
			t.Errorf("%q should change nothing", line)
		}
	}
}

func TestSaveRequest(t *testing.T) {
	if sv, ok := saveRequest("push2: @display save theme=neon"); !ok || sv.key != "theme" || sv.value != "neon" {
		t.Errorf("a theme should be saved, got %+v %v", sv, ok)
	}
	for _, c := range []setting{{"root", "C"}, {"root", "Bb"}, {"scale", "dorian"}, {"scale", "harmonicminor"},
		{"layout", "inkey"}, {"layout", "piano"}, {"rows", "sequential"}} {
		if sv, ok := saveRequest("push2: @display save " + c.key + "=" + c.value); !ok || sv != c {
			t.Errorf("%s=%s should be saved, got %+v %v", c.key, c.value, sv, ok)
		}
	}
	for _, line := range []string{
		"push2: @display save root=H",
		"push2: @display save root=A#", // the script writes flats
		"push2: @display save root=c",
		"push2: @display save scale=Dorian", // a scale's id, not its label
		"push2: @display save scale=x\" os.exit()",
		"push2: @display save scale=",
		"push2: @display save layout=wide",
		"push2: @display save layout=chords",
		"push2: @display save rows=fifths",
		"push2: @display save octave=1",
		"push2: @display save theme=disco",      // not a theme
		"push2: @display save playColour=green", // not something the helper saves
		"push2: @display save theme=neon\"; os.exit()",
		"push2: @display save",
		"push2: theme: neon",
		`push2: @display status "theme":"neon"`,
	} {
		if _, ok := saveRequest(line); ok {
			t.Errorf("%q must not be saved", line)
		}
	}
	// A save line is not part of the state.
	var l logState
	if s := l.line("push2: @display save theme=neon"); s != nil {
		t.Error("a save line must not change the state")
	}
}

func TestWithSetting(t *testing.T) {
	for _, c := range []struct{ name, old, want string }{
		{"no file", "", "theme = \"neon\"\n"},
		{"replaced, the rest kept", "-- mine\ntheme = studio\nplayColour = \"FF8800\"\n", "-- mine\ntheme = \"neon\"\nplayColour = \"FF8800\"\n"},
		{"added", "playColour = green\n", "playColour = green\ntheme = \"neon\"\n"},
		{"added to a file without a last newline", "playColour = green", "playColour = green\ntheme = \"neon\"\n"},
		{"spacing and a second line", "  theme=arc\ntheme = \"paper\"\n", "theme = \"neon\"\n"},
		{"Windows line ends", "playColour = clip\r\ntheme = arc\r\n", "playColour = clip\r\ntheme = \"neon\"\r\n"},
		{"another key that starts the same", "themes = 1\n", "themes = 1\ntheme = \"neon\"\n"},
	} {
		if got := withSetting(c.old, "theme", "neon"); got != c.want {
			t.Errorf("%s: got %q, want %q", c.name, got, c.want)
		}
	}
}

func TestSaveSettings(t *testing.T) {
	dir := t.TempDir()
	path := filepath.Join(dir, "settings.txt")
	if err := saveSettings(path, []setting{{"theme", "aurora"}}); err != nil {
		t.Fatal(err)
	}
	if err := os.WriteFile(path, []byte("theme = aurora\nplayColour = clip\nroot = C\n"), 0o644); err != nil {
		t.Fatal(err)
	}
	if err := saveSettings(path, []setting{{"theme", "paper"}, {"root", "Bb"}, {"scale", "dorian"}}); err != nil {
		t.Fatal(err)
	}
	got, _ := os.ReadFile(path)
	if string(got) != "theme = \"paper\"\nplayColour = clip\nroot = \"Bb\"\nscale = \"dorian\"\n" {
		t.Errorf("file is %q", got)
	}
	left, _ := os.ReadDir(dir)
	if len(left) != 1 {
		t.Errorf("only settings.txt should be left, found %d files", len(left))
	}
	if err := saveSettings(filepath.Join(dir, "missing", "settings.txt"), []setting{{"theme", "paper"}}); err == nil {
		t.Error("a folder that isn't there must not be created")
	}
}

// Settings are written together, once two seconds have passed without a new one; a helper that
// is stopping writes what is waiting.
func TestSaver(t *testing.T) {
	path := filepath.Join(t.TempDir(), "settings.txt")
	read := func() string {
		data, _ := os.ReadFile(path)
		return string(data)
	}
	start := time.Now()
	at := func(ms int) time.Time { return start.Add(time.Duration(ms) * time.Millisecond) }
	sv := saver{path: path}
	if written, err := sv.flush(at(0), true); written != "" || err != nil || read() != "" {
		t.Errorf("nothing waiting, nothing written: %q %v", written, err)
	}
	sv.add(setting{"scale", "minor"}, at(0))
	sv.add(setting{"scale", "dorian"}, at(500))
	sv.add(setting{"root", "D"}, at(1500))
	if written, _ := sv.flush(at(3400), false); written != "" || read() != "" {
		t.Errorf("written %q less than two seconds after the last change", written)
	}
	if written, err := sv.flush(at(3500), false); written != "scale = dorian, root = D" || err != nil {
		t.Errorf("flush: %q %v", written, err)
	}
	if read() != "scale = \"dorian\"\nroot = \"D\"\n" {
		t.Errorf("file is %q", read())
	}
	if written, _ := sv.flush(at(9000), false); written != "" {
		t.Errorf("written twice: %q", written)
	}
	sv.add(setting{"theme", "neon"}, at(10000))
	if written, _ := sv.flush(at(10001), true); written != "theme = neon" {
		t.Errorf("a helper that stops should write at once, got %q", written)
	}
}
