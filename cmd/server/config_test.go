package main

import (
	"crypto/ecdsa"
	"crypto/elliptic"
	"crypto/rand"
	"crypto/rsa"
	"crypto/x509"
	"encoding/base64"
	"encoding/pem"
	"os"
	"path/filepath"
	"strings"
	"testing"
)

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

// apnsSettings are all four, with a made-up key. The second value is that file's content.
func apnsSettings(t *testing.T, key any) (settings map[string]string, content string) {
	t.Helper()
	der, err := x509.MarshalPKCS8PrivateKey(key)
	if err != nil {
		t.Fatal(err)
	}
	file := filepath.Join(t.TempDir(), "AuthKey.p8")
	pemFile := pem.EncodeToMemory(&pem.Block{Type: "PRIVATE KEY", Bytes: der})
	if err := os.WriteFile(file, pemFile, 0o600); err != nil {
		t.Fatal(err)
	}
	return map[string]string{
		"CELADON_APNS_KEY_FILE": file, "CELADON_APNS_KEY_ID": "ABC123DEFG", "CELADON_APNS_TEAM_ID": "DEF123GHIJ", "CELADON_APNS_APP_ID": "com.example.celadon",
	}, string(pemFile)
}

func load(t *testing.T, settings map[string]string) (*Config, error) {
	t.Helper()
	t.Setenv("CELADON_WEB_DIR", t.TempDir())
	for _, name := range []string{"CELADON_PUBLIC_URL", "CELADON_APNS_KEY_FILE", "CELADON_APNS_KEY_ID", "CELADON_APNS_TEAM_ID", "CELADON_APNS_APP_ID"} {
		t.Setenv(name, settings[name])
	}
	return LoadConfig()
}

func newKey(t *testing.T, curve elliptic.Curve) *ecdsa.PrivateKey {
	t.Helper()
	key, err := ecdsa.GenerateKey(curve, rand.Reader)
	if err != nil {
		t.Fatal(err)
	}
	return key
}

// Neither needs the other.
func TestTheAppsNotificationsAreOptional(t *testing.T) {
	cfg, err := load(t, nil)
	if err != nil || cfg.Apple != nil || cfg.Address != nil {
		t.Errorf("without settings: %+v, %v", cfg, err)
	}
	cfg, err = load(t, map[string]string{"CELADON_PUBLIC_URL": "https://celadon.example.com"})
	if err != nil || cfg.Apple != nil || cfg.Address == nil {
		t.Errorf("with an address alone: %+v, %v", cfg, err)
	}
	key := newKey(t, elliptic.P256())
	settings, _ := apnsSettings(t, key)
	cfg, err = load(t, settings)
	if err != nil {
		t.Fatal(err)
	}
	if a := cfg.Apple; cfg.Address != nil || a == nil || !a.Key.Equal(key) || a.KeyID != "ABC123DEFG" || a.TeamID != "DEF123GHIJ" || a.AppID != "com.example.celadon" {
		t.Errorf("with Apple's alone: %+v", cfg)
	}
}

func TestEverySettingThatIsMissingIsNamed(t *testing.T) {
	all, _ := apnsSettings(t, newKey(t, elliptic.P256()))
	for name := range all {
		without, alone := map[string]string{}, map[string]string{name: all[name]}
		for other, value := range all {
			if other != name {
				without[other] = value
			}
		}
		if _, err := load(t, without); err == nil || !strings.Contains(err.Error(), name) {
			t.Errorf("without %s: %v", name, err)
		}
		_, err := load(t, alone)
		if err == nil {
			t.Errorf("%s is enough", name)
			continue
		}
		for other := range all {
			if strings.Contains(err.Error(), other) != (other != name) {
				t.Errorf("with only %s: %v", name, err)
			}
		}
	}
}

func TestAKeyThatCannotBeUsedIsRefusedWithoutItsContent(t *testing.T) {
	rsaKey, err := rsa.GenerateKey(rand.Reader, 2048)
	if err != nil {
		t.Fatal(err)
	}
	good, content := apnsSettings(t, newKey(t, elliptic.P256()))
	for name, c := range map[string]struct {
		key  any
		file func(path string) string
	}{
		"RSA":              {key: rsaKey},
		"another curve":    {key: newKey(t, elliptic.P384())},
		"no such file":     {file: func(path string) string { return path + "x" }},
		"a folder":         {file: filepath.Dir},
		"the key itself":   {file: func(string) string { return content }},
		"the key's base64": {file: func(string) string { return strings.Split(content, "\n")[1] }},
		"not a key": {file: func(path string) string {
			other := filepath.Join(filepath.Dir(path), "other.p8")
			if err := os.WriteFile(other, []byte("sesame"), 0o600); err != nil {
				t.Fatal(err)
			}
			return other
		}},
		"a broken key": {file: func(path string) string {
			other := filepath.Join(filepath.Dir(path), "broken.p8")
			if err := os.WriteFile(other, pem.EncodeToMemory(&pem.Block{Type: "PRIVATE KEY", Bytes: []byte("sesame")}), 0o600); err != nil {
				t.Fatal(err)
			}
			return other
		}},
	} {
		t.Run(name, func(t *testing.T) {
			settings, secret := good, content
			if c.key != nil {
				settings, secret = apnsSettings(t, c.key)
			}
			file := settings["CELADON_APNS_KEY_FILE"]
			if c.file != nil {
				file = c.file(file)
			}
			_, err := load(t, map[string]string{
				"CELADON_APNS_KEY_FILE": file, "CELADON_APNS_KEY_ID": "ABC123DEFG", "CELADON_APNS_TEAM_ID": "DEF123GHIJ", "CELADON_APNS_APP_ID": "com.example.celadon",
			})
			if err == nil || !strings.Contains(err.Error(), "CELADON_APNS_KEY_FILE") {
				t.Fatalf("the error is %v", err)
			}
			for _, line := range append(strings.Split(strings.TrimSpace(secret), "\n"), "sesame", base64.StdEncoding.EncodeToString([]byte("sesame"))) {
				if strings.Contains(err.Error(), line) {
					t.Errorf("the error has the key: %v", err)
				}
			}
		})
	}
}
