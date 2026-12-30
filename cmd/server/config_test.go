package main

import "testing"

func TestPublicURL(t *testing.T) {
	for raw, want := range map[string]string{
		"https://celadon.example.com":     "https://celadon.example.com",
		"https://celadon.example.com/":    "https://celadon.example.com",
		"http://celadon.example.com":      "",
		"celadon.example.com":             "",
		"player@example.com":              "",
		"mailto:player@example.com":       "",
		"https://me@celadon.example.com":  "",
		"https://celadon.example.com/a":   "",
		"https://celadon.example.com/?a=": "",
	} {
		address, err := parseAddress(raw)
		if (err != nil) != (want == "") || err == nil && address.String() != want {
			t.Errorf("%q gives %v and %v, want %q", raw, address, err, want)
		}
	}
}
