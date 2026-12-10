package main

// Where the state comes from. The script sends it one of two ways (see push2.lua, "Display"):
// as a file holding the whole state, or, when the MPC gives the script no way to write a file,
// as lines in the MPC software's log, one per changed part.

import (
	"bufio"
	"bytes"
	"fmt"
	"os"
	"os/exec"
	"regexp"
	"slices"
	"strings"
	"time"
)

const (
	logMarker    = "push2: @display "
	logRestarted = "push2: script file loaded" // the MPC software has just started: nothing is shown yet
)

// What systemd writes into the same log when the MPC software stops, is stopped or is started
// (its unit is acvs.service, "InMusic MPC Application"). The script can't say goodbye when the
// MPC software crashes; these lines do it for it.
var logStopped = regexp.MustCompile(`^(acvs\.service: (Main process exited|Failed with result|Deactivated)|(Stopping|Stopped|Started) InMusic MPC Application)`)

// watchFile sends the state each time the file changes. A file caught half-written doesn't
// parse, and is simply read again on the next round.
func watchFile(path string, every time.Duration, states chan<- *State) {
	var seen []byte
	for {
		if data, err := os.ReadFile(path); err == nil && !bytes.Equal(data, seen) {
			if s, err := parseState(data); err == nil {
				seen = data
				states <- s
			}
		}
		time.Sleep(every)
	}
}

// logState puts the parts sent through the log back together.
type logState struct {
	parts map[string]string
}

// line takes one log line and returns the state it leaves, or nil if it changes nothing that
// can be shown yet.
func (l *logState) line(text string) *State {
	if strings.HasPrefix(text, logRestarted) || logStopped.MatchString(text) {
		l.parts = nil
		return &State{Version: 1}
	}
	rest, ok := strings.CutPrefix(text, logMarker)
	if !ok {
		return nil
	}
	if rest == "off" {
		l.parts = nil
		return &State{Version: 1}
	}
	part, json, ok := strings.Cut(rest, " ")
	if !ok || (part != "status" && part != "tracks" && part != "values") {
		return nil
	}
	if l.parts == nil {
		l.parts = map[string]string{}
	}
	l.parts[part] = json
	if len(l.parts) < 3 {
		return nil
	}
	s, err := parseState([]byte(`{"v":1,"alive":true,` + l.parts["status"] +
		`,"tracks":` + l.parts["tracks"] + `,"values":` + l.parts["values"] + `}`))
	if err != nil {
		return nil
	}
	return s
}

// A setting the script asks the helper to save, because a script can't write a file: a line
// "push2: @display save <key>=<value>" in the log, written when the theme (Setup) or the keys
// (the scale page) are changed on the Push.
type setting struct{ key, value string }

func oneOf(values ...string) func(string) bool {
	return func(v string) bool { return slices.Contains(values, v) }
}

// savable is what the helper saves, and what each may be. Roots, layouts and rows are as the
// script writes them (scale_test.go checks the lists against push2.lua); a scale is only
// checked for being a plain word, so that a scale added to the script needs nothing here.
var savable = map[string]func(string) bool{
	"theme":  knownTheme,
	"root":   oneOf("C", "Db", "D", "Eb", "E", "F", "Gb", "G", "Ab", "A", "Bb", "B"),
	"scale":  regexp.MustCompile(`^[a-z][a-z0-9]{0,31}$`).MatchString,
	"layout": oneOf(keyLayouts...),
	"rows":   oneOf(keyRows...),
}

var (
	keyLayouts = []string{"inkey", "chromatic", "piano"}
	keyRows    = []string{"fourths", "thirds", "sequential"}
)

// saveRequest reads such a line. Only what the helper knows how to save is accepted.
func saveRequest(text string) (setting, bool) {
	rest, ok := strings.CutPrefix(text, logMarker+"save ")
	if !ok {
		return setting{}, false
	}
	key, value, ok := strings.Cut(strings.TrimSpace(rest), "=")
	if allowed := savable[key]; !ok || allowed == nil || !allowed(value) {
		return setting{}, false
	}
	return setting{key, value}, true
}

const cursorMarker = "-- cursor: "

// journal runs journalctl on the MPC software's log and hands over its output line by line.
func journal(each func(line string), args ...string) error {
	cmd := exec.Command("journalctl", append([]string{"-u", "acvs", "-o", "cat"}, args...)...)
	out, err := cmd.StdoutPipe()
	if err == nil {
		err = cmd.Start()
	}
	if err != nil {
		return err
	}
	lines := bufio.NewScanner(out)
	lines.Buffer(make([]byte, 64*1024), 1024*1024)
	for lines.Scan() {
		each(lines.Text())
	}
	cmd.Process.Kill()
	return cmd.Wait()
}

// followLog reads the MPC software's log in two steps. First the recent past, so that a helper
// started late still finds the current state: only the state it ends in is passed on, and a
// request to save in it is not acted on (it was, when it was new). Then everything after that
// point as it is written, where a request to save is passed on. If journalctl can't be run or
// stops, both steps start again.
func followLog(states chan<- *State, saves chan<- setting) {
	for {
		var (
			l      logState
			last   *State
			cursor string
		)
		err := journal(func(line string) {
			if c, ok := strings.CutPrefix(line, cursorMarker); ok {
				cursor = c
			} else if s := l.line(line); s != nil {
				last = s
			}
		}, "-n", "5000", "--show-cursor")
		if err == nil {
			if last != nil {
				states <- last
			}
			from := []string{"-f", "-n", "0"} // an empty log has no cursor
			if cursor != "" {
				from = []string{"-f", "--after-cursor=" + cursor}
			}
			err = journal(func(line string) {
				if s := l.line(line); s != nil {
					states <- s
				} else if sv, ok := saveRequest(line); ok {
					saves <- sv
				}
			}, from...)
		}
		if err != nil {
			fmt.Println("log:", err)
		}
		time.Sleep(2 * time.Second)
	}
}
