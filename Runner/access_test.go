package main

import (
	"os"
	"path/filepath"
	"strings"
	"testing"
)

// fakeHome legt Benutzer- und Einstellungsordner in ein Wegwerfverzeichnis, damit die Sperrliste testbar ist.
func fakeHome(t *testing.T) string {
	t.Helper()
	home := t.TempDir()
	if real, err := filepath.EvalSymlinks(home); err == nil {
		home = real
	}
	t.Setenv("HOME", home)
	t.Setenv("USERPROFILE", home)
	t.Setenv("XDG_CONFIG_HOME", filepath.Join(home, ".config"))
	t.Setenv("AppData", filepath.Join(home, "AppData", "Roaming"))
	old := homeDir
	homeDir = func() (string, error) { return home, nil }
	t.Cleanup(func() { homeDir = old })
	return home
}

func mkdir(t *testing.T, parts ...string) string {
	t.Helper()
	p := filepath.Join(parts...)
	if err := os.MkdirAll(p, 0o755); err != nil {
		t.Fatal(err)
	}
	real, err := filepath.EvalSymlinks(p)
	if err != nil {
		t.Fatal(err)
	}
	return real
}

func TestAccessNeedsGrant(t *testing.T) {
	fakeHome(t)
	ws := newWS(t)
	other := mkdir(t, t.TempDir(), "plugins")
	f := filepath.Join(other, "a.yml")
	_ = os.WriteFile(f, []byte("x"), 0o644)
	if _, err := ws.ReadFile(map[string]string{"path": f}); err == nil {
		t.Fatal("ohne Freigabe darf nichts außerhalb gelesen werden")
	}
	if _, err := ws.WriteFile(map[string]string{"path": filepath.Join(other, "b.yml"), "content": "x"}); err == nil {
		t.Fatal("ohne Freigabe darf nichts außerhalb geschrieben werden")
	}
}

func TestAccessReadOnlyGrant(t *testing.T) {
	fakeHome(t)
	ws := newWS(t)
	other := mkdir(t, t.TempDir(), "plugins")
	f := filepath.Join(other, "a.yml")
	_ = os.WriteFile(f, []byte("hallo"), 0o644)
	if _, err := ws.RequestAccess(map[string]string{"path": other}); err != nil {
		t.Fatal(err)
	}
	if out, err := ws.ReadFile(map[string]string{"path": f}); err != nil || out != "hallo" {
		t.Fatalf("lesen nach Freigabe: %q %v", out, err)
	}
	if _, err := ws.ListFiles(map[string]string{"path": other}); err != nil {
		t.Fatal(err)
	}
	for name, fn := range map[string]func() error{
		"write": func() error {
			_, e := ws.WriteFile(map[string]string{"path": filepath.Join(other, "n.yml"), "content": "x"})
			return e
		},
		"edit": func() error {
			_, e := ws.EditFile(map[string]string{"path": f, "old_text": "hallo", "new_text": "x"})
			return e
		},
		"mkdir":  func() error { _, e := ws.MakeDir(map[string]string{"path": filepath.Join(other, "d")}); return e },
		"delete": func() error { _, e := ws.DeleteFile(map[string]string{"path": f}); return e },
		"copy-in": func() error {
			_ = os.WriteFile(filepath.Join(ws.Root, "p.jar"), []byte("j"), 0o644)
			_, e := ws.CopyFile(map[string]string{"from": "p.jar", "to": filepath.Join(other, "p.jar")})
			return e
		},
	} {
		err := fn()
		if err == nil || !strings.Contains(err.Error(), "nur zum Lesen") {
			t.Errorf("%s in nur lesend freigegebenem Ordner muss scheitern, war: %v", name, err)
		}
	}
	if b, _ := os.ReadFile(f); string(b) != "hallo" {
		t.Fatal("Datei wurde verändert")
	}
}

func TestAccessWriteGrantCopyJar(t *testing.T) {
	fakeHome(t)
	ws := newWS(t)
	plugins := mkdir(t, t.TempDir(), "plugins")
	if _, err := ws.RequestAccess(map[string]string{"path": plugins, "mode": "write"}); err != nil {
		t.Fatal(err)
	}
	_ = os.WriteFile(filepath.Join(ws.Root, "Star.jar"), []byte("jar"), 0o644)
	out, err := ws.CopyFile(map[string]string{"from": "Star.jar", "to": filepath.Join(plugins, "Star.jar")})
	if err != nil {
		t.Fatal(err)
	}
	if !strings.Contains(out, plugins) {
		t.Errorf("Ausgabe soll den absoluten Zielpfad nennen: %q", out)
	}
	if b, _ := os.ReadFile(filepath.Join(plugins, "Star.jar")); string(b) != "jar" {
		t.Fatal("Jar nicht kopiert")
	}
	// bestehende Datei wird nie überschrieben
	if _, err := ws.CopyFile(map[string]string{"from": "Star.jar", "to": filepath.Join(plugins, "Star.jar")}); err == nil {
		t.Fatal("copy_file darf nicht überschreiben")
	}
	// Bestand lesen, ändern
	if _, err := ws.WriteFile(map[string]string{"path": filepath.Join(plugins, "StarTools", "config.yml"), "content": "a: 1\n"}); err != nil {
		t.Fatal(err)
	}
	if _, err := ws.EditFile(map[string]string{"path": filepath.Join(plugins, "StarTools", "config.yml"), "old_text": "a: 1", "new_text": "a: 2"}); err != nil {
		t.Fatal(err)
	}
	// der freigegebene Ordner selbst ist unantastbar
	if _, err := ws.DeleteFile(map[string]string{"path": plugins}); err == nil {
		t.Fatal("Freigabe-Ordner darf nicht gelöscht werden")
	}
	if _, err := ws.MoveFile(map[string]string{"from": plugins, "to": filepath.Join(ws.Root, "x")}); err == nil {
		t.Fatal("Freigabe-Ordner darf nicht verschoben werden")
	}
	// ein Nachbarordner bleibt gesperrt
	sibling := mkdir(t, filepath.Dir(plugins), "world")
	if _, err := ws.WriteFile(map[string]string{"path": filepath.Join(sibling, "x"), "content": "x"}); err == nil {
		t.Fatal("Nachbarordner darf nicht erreichbar sein")
	}
	// auch ein Pfad mit .. aus der Freigabe heraus nicht
	if _, err := ws.ReadFile(map[string]string{"path": filepath.Join(plugins, "..", "world", "x")}); err == nil {
		t.Fatal(".. aus der Freigabe heraus muss scheitern")
	}
}

func TestAccessSymlinkOutOfGrant(t *testing.T) {
	fakeHome(t)
	ws := newWS(t)
	plugins := mkdir(t, t.TempDir(), "plugins")
	secret := mkdir(t, t.TempDir(), "secret")
	_ = os.WriteFile(filepath.Join(secret, "s.txt"), []byte("geheim"), 0o644)
	if err := os.Symlink(secret, filepath.Join(plugins, "link")); err != nil {
		t.Skip("symlinks not available:", err)
	}
	if _, err := ws.RequestAccess(map[string]string{"path": plugins, "mode": "write"}); err != nil {
		t.Fatal(err)
	}
	if _, err := ws.ReadFile(map[string]string{"path": filepath.Join(plugins, "link", "s.txt")}); err == nil {
		t.Fatal("Symlink aus der Freigabe heraus muss scheitern")
	}
	if _, err := ws.WriteFile(map[string]string{"path": filepath.Join(plugins, "link", "evil"), "content": "x"}); err == nil {
		t.Fatal("Schreiben durch Symlink aus der Freigabe heraus muss scheitern")
	}
}

func TestAccessUpgradeAndCovered(t *testing.T) {
	fakeHome(t)
	ws := newWS(t)
	plugins := mkdir(t, t.TempDir(), "plugins")
	sub := mkdir(t, plugins, "StarTools")
	if c, err := ws.Covered(map[string]string{"path": plugins}); err != nil || c {
		t.Fatalf("noch nicht freigegeben: %v %v", c, err)
	}
	_, _ = ws.RequestAccess(map[string]string{"path": plugins})
	if c, _ := ws.Covered(map[string]string{"path": sub}); !c {
		t.Error("Unterordner einer Lese-Freigabe ist schon erreichbar")
	}
	if c, _ := ws.Covered(map[string]string{"path": sub, "mode": "write"}); c {
		t.Error("Schreiben ist mit Lese-Freigabe noch nicht erreichbar")
	}
	_, _ = ws.RequestAccess(map[string]string{"path": plugins, "mode": "write"})
	if c, _ := ws.Covered(map[string]string{"path": sub, "mode": "write"}); !c {
		t.Error("nach Erweiterung ist Schreiben erreichbar")
	}
	if len(ws.grants) != 1 {
		t.Errorf("gleicher Ordner darf nur eine Freigabe haben: %d", len(ws.grants))
	}
	if c, _ := ws.Covered(map[string]string{"path": ws.Root}); !c {
		t.Error("der Arbeitsordner braucht keine Freigabe")
	}
}

func TestAccessForbiddenFolders(t *testing.T) {
	home := fakeHome(t)
	ws := newWS(t)
	cfgDir := filepath.Dir(configPath())
	_ = os.MkdirAll(cfgDir, 0o755)
	ssh := mkdir(t, home, ".ssh")
	docs := mkdir(t, home, "Documents")
	root := string(filepath.Separator)
	if v := filepath.VolumeName(home); v != "" {
		root = v + root
	}
	cases := map[string]string{
		"Laufwerkswurzel":        root,
		"Benutzerordner":         home,
		"Eltern des Benutzers":   filepath.Dir(home),
		".ssh":                   ssh,
		"Unterordner von .ssh":   mkdir(t, ssh, "keys"),
		"Runner-Einstellungen":   cfgDir,
		"relativer Pfad":         "plugins",
		"nicht vorhandener Pfad": filepath.Join(home, "gibtsnicht"),
	}
	for name, p := range cases {
		if _, err := ws.RequestAccess(map[string]string{"path": p, "mode": "write"}); err == nil {
			t.Errorf("%s (%s) darf nicht freigebbar sein", name, p)
		}
	}
	if len(ws.grants) != 0 {
		t.Fatalf("abgelehnte Anfragen dürfen nichts eintragen: %v", ws.grants)
	}
	// ein normaler Ordner im Benutzerordner geht
	if _, err := ws.RequestAccess(map[string]string{"path": docs}); err != nil {
		t.Errorf("Documents sollte freigebbar sein: %v", err)
	}
	if _, err := ws.RequestAccess(map[string]string{"path": docs, "mode": "bogus"}); err == nil {
		t.Error("unbekannter Modus muss abgelehnt werden")
	}
}

func TestRequestAccessConfirmationRules(t *testing.T) {
	// ein neuer Ordner wird immer bestätigt – auch mit allow-all und im Auto-Modus
	for _, c := range []Config{{}, {AllowAll: true}, {AutoMode: true}, {AllowWrites: true}} {
		if !needsConfirmationFor("request_access", nil, c) {
			t.Errorf("request_access muss immer fragen: %+v", c)
		}
	}
}

func TestRunRequestAccess(t *testing.T) {
	fakeHome(t)
	ws := newWS(t)
	plugins := mkdir(t, t.TempDir(), "plugins")
	asked := 0
	answer := true
	old := confirmFn
	confirmFn = func(title, text string) bool {
		asked++
		if !strings.Contains(text, plugins) {
			t.Errorf("Nachfrage muss den Ordner nennen: %q", text)
		}
		return answer
	}
	defer func() { confirmFn = old }()
	job := Job{ID: "1", Tool: "request_access", Args: map[string]string{"path": plugins, "mode": "write", "reason": "Plugin ablegen"}}

	// Schalter aus: keine Nachfrage, keine Freigabe
	ok, msg, _ := run(job, ws, Config{AutoMode: true, AllowAll: true}, nil)
	if ok || asked != 0 || len(ws.grants) != 0 || !strings.Contains(msg, "ausgeschaltet") {
		t.Fatalf("Schalter aus: ok=%v asked=%d grants=%d msg=%q", ok, asked, len(ws.grants), msg)
	}
	// Schalter an, Person lehnt ab
	answer = false
	ok, _, _ = run(job, ws, Config{AllowExtraFolders: true}, nil)
	if ok || asked != 1 || len(ws.grants) != 0 {
		t.Fatalf("abgelehnt: ok=%v asked=%d grants=%d", ok, asked, len(ws.grants))
	}
	// Schalter an, Person erlaubt (auch im Auto-Modus wird gefragt)
	answer = true
	ok, msg, _ = run(job, ws, Config{AllowExtraFolders: true, AutoMode: true}, nil)
	if !ok || asked != 2 || len(ws.grants) != 1 || !strings.Contains(msg, "Freigegeben") {
		t.Fatalf("erlaubt: ok=%v asked=%d grants=%d msg=%q", ok, asked, len(ws.grants), msg)
	}
	// nochmal dieselbe Anfrage: schon erreichbar, keine neue Nachfrage
	ok, msg, _ = run(job, ws, Config{AllowExtraFolders: true}, nil)
	if !ok || asked != 2 || !strings.Contains(msg, "Schon erreichbar") {
		t.Fatalf("zweite Anfrage: ok=%v asked=%d msg=%q", ok, asked, msg)
	}
	// verbotener Ordner: Fehler ohne Nachfrage
	bad := Job{ID: "2", Tool: "request_access", Args: map[string]string{"path": string(filepath.Separator)}}
	ok, _, _ = run(bad, ws, Config{AllowExtraFolders: true}, nil)
	if ok || asked != 2 {
		t.Fatalf("verbotener Ordner: ok=%v asked=%d", ok, asked)
	}
	// Schreiben im freigegebenen Ordner folgt den normalen Regeln (hier: fragt wie write_file)
	w := Job{ID: "3", Tool: "write_file", Args: map[string]string{"path": filepath.Join(plugins, "x.yml"), "content": "a"}}
	ok, _, _ = run(w, ws, Config{AllowExtraFolders: true}, nil)
	if !ok || asked != 3 {
		t.Fatalf("write_file im Freigabe-Ordner: ok=%v asked=%d", ok, asked)
	}
	// Schalter aus lässt bestehende Freigaben nicht per Neuanfrage wachsen
	other := mkdir(t, t.TempDir(), "other")
	ok, _, _ = run(Job{ID: "4", Tool: "request_access", Args: map[string]string{"path": other}}, ws, Config{}, nil)
	if ok || len(ws.grants) != 1 {
		t.Fatalf("zweiter Ordner bei ausgeschaltetem Schalter: ok=%v grants=%d", ok, len(ws.grants))
	}
}

// Schreiben in einen nur lesbar freigegebenen Ordner fragt immer nach (auch mit allow-all/Auto-Modus),
// die Zustimmung hebt die Freigabe auf „schreiben“, und danach gelten die normalen Regeln.
func TestWriteIntoReadOnlyGrantAsks(t *testing.T) {
	fakeHome(t)
	ws := newWS(t)
	plugins := mkdir(t, t.TempDir(), "plugins")
	if _, err := ws.RequestAccess(map[string]string{"path": plugins, "mode": "read"}); err != nil {
		t.Fatal(err)
	}
	asked, answer := 0, false
	old := confirmFn
	confirmFn = func(title, text string) bool {
		asked++
		if !strings.Contains(text, plugins) || !strings.Contains(text, "nur zum Lesen") {
			t.Errorf("Nachfrage muss Ordner und Lesezugriff nennen: %q", text)
		}
		return answer
	}
	defer func() { confirmFn = old }()
	target := filepath.Join(plugins, "x.yml")
	w := Job{ID: "1", Tool: "write_file", Args: map[string]string{"path": target, "content": "a"}}
	cfg := Config{AllowExtraFolders: true, AllowAll: true, AutoMode: true}

	ok, _, _ := run(w, ws, cfg, nil)
	if ok || asked != 1 {
		t.Fatalf("abgelehnt: ok=%v asked=%d", ok, asked)
	}
	if _, err := os.Stat(target); err == nil {
		t.Fatal("Datei darf nicht entstehen")
	}
	answer = true
	ok, msg, _ := run(w, ws, cfg, nil)
	if !ok || asked != 2 {
		t.Fatalf("erlaubt: ok=%v asked=%d msg=%q", ok, asked, msg)
	}
	// Jetzt schreibbar: mit allow-all keine weitere Nachfrage
	w2 := Job{ID: "2", Tool: "write_file", Args: map[string]string{"path": filepath.Join(plugins, "y.yml"), "content": "b"}}
	ok, _, _ = run(w2, ws, cfg, nil)
	if !ok || asked != 2 {
		t.Fatalf("nach Freigabe: ok=%v asked=%d", ok, asked)
	}
	// Im Arbeitsordner wird dadurch nichts zusätzlich gefragt
	in := Job{ID: "3", Tool: "write_file", Args: map[string]string{"path": "z.txt", "content": "c"}}
	ok, _, _ = run(in, ws, cfg, nil)
	if !ok || asked != 2 {
		t.Fatalf("Arbeitsordner: ok=%v asked=%d", ok, asked)
	}
}

// Konsolenbefehle fragt der Runner immer ab (nur Bestätigung, ausgeführt wird auf dem Server).
func TestMinecraftConfirmAlwaysAsks(t *testing.T) {
	fakeHome(t)
	ws := newWS(t)
	asked, answer := 0, false
	old := confirmFn
	confirmFn = func(title, text string) bool {
		asked++
		if !strings.Contains(text, "lp group owner info") || !strings.Contains(text, "survival") {
			t.Errorf("Nachfrage muss Server und Befehl nennen: %q", text)
		}
		return answer
	}
	defer func() { confirmFn = old }()
	job := Job{ID: "1", Tool: "minecraft_confirm", Args: map[string]string{"server": "survival", "command": "lp group owner info"}}
	cfg := Config{AllowAll: true, AutoMode: true, AllowWrites: true}
	if ok, _, _ := run(job, ws, cfg, nil); ok || asked != 1 {
		t.Fatalf("abgelehnt: ok=%v asked=%d", ok, asked)
	}
	answer = true
	if ok, _, _ := run(job, ws, cfg, nil); !ok || asked != 2 {
		t.Fatalf("erlaubt: ok=%v asked=%d", ok, asked)
	}
}
