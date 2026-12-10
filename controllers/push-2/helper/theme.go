package main

// A theme is the look of the display: its colours, its fonts, and the style of the tabs, the
// value bars and the track names. The lights' half of each theme is in push2.lua (THEMES);
// the names must be the same in both, and in device.conf (themes_test.go checks it).

import (
	"image/color"
	"strconv"
)

type Theme struct {
	ID, Label string

	Regular, Bold                             string  // font files in fonts/
	Numbers                                   string  // values and the tempo, where Bold's figures read badly
	LabelSize, SmallSize, NameSize, ValueSize float64 // in pixels
	ReadingSize                               float64 // a Q-Link's value text; 0: a little under ValueSize
	FlagSize                                  float64 // the M, S and R; 0: 11
	Spacing                                   int     // extra pixels between the letters of labels and names
	Case                                      string  // labels and names: "upper", "lower" or as written

	BgFrom, BgTo color.RGBA
	BgAcross     float64 // 0: top to bottom, 1: left to right
	Backdrop     string  // in place of the gradient, "curtain": drapes with BgTo in their folds and BgFrom on them; over it, "stars", "orbits", "halftone" or "figures" (motifs.go)
	Trim         string  // a band along the bottom edge: "chevrons" (a floor), "triangles" or "hazard" stripes
	Grain        float64 // how rough the ground is, as film or a photocopy: levels of light either way
	Marks        bool    // printer's registration marks between the columns, in the accent colour
	Text, Muted  color.RGBA
	Faint        color.RGBA // unlit bars, dividing lines
	Accent       color.RGBA // the chosen tab
	OnAccent     color.RGBA // text on the accent
	Bar          color.RGBA // value bars, where they don't take the track's colour
	Play, Record color.RGBA
	Mute, Solo   color.RGBA
	Stop         color.RGBA
	Ramp         []color.RGBA // bars that shade along their length
	Orb          color.RGBA   // arc: a marker in this colour where the value is; unset: none

	TabStyle string // fill, ramp (filled, shading as Ramp does), outline, underline, glow
	// BarStyle is how a value is drawn. Bars under the number: round, segments, glow, blocks,
	// hairline, ramp, zigzag, slab (a bordered box), rule, barcode, dots, ruler. In place of
	// it: arc (a knob), meter (a needle), dial (a graduated ring), ridges (a stack of hills).
	BarStyle   string
	TrackStyle string  // fill, invert, underline, rule (a line, no box), outline, bracket, glow
	Mark       string  // the track's colour beside a name that isn't in it: top, fade, bottom, dot or none
	Radius     float64 // corners of tabs and boxes
	TrackBars  bool    // bars in each track's colour
	BarHeight  float64 // how thick the round and glow bars and the arc are; 0: 8, the arc 3
	Stroke     float64 // how thick the glowing outlines of tabs and names are; 0: 1.5
	Outline    float64 // filled boxes have a border this thick, in the text colour
	Shadow     int     // and a hard shadow this far down and to the right
	Rough      float64 // filled boxes are cut out by hand: their edges wander this far
	Jog        int     // the chosen tab and the current track stand this far out of line
	Align      string  // "left": labels, numbers and names start at the left of their column
	Strike     bool    // a muted track's name is struck through
	Notes      string  // a small technical marking over each value: ch, unit, fig or roman
	Wobble     bool    // the numbers do not hold still (the picture is redrawn several times a second)
	Glitch     bool    // the picture glitches for a moment every so often (glitch.go)
	Split      bool    // in a glitch the colours come apart as well: red one way, blue the other
	Backwards  bool    // the glitch is of another kind: the picture runs backwards under a flickering light
	Dividers   bool    // lines between the columns
	Scanlines  float64 // how much of every third line's light is kept; 0: no scanlines
	Light      bool    // dark type on a light ground
}

const defaultTheme = "studio"

// themes, in the order the Setup button steps through them.
var themes = []*Theme{
	{
		ID: "studio", Label: "Studio",
		Regular: "Inter/Inter-Medium.ttf", Bold: "Inter/Inter-Bold.ttf",
		LabelSize: 13, SmallSize: 11.5, NameSize: 14, ValueSize: 25,
		BgFrom: rgb(0x24262b), BgTo: rgb(0x131417),
		Text: rgb(0xf4f5f7), Muted: rgb(0x8d929c), Faint: rgb(0x3a3d44),
		Accent: rgb(0xf4f5f7), OnAccent: rgb(0x131417), Bar: rgb(0xf4f5f7),
		Play: rgb(0x3ddc84), Record: rgb(0xff4d4d), Mute: rgb(0xffa726), Solo: rgb(0x4d9bff), Stop: rgb(0xff4d4d),
		TabStyle: "outline", BarStyle: "round", TrackStyle: "fill", Mark: "top",
		Radius: 6, TrackBars: true,
	},
	{
		ID: "arc", Label: "Arc",
		Regular: "Inter/Inter-Medium.ttf", Bold: "Inter/Inter-Bold.ttf",
		LabelSize: 10.5, SmallSize: 10, NameSize: 11, ValueSize: 17, ReadingSize: 21,
		Spacing: 1, Case: "upper",
		BgFrom: rgb(0x000000), BgTo: rgb(0x000000),
		Text: rgb(0xffffff), Muted: rgb(0x7e8288), Faint: rgb(0x26282c),
		Accent: rgb(0xffffff), OnAccent: rgb(0x000000), Bar: rgb(0xffffff),
		Play: rgb(0x9fe8c0), Record: rgb(0xff6b6b), Mute: rgb(0xe8b86b), Solo: rgb(0x7fb2ff), Stop: rgb(0xff6b6b),
		TabStyle: "underline", BarStyle: "arc", TrackStyle: "underline", Mark: "none",
		Radius: 3, TrackBars: true,
	},
	{
		ID: "vintage", Label: "Vintage",
		Regular: "BarlowCondensed/BarlowCondensed-Medium.ttf", Bold: "BarlowCondensed/BarlowCondensed-SemiBold.ttf",
		LabelSize: 16, SmallSize: 14, NameSize: 18, ValueSize: 32, FlagSize: 13,
		Spacing: 1, Case: "upper",
		BgFrom: rgb(0x171512), BgTo: rgb(0x0e0c0b),
		Text: rgb(0xf2e8d2), Muted: rgb(0xa39780), Faint: rgb(0x4a4238),
		Accent: rgb(0xffb000), OnAccent: rgb(0x1c1916), Bar: rgb(0xffb000),
		Play: rgb(0xffb000), Record: rgb(0xff5a3c), Mute: rgb(0xe8762a), Solo: rgb(0x5fb8ad), Stop: rgb(0xff5a3c),
		TabStyle: "fill", BarStyle: "segments", TrackStyle: "invert", Mark: "top",
		Radius: 2, Dividers: true,
	},
	{
		ID: "neon", Label: "Neon",
		Regular: "Audiowide/Audiowide-Regular.ttf", Bold: "Audiowide/Audiowide-Regular.ttf",
		Numbers:   "ChakraPetch/ChakraPetch-Bold.ttf", // Audiowide's zero is struck through
		LabelSize: 11, SmallSize: 10, NameSize: 12, ValueSize: 27,
		Case:   "upper",
		BgFrom: rgb(0x040415), BgTo: rgb(0x180525), BgAcross: 0.55,
		Text: rgb(0xf7f0ff), Muted: rgb(0x9a86d0), Faint: rgb(0x33266e),
		Accent: rgb(0xff2bd6), OnAccent: rgb(0xffffff), Bar: rgb(0x21e6ff),
		Play: rgb(0x21e6ff), Record: rgb(0xff3d7f), Mute: rgb(0xf9e84e), Solo: rgb(0xa06bff), Stop: rgb(0xff3d7f),
		Ramp:     []color.RGBA{rgb(0x21e6ff), rgb(0xff2bd6)},
		TabStyle: "glow", BarStyle: "glow", TrackStyle: "glow", Mark: "none",
		Radius: 11, BarHeight: 4,
	},
	{
		// Neon with the lights down: black, light type, hairlines.
		ID: "neondark", Label: "Neon Dark",
		Regular: "ChakraPetch/ChakraPetch-Regular.ttf", Bold: "ChakraPetch/ChakraPetch-Regular.ttf",
		Numbers:   "ChakraPetch/ChakraPetch-Light.ttf",
		LabelSize: 12.5, SmallSize: 11, NameSize: 13.5, ValueSize: 31,
		Spacing: 2, Case: "upper",
		BgFrom: rgb(0x000000), BgTo: rgb(0x0b0116), BgAcross: 0.5,
		Text: rgb(0xf4ecff), Muted: rgb(0x7f68bd), Faint: rgb(0x23164a),
		Accent: rgb(0xff2bd6), OnAccent: rgb(0xffffff), Bar: rgb(0x21e6ff),
		Play: rgb(0x21e6ff), Record: rgb(0xff3d7f), Mute: rgb(0xf9e84e), Solo: rgb(0xa06bff), Stop: rgb(0xff3d7f),
		Ramp:     []color.RGBA{rgb(0x21e6ff), rgb(0xff2bd6)},
		TabStyle: "glow", BarStyle: "glow", TrackStyle: "glow", Mark: "none",
		Radius: 11, BarHeight: 2, Stroke: 1,
	},
	{
		ID: "terminal", Label: "Terminal",
		Regular: "JetBrainsMono/JetBrainsMono-Regular.ttf", Bold: "JetBrainsMono/JetBrainsMono-Bold.ttf",
		LabelSize: 12.5, SmallSize: 11.5, NameSize: 13, ValueSize: 24,
		Case:   "lower",
		BgFrom: rgb(0x000000), BgTo: rgb(0x031205),
		Text: rgb(0x3dff70), Muted: rgb(0x22a347), Faint: rgb(0x0d3d1a),
		Accent: rgb(0x3dff70), OnAccent: rgb(0x000000), Bar: rgb(0x3dff70),
		Play: rgb(0x3dff70), Record: rgb(0xff5544), Mute: rgb(0xffb000), Solo: rgb(0x33ddff), Stop: rgb(0xff5544),
		TabStyle: "fill", BarStyle: "blocks", TrackStyle: "invert", Mark: "none",
		Radius: 0, Dividers: true, Scanlines: 0.8, Glitch: true,
	},
	{
		// Black, white and one red, monospaced capitals, and a picture that doesn't hold still.
		ID: "darknet", Label: "Darknet",
		Regular: "JetBrainsMono/JetBrainsMono-Regular.ttf", Bold: "JetBrainsMono/JetBrainsMono-Bold.ttf",
		LabelSize: 12, SmallSize: 11, NameSize: 12.5, ValueSize: 26,
		Spacing: 1, Case: "upper",
		BgFrom: rgb(0x000000), BgTo: rgb(0x100003),
		Text: rgb(0xf2f2f2), Muted: rgb(0x808080), Faint: rgb(0x2c2c2c),
		Accent: rgb(0xe10600), OnAccent: rgb(0xffffff), Bar: rgb(0xf2f2f2),
		Play: rgb(0xf2f2f2), Record: rgb(0xe10600), Mute: rgb(0xffb000), Solo: rgb(0x3d8bff), Stop: rgb(0xe10600),
		TabStyle: "fill", BarStyle: "hairline", TrackStyle: "invert", Mark: "fade",
		Radius: 0, Glitch: true, Split: true,
	},
	{
		// A room hung with red curtains over a chevron floor, where things now and then run
		// backwards.
		ID: "redroom", Label: "Red Room",
		Regular: "IBMPlexSerif/IBMPlexSerif-Regular.ttf", Bold: "IBMPlexSerif/IBMPlexSerif-SemiBold.ttf",
		LabelSize: 12, SmallSize: 11, NameSize: 12.5, ValueSize: 28,
		Spacing: 2, Case: "upper",
		BgFrom: rgb(0x7a0a14), BgTo: rgb(0x240004), Backdrop: "curtain", Trim: "chevrons",
		Text: rgb(0xf6ecd8), Muted: rgb(0xd9a89c), Faint: rgb(0x120001),
		Accent: rgb(0xf6ecd8), OnAccent: rgb(0x240004), Bar: rgb(0xf6ecd8),
		Play: rgb(0xf6ecd8), Record: rgb(0xff8a66), Mute: rgb(0xffc23d), Solo: rgb(0x7fc0ff), Stop: rgb(0xff8a66),
		TabStyle: "outline", BarStyle: "zigzag", TrackStyle: "invert", Mark: "top",
		Radius: 0, Glitch: true, Backwards: true,
	},
	{
		// The plot of a pulsar's pulses, one under another: white lines on black, and nothing else.
		ID: "pulsar", Label: "Pulsar",
		Regular: "Inter/Inter-Medium.ttf", Bold: "Inter/Inter-Medium.ttf",
		LabelSize: 10.5, SmallSize: 9.5, NameSize: 11, ValueSize: 11, ReadingSize: 19,
		Spacing: 3, Case: "upper",
		BgFrom: rgb(0x000000), BgTo: rgb(0x000000),
		Text: rgb(0xffffff), Muted: rgb(0x8c8c8c), Faint: rgb(0x2a2a2a),
		Accent: rgb(0xffffff), OnAccent: rgb(0x000000), Bar: rgb(0xffffff),
		Play: rgb(0xffffff), Record: rgb(0xff3b30), Mute: rgb(0xffb000), Solo: rgb(0x4d9bff), Stop: rgb(0xff3b30),
		TabStyle: "underline", BarStyle: "ridges", TrackStyle: "rule", Mark: "none",
		Radius: 0,
	},
	{
		// A terminal where numbers are sorted by how they feel: pale blue on navy, figures all
		// over the screen, and the ones that matter will not hold still.
		ID: "refinement", Label: "Refinement",
		Regular: "Inter/Inter-Medium.ttf", Bold: "Inter/Inter-Medium.ttf",
		Numbers:   "JetBrainsMono/JetBrainsMono-Regular.ttf",
		LabelSize: 11.5, SmallSize: 10.5, NameSize: 12, ValueSize: 27,
		Spacing: 2, Case: "upper",
		BgFrom: rgb(0x020a12), BgTo: rgb(0x06182a), Backdrop: "figures",
		Text: rgb(0xbfeaff), Muted: rgb(0x5f8fae), Faint: rgb(0x0c2a40),
		Accent: rgb(0xbfeaff), OnAccent: rgb(0x020a12), Bar: rgb(0x7fd6ff),
		Play: rgb(0x7fd6ff), Record: rgb(0xff6b6b), Mute: rgb(0xffc857), Solo: rgb(0x8fa8ff), Stop: rgb(0xff6b6b),
		TabStyle: "outline", BarStyle: "slab", TrackStyle: "outline", Mark: "top",
		Radius: 3, Outline: 1, Wobble: true, Scanlines: 0.88,
	},
	{
		ID: "paper", Label: "Paper",
		Regular: "IBMPlexSerif/IBMPlexSerif-Regular.ttf", Bold: "IBMPlexSerif/IBMPlexSerif-SemiBold.ttf",
		LabelSize: 13.5, SmallSize: 12, NameSize: 14.5, ValueSize: 27,
		BgFrom: rgb(0xf6f1e6), BgTo: rgb(0xeae3d3),
		Text: rgb(0x1c1a17), Muted: rgb(0x7d766a), Faint: rgb(0xcfc6b4),
		Accent: rgb(0xe34234), OnAccent: rgb(0xf6f1e6), Bar: rgb(0x1c1a17),
		Play: rgb(0x2e7d32), Record: rgb(0xe34234), Mute: rgb(0xc77700), Solo: rgb(0x2456c7), Stop: rgb(0xe34234),
		TabStyle: "underline", BarStyle: "hairline", TrackStyle: "invert", Mark: "dot",
		Radius: 2, Dividers: true, Light: true,
	},
	{
		ID: "aurora", Label: "Aurora",
		Regular: "Inter/Inter-Medium.ttf", Bold: "Inter/Inter-Bold.ttf",
		LabelSize: 13, SmallSize: 11.5, NameSize: 14, ValueSize: 25,
		BgFrom: rgb(0x053840), BgTo: rgb(0x1c1450), BgAcross: 0.7,
		Text: rgb(0xeefff8), Muted: rgb(0x8fbcc0), Faint: rgb(0x1f4a5c),
		Accent: rgb(0x7dffc4), OnAccent: rgb(0x04262b), Bar: rgb(0x7dffc4),
		Play: rgb(0x7dffc4), Record: rgb(0xff6b8a), Mute: rgb(0xffc857), Solo: rgb(0xa77bff), Stop: rgb(0xff6b8a),
		Ramp:     []color.RGBA{rgb(0x4dff9a), rgb(0x3dd6ff), rgb(0xa77bff)},
		TabStyle: "fill", BarStyle: "ramp", TrackStyle: "fill", Mark: "top",
		Radius: 16,
	},
	{
		// After slowops.music: white small letters in a rounded face, and the cyan that shades
		// to blue across its name; on black that lifts a little towards the bottom.
		ID: "slowops", Label: "slow.ops",
		Regular: "VarelaRound/VarelaRound-Regular.ttf", Bold: "VarelaRound/VarelaRound-Regular.ttf",
		LabelSize: 14, SmallSize: 12, NameSize: 14.5, ValueSize: 28,
		Case:   "lower",
		BgFrom: rgb(0x000000), BgTo: rgb(0x141a20),
		Text: rgb(0xffffff), Muted: rgb(0x8e9aad), Faint: rgb(0x33373d),
		Accent: rgb(0x19baf4), OnAccent: rgb(0x0e1f29), Bar: rgb(0x19baf4),
		Play: rgb(0x00d5e8), Record: rgb(0xff5c6c), Mute: rgb(0xffb84d), Solo: rgb(0xa78bfa), Stop: rgb(0xff5c6c),
		Ramp:     []color.RGBA{rgb(0x00d5e8), rgb(0x2db0f7)},
		TabStyle: "ramp", BarStyle: "ramp", TrackStyle: "fill", Mark: "dot",
		Radius: 11, BarHeight: 2, // (a ramp bar is two pixels thicker than this)
	},
	{
		// Flat colour, thick black outlines, hard shadows, and type too big for its box.
		ID: "brutalism", Label: "Neo-Brutalism",
		Regular: "Inter/Inter-Bold.ttf", Bold: "ArchivoBlack/ArchivoBlack-Regular.ttf",
		LabelSize: 12, SmallSize: 10.5, NameSize: 12.5, ValueSize: 34, ReadingSize: 19,
		Case:   "upper",
		BgFrom: rgb(0xf4f4eb), BgTo: rgb(0xf4f4eb), Grain: 4,
		Text: rgb(0x161616), Muted: rgb(0x6a6a62), Faint: rgb(0xd2d2c6),
		Accent: rgb(0xcafa55), OnAccent: rgb(0x161616), Bar: rgb(0xff008c),
		Play: rgb(0x0a8f3c), Record: rgb(0xff008c), Mute: rgb(0xff7a00), Solo: rgb(0x2d5bff), Stop: rgb(0xff008c),
		TabStyle: "fill", BarStyle: "slab", TrackStyle: "fill", Mark: "bottom",
		Radius: 0, Outline: 2, Shadow: 3, Dividers: true, Light: true,
	},
	{
		// The front panel of an instrument that was the future once: meters, engraved labels,
		// channel numbers.
		ID: "retrofuture", Label: "Analog Retrofuturism",
		Regular: "Michroma/Michroma-Regular.ttf", Bold: "Michroma/Michroma-Regular.ttf",
		LabelSize: 9.5, SmallSize: 8.5, NameSize: 10, ValueSize: 16, ReadingSize: 15, FlagSize: 9,
		Spacing: 1, Case: "upper",
		BgFrom: rgb(0x262524), BgTo: rgb(0x1a1918), Grain: 6,
		Text: rgb(0xe4d9be), Muted: rgb(0xa49e91), Faint: rgb(0x4a463f),
		Accent: rgb(0xe74916), OnAccent: rgb(0x1c1410), Bar: rgb(0xe74916),
		Play: rgb(0xa8d66b), Record: rgb(0xff3a1a), Mute: rgb(0xe9a13b), Solo: rgb(0x6fb7b0), Stop: rgb(0xff3a1a),
		TabStyle: "fill", BarStyle: "meter", TrackStyle: "invert", Mark: "top",
		Radius: 2, Notes: "ch", Dividers: true,
	},
	{
		// A night sky over a band of woven triangles: gold orbits, each with its small teal world.
		ID: "afrofuture", Label: "Afrofuturism",
		Regular: "Inter/Inter-Medium.ttf", Bold: "Righteous/Righteous-Regular.ttf",
		LabelSize: 13.5, SmallSize: 11, NameSize: 14, ValueSize: 18, ReadingSize: 21,
		BgFrom: rgb(0x1d1635), BgTo: rgb(0x0e0a1f), Backdrop: "stars", Trim: "triangles",
		Text: rgb(0xfbf0d8), Muted: rgb(0xa99fce), Faint: rgb(0x3a2f63),
		Accent: rgb(0xe7a525), OnAccent: rgb(0x1d1635), Bar: rgb(0xe7a525),
		Play: rgb(0x00c4b6), Record: rgb(0xde523d), Mute: rgb(0xe7a525), Solo: rgb(0x00a89d), Stop: rgb(0xde523d),
		Orb:      rgb(0x00a89d),
		TabStyle: "fill", BarStyle: "arc", TrackStyle: "fill", Mark: "dot",
		Radius: 11, BarHeight: 4,
	},
	{
		// A grid, and what breaks it: type hard against the left, black rules, one red block out
		// of line, a muted name struck through.
		ID: "swisspunk", Label: "Swiss Punk",
		Regular: "Inter/Inter-Medium.ttf", Bold: "Inter/Inter-Bold.ttf",
		LabelSize: 13, SmallSize: 11, NameSize: 14, ValueSize: 36, ReadingSize: 21,
		Case:   "lower",
		BgFrom: rgb(0xf1efe8), BgTo: rgb(0xf1efe8),
		Text: rgb(0x111111), Muted: rgb(0x77746c), Faint: rgb(0xc9c6bc),
		Accent: rgb(0xef2026), OnAccent: rgb(0xf1efe8), Bar: rgb(0x111111),
		Play: rgb(0x111111), Record: rgb(0xef2026), Mute: rgb(0xe08a00), Solo: rgb(0x1d4ed8), Stop: rgb(0xef2026),
		TabStyle: "fill", BarStyle: "rule", TrackStyle: "invert", Mark: "bottom",
		Radius: 0, Jog: 3, Align: "left", Strike: true, Dividers: true, Light: true,
	},
	{
		// Machine labelling: warning yellow, hazard stripes, barcodes, unit numbers, registration
		// marks. (No lettering that only looks like Japanese.)
		ID: "technoindustrial", Label: "Japanese Techno-Industrial",
		Regular: "BarlowCondensed/BarlowCondensed-Medium.ttf", Bold: "BarlowCondensed/BarlowCondensed-SemiBold.ttf",
		Numbers:   "JetBrainsMono/JetBrainsMono-Bold.ttf",
		LabelSize: 15, SmallSize: 13, NameSize: 16, ValueSize: 24, FlagSize: 12,
		Spacing: 1, Case: "upper",
		BgFrom: rgb(0x171717), BgTo: rgb(0x101010), Trim: "hazard", Marks: true,
		Text: rgb(0xd4d4d4), Muted: rgb(0x8a8a8a), Faint: rgb(0x3a3a3a),
		Accent: rgb(0xebcb26), OnAccent: rgb(0x171717), Bar: rgb(0xd4d4d4),
		Play: rgb(0xebcb26), Record: rgb(0xcc2929), Mute: rgb(0xff8a1f), Solo: rgb(0x4aa3ff), Stop: rgb(0xcc2929),
		TabStyle: "fill", BarStyle: "barcode", TrackStyle: "bracket", Mark: "top",
		Radius: 0, Notes: "unit",
	},
	{
		// Photocopied and cut out with scissors: typewriter type, halftone dots, boxes that are
		// not quite square.
		ID: "zine", Label: "Underground Zine",
		Regular: "CourierPrime/CourierPrime-Regular.ttf", Bold: "CourierPrime/CourierPrime-Bold.ttf",
		LabelSize: 14, SmallSize: 12.5, NameSize: 14.5, ValueSize: 32, ReadingSize: 21,
		BgFrom: rgb(0xe1dbc9), BgTo: rgb(0xd8d1bd), Backdrop: "halftone", Grain: 11,
		Text: rgb(0x191919), Muted: rgb(0x625d52), Faint: rgb(0xb3ac99),
		Accent: rgb(0xf66e30), OnAccent: rgb(0x191919), Bar: rgb(0x191919),
		Play: rgb(0x191919), Record: rgb(0xd92b1f), Mute: rgb(0xf66e30), Solo: rgb(0x2b59c3), Stop: rgb(0xd92b1f),
		TabStyle: "fill", BarStyle: "dots", TrackStyle: "invert", Mark: "bottom",
		Radius: 0, Rough: 2, Light: true,
	},
	{
		// A page from an old book of the heavens: a serif, a great deal of room, and each value
		// on an instrument for measuring the sky.
		ID: "renaissance", Label: "Neo-Renaissance Surrealism",
		Regular: "IBMPlexSerif/IBMPlexSerif-Regular.ttf", Bold: "DMSerifDisplay/DMSerifDisplay-Regular.ttf",
		LabelSize: 14.5, SmallSize: 11.5, NameSize: 15, ValueSize: 18, ReadingSize: 22,
		BgFrom: rgb(0x171717), BgTo: rgb(0x12100d), Backdrop: "orbits",
		Text: rgb(0xd9cbb1), Muted: rgb(0xa58c62), Faint: rgb(0x3d3424),
		Accent: rgb(0xbd4827), OnAccent: rgb(0xd9cbb1), Bar: rgb(0xd9cbb1),
		Play: rgb(0xd9cbb1), Record: rgb(0xd9532c), Mute: rgb(0xc99a3a), Solo: rgb(0x6f8fa8), Stop: rgb(0xd9532c),
		TabStyle: "underline", BarStyle: "dial", TrackStyle: "rule", Mark: "none",
		Radius: 2, Notes: "roman",
	},
	{
		// A workshop drawing: heavy capitals, small annotations, figure numbers, rules to measure
		// by, and registration marks in orange.
		ID: "artificer", Label: "Artificer Punk",
		Regular: "JetBrainsMono/JetBrainsMono-Regular.ttf", Bold: "RussoOne/RussoOne-Regular.ttf",
		LabelSize: 12.5, SmallSize: 10.5, NameSize: 13, ValueSize: 27, ReadingSize: 19,
		Spacing: 1, Case: "upper",
		BgFrom: rgb(0x1b1c1a), BgTo: rgb(0x141513), Marks: true,
		Text: rgb(0xe8e0cf), Muted: rgb(0x85877d), Faint: rgb(0x3b3d37),
		Accent: rgb(0xe85d25), OnAccent: rgb(0x1b1c1a), Bar: rgb(0xd9bd65),
		Play: rgb(0xd9bd65), Record: rgb(0xff3b2f), Mute: rgb(0xe8a13a), Solo: rgb(0x7fb0c9), Stop: rgb(0xff3b2f),
		TabStyle: "fill", BarStyle: "ruler", TrackStyle: "outline", Mark: "top",
		Radius: 0, Notes: "fig",
	},
}

// themeByID finds a theme by its name; an unknown or empty name gives the default.
func themeByID(id string) *Theme {
	for _, t := range themes {
		if t.ID == id {
			return t
		}
	}
	if id == defaultTheme {
		panic("the default theme is missing")
	}
	return themeByID(defaultTheme)
}

func knownTheme(id string) bool {
	for _, t := range themes {
		if t.ID == id {
			return true
		}
	}
	return false
}

func (t *Theme) label() style { return style{face(t.Bold, t.LabelSize), t.Spacing, t.Case} }
func (t *Theme) small() style { return style{face(t.Regular, t.SmallSize), t.Spacing, t.Case} }
func (t *Theme) name() style  { return style{face(t.Bold, t.NameSize), t.Spacing, t.Case} }
func (t *Theme) value() style { return style{face(t.numbers(), t.ValueSize), 0, ""} }
func (t *Theme) tempo() style { return style{face(t.numbers(), t.LabelSize+1), 0, ""} }

// reading is for a Q-Link's own value text ("-6.0 dB"), which is longer than a number.
func (t *Theme) reading() style {
	size := t.ReadingSize
	if size == 0 {
		size = t.ValueSize * 0.8
	}
	return style{face(t.numbers(), size), 0, ""}
}

func (t *Theme) flag() style {
	size := t.FlagSize
	if size == 0 {
		size = 11
	}
	return style{face(t.Bold, size), 0, ""}
}

// stroke is how thick the glowing outlines are.
func (t *Theme) stroke() float64 {
	if t.Stroke > 0 {
		return t.Stroke
	}
	return 1.5
}

func (t *Theme) numbers() string {
	if t.Numbers != "" {
		return t.Numbers
	}
	return t.Bold
}

func luminance(c color.RGBA) int { return 299*int(c.R) + 587*int(c.G) + 114*int(c.B) }

// trackColour reads RRGGBB and makes it one that shows on this theme's ground: on a dark one a
// colour near black is replaced, on a light one a pale colour is deepened.
func (t *Theme) trackColour(hex string) color.RGBA {
	v, err := strconv.ParseUint(hex, 16, 32)
	if err != nil || len(hex) != 6 {
		return t.Muted
	}
	c := rgb(uint32(v))
	if t.Light {
		if luminance(c) > 150000 {
			return mix(c, rgb(0x000000), 0.22)
		}
		return c
	}
	if luminance(c) < 22000 {
		return t.Muted
	}
	return c
}

// readableOn picks dark or light text for a filled box of colour c.
func readableOn(c color.RGBA) color.RGBA {
	if luminance(c) > 140000 {
		return rgb(0x0c0d0f)
	}
	return rgb(0xffffff)
}
