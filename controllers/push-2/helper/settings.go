package main

// The Push 2 script reads its settings from a settings.txt beside it (push2.lua, "Settings and
// themes") but cannot write one, so when the theme or the keys are changed on the Push the
// helper writes them.

import (
	"fmt"
	"os"
	"path/filepath"
	"regexp"
	"strings"
	"time"
)

const defaultSettings = "/nvme/MPC Documents/Devices/Push 2/settings.txt"

// withSetting gives the text of a settings file with key = "value" in it: in place of the line
// that sets key now (the first one; further ones are dropped, as the last would win), or as a
// new line at the end. Every other line is kept as it is. The value is one saveRequest let
// through, so it holds nothing that would end the quotes.
func withSetting(text, key, value string) string {
	newline := "\n"
	if strings.Contains(text, "\r\n") {
		newline = "\r\n"
	}
	sets := regexp.MustCompile(`^\s*` + regexp.QuoteMeta(key) + `\s*=`)
	set := key + ` = "` + value + `"`
	var out []string
	done := false
	for _, line := range strings.Split(strings.TrimRight(text, "\r\n"), newline) {
		switch {
		case !sets.MatchString(line):
			if line != "" || len(out) > 0 {
				out = append(out, line)
			}
		case !done:
			out = append(out, set)
			done = true
		}
	}
	if !done {
		out = append(out, set)
	}
	return strings.Join(out, newline) + newline
}

// saver collects the settings to save and writes them together once no new one has come for a
// while: the encoder that scrolls through the scales asks for a save at every click.
type saver struct {
	path    string
	waiting []setting
	due     time.Time
}

const saveAfter = 2 * time.Second

func (sv *saver) add(s setting, now time.Time) {
	sv.due = now.Add(saveAfter)
	for i, w := range sv.waiting {
		if w.key == s.key {
			sv.waiting[i] = s
			return
		}
	}
	sv.waiting = append(sv.waiting, s)
}

// flush writes what is waiting once its time has come, or at once when forced (the helper is
// stopping). It returns what it wrote, as text for the helper's log.
func (sv *saver) flush(now time.Time, force bool) (string, error) {
	if len(sv.waiting) == 0 || (!force && now.Before(sv.due)) {
		return "", nil
	}
	changes := sv.waiting
	sv.waiting = nil
	if err := saveSettings(sv.path, changes); err != nil {
		return "", err
	}
	parts := make([]string, len(changes))
	for i, c := range changes {
		parts[i] = c.key + " = " + c.value
	}
	return strings.Join(parts, ", "), nil
}

// saveSettings puts settings into the file, which need not exist yet; its folder must (it is
// where the script is installed). The new contents go to a file of their own first and replace
// the old one in one step, so the script never finds half a file.
func saveSettings(path string, changes []setting) error {
	dir := filepath.Dir(path)
	if info, err := os.Stat(dir); err != nil || !info.IsDir() {
		return fmt.Errorf("no folder %s: is the Push 2 script installed?", dir)
	}
	old, err := os.ReadFile(path)
	if err != nil && !os.IsNotExist(err) {
		return err
	}
	text := string(old)
	for _, c := range changes {
		text = withSetting(text, c.key, c.value)
	}
	if text == string(old) {
		return nil
	}
	tmp, err := os.CreateTemp(dir, ".settings-*.tmp")
	if err != nil {
		return err
	}
	defer os.Remove(tmp.Name()) // nothing to remove once it has been renamed
	if _, err = tmp.WriteString(text); err == nil {
		err = tmp.Sync()
	}
	if closeErr := tmp.Close(); err == nil {
		err = closeErr
	}
	if err != nil {
		return err
	}
	return os.Rename(tmp.Name(), path)
}
