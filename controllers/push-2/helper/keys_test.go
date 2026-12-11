package main

import (
	"os"
	"path/filepath"
	"reflect"
	"testing"
	"time"
)

// A layout for the tests: pad i plays 40 + i, but the first two pads share a note and the
// third has none.
func testPlay() *Play {
	p := &Play{Notes: make([]int, padCount)}
	for i := range p.Notes {
		p.Notes[i] = 40 + i
	}
	p.Notes[1], p.Notes[2] = 40, -1
	return p
}

func on(pad int, velocity byte) midiMsg {
	return midiMsg{kind: noteOn, number: byte(padBase + pad), value: velocity}
}
func off(pad int) midiMsg { return midiMsg{kind: noteOff, number: byte(padBase + pad)} }

// played runs messages from the Push through a keymap and returns what it sends.
func played(k *keymap, in ...midiMsg) []midiMsg {
	var out []midiMsg
	for _, m := range in {
		k.handle(m, func(m midiMsg) { out = append(out, m) })
	}
	return out
}

func expect(t *testing.T, what string, got []midiMsg, want ...midiMsg) {
	t.Helper()
	if len(got) == 0 && len(want) == 0 {
		return
	}
	if !reflect.DeepEqual(got, want) {
		t.Errorf("%s: sent %v, want %v", what, got, want)
	}
}

func TestKeymapPlaysThePadsNotes(t *testing.T) {
	k := newKeymap()
	expect(t, "nothing to play yet", played(k, on(5, 90), off(5)))

	k.set(testPlay())
	expect(t, "a pad", played(k, on(5, 90), off(5)),
		midiMsg{kind: noteOn, number: 45, value: 90}, midiMsg{kind: noteOff, number: 45})
	expect(t, "a note-on with velocity 0 is a note-off", played(k, on(5, 90), on(5, 0)),
		midiMsg{kind: noteOn, number: 45, value: 90}, midiMsg{kind: noteOff, number: 45})
	expect(t, "a pad without a note", played(k, on(2, 90), off(2)))
	expect(t, "an encoder's touch, and a note on another channel",
		played(k, midiMsg{kind: noteOn, number: 5, value: 127}, midiMsg{kind: noteOn, channel: 1, number: 40, value: 127}))

	// Two pads with one note: it starts again at the second, and ends when both are up.
	expect(t, "two pads, one note", played(k, on(0, 80), on(1, 70), off(0), off(1)),
		midiMsg{kind: noteOn, number: 40, value: 80},
		midiMsg{kind: noteOff, number: 40}, midiMsg{kind: noteOn, number: 40, value: 70},
		midiMsg{kind: noteOff, number: 40})
}

func TestKeymapAHeldNoteEndsAsItBegan(t *testing.T) {
	k := newKeymap()
	k.set(testPlay())
	expect(t, "pressed", played(k, on(8, 100)), midiMsg{kind: noteOn, number: 48, value: 100})
	other := testPlay()
	other.Notes[8] = 60
	k.set(other) // the scale changes under the finger
	expect(t, "let go after a change of layout", played(k, off(8)), midiMsg{kind: noteOff, number: 48})
	expect(t, "pressed again", played(k, on(8, 100)), midiMsg{kind: noteOn, number: 60, value: 100})
	k.set(nil) // Session mode: the pads are clips now
	expect(t, "let go after the keys ended", played(k, off(8)), midiMsg{kind: noteOff, number: 60})
	expect(t, "a pad in Session mode", played(k, on(8, 100), off(8)))

	// A second note-on without a note-off between: the first is ended.
	k.set(testPlay())
	expect(t, "note-on twice", played(k, on(9, 50), on(9, 60)),
		midiMsg{kind: noteOn, number: 49, value: 50},
		midiMsg{kind: noteOff, number: 49}, midiMsg{kind: noteOn, number: 49, value: 60})

	// The Push is unplugged with keys down.
	played(k, on(10, 1), on(11, 1))
	var ended []midiMsg
	k.releaseAll(func(m midiMsg) { ended = append(ended, m) })
	expect(t, "every held note ends", ended,
		midiMsg{kind: noteOff, number: 49}, midiMsg{kind: noteOff, number: 50}, midiMsg{kind: noteOff, number: 51})
	expect(t, "and none is left", played(k, off(9), off(10), off(11)))
}

func TestKeymapTakesOnlyAWholeLayout(t *testing.T) {
	k := newKeymap()
	k.set(&Play{Notes: []int{60, 61, 62}})
	expect(t, "three notes are not a layout", played(k, on(0, 90), off(0)))
	wild := testPlay()
	wild.Notes[3], wild.Notes[4] = 128, -7
	k.set(wild)
	expect(t, "a note outside MIDI plays nothing", played(k, on(3, 90), off(3), on(4, 90), off(4)))
}

// The state the script writes names the notes; only a state in Note mode's keys is played.
func TestKeyboardFollowsTheState(t *testing.T) {
	s, err := parseState([]byte(`{"v":1,"alive":true,"pads":"keys","play":{"notes":[` + sixtyFour() + `]}}`))
	if err != nil {
		t.Fatal(err)
	}
	if s.Play == nil || len(s.Play.Notes) != padCount || s.Play.Notes[63] != 99 {
		t.Fatalf("the state's play: %+v", s.Play)
	}
	k := &keyboard{keys: newKeymap()}
	k.set(s)
	if !k.keys.playing || k.keys.notes[1] != 37 {
		t.Error("a state with notes is played")
	}
	s.Pads = "clip"
	k.set(s)
	if k.keys.playing {
		t.Error("not outside the keys")
	}
	s.Pads, s.Alive = "keys", false
	k.set(s)
	if k.keys.playing {
		t.Error("not from a script that is unloaded")
	}
	k.set(nil)
	if k.keys.playing {
		t.Error("not without a state")
	}
}

func sixtyFour() string {
	text := ""
	for i := 0; i < padCount; i++ {
		if i > 0 {
			text += ","
		}
		text += string(rune('0'+(36+i)/10)) + string(rune('0'+(36+i)%10))
	}
	return text
}

// The time is written as the script's timer counts it: the low 32 bits of the milliseconds.
func TestKeyboardTime(t *testing.T) {
	at := time.UnixMilli(1796943655000)
	if got := keyboardTime(at); got != "return 1647325272\n" {
		t.Errorf("the time: %q", got)
	}
	path := filepath.Join(t.TempDir(), "keys.lua")
	if err := writeKeyboardTime(path, at); err != nil {
		t.Fatal(err)
	}
	if data, _ := os.ReadFile(path); string(data) != "return 1647325272\n" {
		t.Errorf("the file: %q", data)
	}
	if left, _ := filepath.Glob(path + ".*"); len(left) != 0 {
		t.Errorf("left behind: %v", left)
	}
}
