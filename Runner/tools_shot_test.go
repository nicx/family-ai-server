package main

import (
	"bytes"
	"os"
	"path/filepath"
	"strings"
	"testing"
)

func TestShotTarget(t *testing.T) {
	ws := newWS(t)
	os.WriteFile(filepath.Join(ws.Root, "index.html"), []byte("<h1>x</h1>"), 0o644)
	os.WriteFile(filepath.Join(ws.Root, "a.txt"), []byte("x"), 0o644)
	if u, err := ws.shotTarget(map[string]string{"path": "index.html"}); err != nil || !strings.HasPrefix(u, "file://") || !strings.HasSuffix(u, "/index.html") {
		t.Fatalf("html file: %v %q", err, u)
	}
	for _, args := range []map[string]string{
		{"path": "a.txt"}, {"path": "../x.html"}, {"path": "nope.html"},
		{"url": "https://example.com"}, {"url": "http://192.168.1.1/"}, {"url": "http://localhost.evil.com/"},
		{"url": "file:///etc/passwd"}, {"url": "http://127.0.0.1@evil.com/"},
	} {
		if u, err := ws.shotTarget(args); err == nil {
			t.Errorf("%v should be rejected, got %q", args, u)
		}
	}
	for _, raw := range []string{"http://localhost:8080/a", "http://127.0.0.1:3000", "http://[::1]:5173/"} {
		if _, err := ws.shotTarget(map[string]string{"url": raw}); err != nil {
			t.Errorf("%s should be allowed: %v", raw, err)
		}
	}
}

func TestShotSize(t *testing.T) {
	if w, h := shotSize(map[string]string{}); w != 1280 || h != 800 {
		t.Fatalf("default %d %d", w, h)
	}
	if w, h := shotSize(map[string]string{"width": "10", "height": "99999"}); w != 320 || h != 4000 {
		t.Fatalf("clamp %d %d", w, h)
	}
}

func TestScreenshotPageReal(t *testing.T) {
	if _, err := findBrowser(); err != nil {
		t.Skip("no browser installed")
	}
	ws := newWS(t)
	os.WriteFile(filepath.Join(ws.Root, "i.html"), []byte("<body style='background:#c00'><h1>Hallo</h1><script>document.body.append('JS läuft')</script>"), 0o644)
	name, data, err := ws.ScreenshotPage(map[string]string{"path": "i.html", "width": "600", "height": "400"})
	if err != nil || name != "seite.png" || !bytes.HasPrefix(data, []byte("\x89PNG")) {
		t.Fatalf("screenshot: %v %q %d", err, name, len(data))
	}
	if os.Getenv("FAMILY_AI_SHOT_OUT") != "" {
		os.WriteFile(os.Getenv("FAMILY_AI_SHOT_OUT"), data, 0o644)
	}
}
