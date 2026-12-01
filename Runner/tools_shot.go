package main

import (
	"context"
	"errors"
	"fmt"
	"net/url"
	"os"
	"os/exec"
	"path/filepath"
	"runtime"
	"strconv"
	"strings"
	"time"
)

// screenshot_page: renders an HTML file from the workspace (or a page on this computer's localhost) in a hidden
// Chromium-based browser (Edge, Chrome, Chromium, Brave) and returns the PNG. Never reaches other hosts.

const shotTimeout = 45 * time.Second

// browserCandidates lists installed Chromium-based browsers, most likely first.
func browserCandidates() []string {
	switch runtime.GOOS {
	case "windows":
		var out []string
		for _, base := range []string{os.Getenv("ProgramFiles(x86)"), os.Getenv("ProgramFiles"), os.Getenv("LocalAppData")} {
			if base == "" {
				continue
			}
			out = append(out,
				filepath.Join(base, "Microsoft", "Edge", "Application", "msedge.exe"),
				filepath.Join(base, "Google", "Chrome", "Application", "chrome.exe"),
				filepath.Join(base, "BraveSoftware", "Brave-Browser", "Application", "brave.exe"))
		}
		return out
	case "darwin":
		return []string{
			"/Applications/Google Chrome.app/Contents/MacOS/Google Chrome",
			"/Applications/Microsoft Edge.app/Contents/MacOS/Microsoft Edge",
			"/Applications/Brave Browser.app/Contents/MacOS/Brave Browser",
			"/Applications/Chromium.app/Contents/MacOS/Chromium",
		}
	default:
		var out []string
		for _, n := range []string{"google-chrome", "google-chrome-stable", "chromium", "chromium-browser", "microsoft-edge", "brave-browser"} {
			if p, err := exec.LookPath(n); err == nil {
				out = append(out, p)
			}
		}
		return out
	}
}

func findBrowser() (string, error) {
	for _, p := range browserCandidates() {
		if st, err := os.Stat(p); err == nil && !st.IsDir() {
			return p, nil
		}
	}
	return "", errors.New("Auf diesem Computer wurde kein Edge, Chrome, Brave oder Chromium gefunden – ohne einen davon kann die Seite nicht angeschaut werden")
}

// shotTarget turns the arguments into the address to open. Only workspace files and localhost are allowed.
func (w *Workspace) shotTarget(args map[string]string) (string, error) {
	if raw := strings.TrimSpace(args["url"]); raw != "" {
		u, err := url.Parse(raw)
		if err != nil || (u.Scheme != "http" && u.Scheme != "https") {
			return "", errors.New("url muss mit http:// oder https:// beginnen")
		}
		switch strings.ToLower(u.Hostname()) {
		case "localhost", "127.0.0.1", "::1":
		default:
			return "", errors.New("Es sind nur Seiten auf diesem Computer erlaubt (localhost). Fremde Webseiten kann dieses Werkzeug nicht öffnen")
		}
		return u.String(), nil
	}
	p, err := w.Resolve(args["path"])
	if err != nil {
		return "", err
	}
	if st, err := os.Stat(p); err != nil || !st.Mode().IsRegular() {
		return "", fmt.Errorf("Datei existiert nicht: %s", w.display(p))
	}
	switch strings.ToLower(filepath.Ext(p)) {
	case ".html", ".htm", ".svg":
	default:
		return "", errors.New("Nur .html, .htm und .svg können angeschaut werden")
	}
	fu := url.URL{Scheme: "file", Path: filepath.ToSlash(p)}
	if runtime.GOOS == "windows" {
		fu.Path = "/" + filepath.ToSlash(p)
	}
	return fu.String(), nil
}

func shotSize(args map[string]string) (int, int) {
	clamp := func(s string, def, lo, hi int) int {
		n, err := strconv.Atoi(strings.TrimSpace(s))
		if err != nil || n == 0 {
			return def
		}
		if n < lo {
			return lo
		}
		if n > hi {
			return hi
		}
		return n
	}
	return clamp(args["width"], 1280, 320, 1920), clamp(args["height"], 800, 300, 4000)
}

// ScreenshotPage returns the PNG bytes of the rendered page.
func (w *Workspace) ScreenshotPage(args map[string]string) (string, []byte, error) {
	target, err := w.shotTarget(args)
	if err != nil {
		return "", nil, err
	}
	browser, err := findBrowser()
	if err != nil {
		return "", nil, err
	}
	width, height := shotSize(args)
	dir, err := os.MkdirTemp("", "family-ai-shot-")
	if err != nil {
		return "", nil, err
	}
	defer os.RemoveAll(dir)
	out := filepath.Join(dir, "shot.png")
	ctx, cancel := context.WithTimeout(context.Background(), shotTimeout)
	defer cancel()
	cmd := exec.CommandContext(ctx, browser,
		"--headless=new", "--disable-gpu", "--hide-scrollbars", "--no-first-run", "--no-default-browser-check",
		"--disable-extensions", "--force-device-scale-factor=1", "--user-data-dir="+filepath.Join(dir, "profile"),
		fmt.Sprintf("--window-size=%d,%d", width, height), "--virtual-time-budget=3000",
		"--screenshot="+out, target)
	msg, runErr := cmd.CombinedOutput()
	if ctx.Err() != nil {
		return "", nil, errors.New("Zeitüberschreitung: Die Seite wurde nicht rechtzeitig fertig")
	}
	data, err := os.ReadFile(out)
	if err != nil || len(data) == 0 {
		detail := strings.TrimSpace(string(msg))
		if len(detail) > 300 {
			detail = detail[:300]
		}
		return "", nil, fmt.Errorf("Der Browser hat kein Bild geliefert (%v) %s", runErr, detail)
	}
	return "seite.png", data, nil
}
