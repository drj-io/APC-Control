package main

import (
	"os"
	"regexp"
	"strings"
	"testing"
)

// The theme names are written down three times: here (themes), in the script (THEMES in
// push2.lua, which has the lights' half of each theme) and in device.conf (themes=, for the
// installer). They must be the same names in the same order.
func TestThemeNamesAgree(t *testing.T) {
	want := themeNames()

	lua, err := os.ReadFile("../push2.lua")
	if err != nil {
		t.Fatal(err)
	}
	table := regexp.MustCompile(`(?s)\nlocal THEMES = \{(.*?)\n\};`).FindSubmatch(lua)
	if table == nil {
		t.Fatal("no THEMES table in push2.lua")
	}
	var ids []string
	for _, m := range regexp.MustCompile(`\bid = "([a-z]+)"`).FindAllSubmatch(table[1], -1) {
		ids = append(ids, string(m[1]))
	}
	if got := strings.Join(ids, ", "); got != want {
		t.Errorf("push2.lua has themes %q, theme.go has %q", got, want)
	}
	// The display's label is also what the script shows on the MPC's screen.
	for _, th := range themes {
		if !regexp.MustCompile(`id = "` + th.ID + `",\s+label = "` + th.Label + `"`).Match(table[1]) {
			t.Errorf("push2.lua: theme %s should have the label %q", th.ID, th.Label)
		}
	}

	conf, err := os.ReadFile("../device.conf")
	if err != nil {
		t.Fatal(err)
	}
	line := regexp.MustCompile(`(?m)^themes=(.*)$`).FindSubmatch(conf)
	if line == nil {
		t.Fatal("no themes= line in device.conf")
	}
	if got := strings.Join(strings.Fields(string(line[1])), ", "); got != want {
		t.Errorf("device.conf has themes %q, theme.go has %q", got, want)
	}
}
