package main

import (
	"errors"
	"fmt"
	"os"
	"path/filepath"
	"runtime"
	"strings"
)

// Zusätzliche Ordner außerhalb des Arbeitsordners (Werkzeug request_access).
// Die Freigabe gilt nur im Speicher dieses Prozesses (bis zum Neustart des Runners), wird nie in
// config.json geschrieben und setzt den Schalter AllowExtraFolders voraus. Die Person bestätigt jede
// Freigabe am Computer (oder im Chat); weder AllowAll noch der Auto-Modus überspringen das.

type grant struct {
	Path  string // aufgelöster Pfad (ohne Symlinks)
	Write bool
}

// homeDir und sensitiveHomeDirs sind für Tests austauschbar.
var homeDir = os.UserHomeDir

// Ordner im Benutzerordner, die nie freigegeben werden (Schlüssel, Zugangsdaten, Programmdaten).
var sensitiveHomeDirs = []string{".ssh", ".aws", ".gnupg", ".kube", ".docker", ".config", "Library", "AppData"}

func systemDirs() []string {
	switch runtime.GOOS {
	case "windows":
		var out []string
		for _, k := range []string{"SystemRoot", "ProgramFiles", "ProgramFiles(x86)", "ProgramData"} {
			if v := os.Getenv(k); v != "" {
				out = append(out, v)
			}
		}
		return out
	case "darwin":
		return []string{"/System", "/Library", "/etc", "/private/etc", "/usr", "/bin", "/sbin", "/dev", "/private/var/db"}
	default:
		return []string{"/etc", "/usr", "/bin", "/sbin", "/lib", "/lib64", "/boot", "/dev", "/proc", "/sys", "/root"}
	}
}

// forbiddenGrant nennt den Grund, warum ein (aufgelöster) Ordner nie freigegeben wird, sonst "".
func forbiddenGrant(real string) string {
	if vol := filepath.VolumeName(real); real == vol || real == vol+string(filepath.Separator) || real == string(filepath.Separator) {
		return "Laufwerke und Freigaben als Ganzes sind nicht freigebbar, nur ein Ordner darin"
	}
	if home, err := homeDir(); err == nil && home != "" {
		if h, err := evalExisting(home); err == nil {
			home = h
		}
		if within(real, home) {
			return "der Benutzerordner (und alles, was ihn enthält) ist nicht freigebbar"
		}
		for _, n := range sensitiveHomeDirs {
			if within(filepath.Join(home, n), real) {
				return "dieser Ordner enthält Zugangsdaten oder Programmdaten und ist nicht freigebbar"
			}
		}
	}
	if cfg, err := evalExisting(filepath.Dir(configPath())); err == nil && (within(cfg, real) || within(real, cfg)) {
		return "der Ordner der Runner-Einstellungen ist nicht freigebbar"
	}
	for _, s := range systemDirs() {
		if sd, err := evalExisting(s); err == nil && within(sd, real) {
			return "Systemordner sind nicht freigebbar"
		}
	}
	return ""
}

// CheckAccess prüft eine Freigabe-Anfrage, ohne etwas zu ändern: gibt den aufgelösten Ordner und den Modus zurück.
func (w *Workspace) CheckAccess(args map[string]string) (string, bool, error) {
	raw := strings.TrimSpace(args["path"])
	if raw == "" {
		return "", false, errors.New("path fehlt (absoluter Pfad des Ordners)")
	}
	p, err := expandHome(raw)
	if err != nil {
		return "", false, err
	}
	if !filepath.IsAbs(p) {
		return "", false, errors.New("Für Ordner außerhalb des Arbeitsordners ist ein absoluter Pfad nötig (z. B. Z:\\server\\plugins oder /Volumes/…)")
	}
	real, err := evalExisting(filepath.Clean(p))
	if err != nil {
		return "", false, err
	}
	if st, err := os.Stat(real); err != nil || !st.IsDir() {
		return "", false, fmt.Errorf("Ordner existiert nicht: %s", real)
	}
	if reason := forbiddenGrant(real); reason != "" {
		return "", false, fmt.Errorf("Diesen Ordner kann die Person nicht freigeben: %s", reason)
	}
	switch strings.ToLower(strings.TrimSpace(args["mode"])) {
	case "", "read", "lesen":
		return real, false, nil
	case "write", "schreiben", "readwrite":
		return real, true, nil
	}
	return "", false, errors.New(`mode muss "read" oder "write" sein`)
}

// covered sagt, ob der Ordner schon erreichbar ist (Arbeitsordner oder bestehende Freigabe mit passendem Modus).
func (w *Workspace) covered(real string, write bool) bool {
	if within(w.Root, real) {
		return true
	}
	w.mu.RLock()
	defer w.mu.RUnlock()
	for _, g := range w.grants {
		if within(g.Path, real) && (g.Write || !write) {
			return true
		}
	}
	return false
}

// Covered ist die Prüfung vor der Nachfrage: schon freigegeben (oder im Arbeitsordner) → nichts zu fragen.
func (w *Workspace) Covered(args map[string]string) (bool, error) {
	real, write, err := w.CheckAccess(args)
	if err != nil {
		return false, err
	}
	return w.covered(real, write), nil
}

// RequestAccess trägt die Freigabe ein (nach der Bestätigung der Person).
func (w *Workspace) RequestAccess(args map[string]string) (string, error) {
	real, write, err := w.CheckAccess(args)
	if err != nil {
		return "", err
	}
	mode := "nur lesen"
	if write {
		mode = "lesen und schreiben"
	}
	if within(w.Root, real) {
		return "Dieser Ordner liegt schon im Arbeitsordner, keine Freigabe nötig.", nil
	}
	w.mu.Lock()
	defer w.mu.Unlock()
	for i, g := range w.grants {
		if g.Path == real {
			if write {
				w.grants[i].Write = true
			}
			return fmt.Sprintf("Freigegeben: %s (%s). Gilt, bis der Runner neu startet. Pfade dort immer absolut angeben.", real, mode), nil
		}
	}
	w.grants = append(w.grants, grant{Path: real, Write: write})
	return fmt.Sprintf("Freigegeben: %s (%s). Gilt, bis der Runner neu startet. Pfade dort immer absolut angeben.", real, mode), nil
}

// resolveIn löst einen Pfad auf und lässt ihn nur im Arbeitsordner oder (lesend/schreibend) in einer Freigabe zu.
func (w *Workspace) resolveIn(rel string, write bool) (string, error) {
	rel = strings.TrimSpace(rel)
	var p string
	if filepath.IsAbs(rel) {
		p = filepath.Clean(rel)
	} else {
		p = filepath.Join(w.Root, rel)
	}
	real, err := evalExisting(p)
	if err != nil {
		return "", err
	}
	if within(w.Root, real) {
		return real, nil
	}
	w.mu.RLock()
	defer w.mu.RUnlock()
	for _, g := range w.grants {
		if within(g.Path, real) {
			if write && !g.Write {
				return "", fmt.Errorf("Der Ordner %s ist nur zum Lesen freigegeben (Schreiben: request_access mit mode \"write\" anfragen)", g.Path)
			}
			return real, nil
		}
	}
	return "", errors.New("Pfad liegt außerhalb des Arbeitsordners (weitere Ordner nur nach request_access)")
}

// Resolve: lesender Zugriff (Arbeitsordner + Freigaben).
func (w *Workspace) Resolve(rel string) (string, error) { return w.resolveIn(rel, false) }

// ResolveWrite: schreibender Zugriff (Arbeitsordner + Freigaben mit Schreibrecht).
func (w *Workspace) ResolveWrite(rel string) (string, error) { return w.resolveIn(rel, true) }

// isRoot: der Arbeitsordner oder ein freigegebener Ordner selbst (nie löschen/verschieben).
func (w *Workspace) isRoot(p string) bool {
	if p == w.Root {
		return true
	}
	w.mu.RLock()
	defer w.mu.RUnlock()
	for _, g := range w.grants {
		if p == g.Path {
			return true
		}
	}
	return false
}

// writeTargets nennt die Pfade, die ein Schreibwerkzeug verändern würde.
func writeTargets(job Job) []string {
	a := job.Args
	switch job.Tool {
	case "write_file", "save_image", "save_file", "edit_file", "make_dir", "delete_file":
		return []string{a["path"]}
	case "copy_file":
		return []string{a["to"]}
	case "move_file":
		return []string{a["from"], a["to"]}
	}
	return nil
}

// grantOf liefert die Freigabe, in der ein (aufgelöster) Pfad liegt.
func (w *Workspace) grantOf(real string) (grant, bool) {
	w.mu.RLock()
	defer w.mu.RUnlock()
	for _, g := range w.grants {
		if within(g.Path, real) {
			return g, true
		}
	}
	return grant{}, false
}

// readOnlyGrantFor liefert den nur lesbar freigegebenen Ordner, in dem ein Schreibwerkzeug etwas ändern würde, sonst "".
func (w *Workspace) readOnlyGrantFor(job Job) string {
	for _, rel := range writeTargets(job) {
		rel = strings.TrimSpace(rel)
		if rel == "" || !filepath.IsAbs(rel) {
			continue
		}
		real, err := evalExisting(filepath.Clean(rel))
		if err != nil || within(w.Root, real) {
			continue
		}
		if g, ok := w.grantOf(real); ok && !g.Write {
			return g.Path
		}
	}
	return ""
}

// upgradeGrant erlaubt in einem bestehenden Ordner auch das Schreiben (nach Bestätigung).
func (w *Workspace) upgradeGrant(folder string) {
	w.mu.Lock()
	defer w.mu.Unlock()
	for i, g := range w.grants {
		if g.Path == folder {
			w.grants[i].Write = true
		}
	}
}
