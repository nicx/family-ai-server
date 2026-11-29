package main

import (
	"bytes"
	"encoding/base64"
	"os"
	"path/filepath"
	"regexp"
	"runtime"
	"strings"
	"testing"
	"time"
)

func newWS(t *testing.T) *Workspace {
	t.Helper()
	dir := t.TempDir()
	ws, err := NewWorkspace(dir)
	if err != nil {
		t.Fatal(err)
	}
	return ws
}

func TestResolveStaysInside(t *testing.T) {
	ws := newWS(t)
	outside := t.TempDir()
	for _, p := range []string{"../x", "a/../../x", outside, filepath.Join(outside, "y"), "/etc/passwd"} {
		if _, err := ws.Resolve(p); err == nil {
			t.Errorf("%q should be rejected", p)
		}
	}
	for _, p := range []string{"", ".", "a/b.txt", "a/../b.txt", filepath.Join(ws.Root, "c.txt")} {
		if _, err := ws.Resolve(p); err != nil {
			t.Errorf("%q should be allowed: %v", p, err)
		}
	}
}

func TestSymlinkEscapeRejected(t *testing.T) {
	ws := newWS(t)
	outside := t.TempDir()
	if err := os.Symlink(outside, filepath.Join(ws.Root, "link")); err != nil {
		t.Skip("symlinks not available:", err)
	}
	if _, err := ws.WriteFile(map[string]string{"path": "link/evil.txt", "content": "x"}); err == nil {
		t.Fatal("write through symlink to outside must fail")
	}
	if _, err := os.Stat(filepath.Join(outside, "evil.txt")); err == nil {
		t.Fatal("file was written outside the workspace")
	}
}

func TestWriteReadList(t *testing.T) {
	ws := newWS(t)
	if _, err := ws.WriteFile(map[string]string{"path": "src/main.py", "content": "print('hallo ä')\n"}); err != nil {
		t.Fatal(err)
	}
	if _, err := ws.WriteFile(map[string]string{"path": "node_modules/x.js", "content": "x"}); err != nil {
		t.Fatal(err)
	}
	got, err := ws.ReadFile(map[string]string{"path": "src/main.py"})
	if err != nil || got != "print('hallo ä')\n" {
		t.Fatalf("read: %q %v", got, err)
	}
	list, _ := ws.ListFiles(map[string]string{})
	if !strings.Contains(list, "src/main.py") || strings.Contains(list, "node_modules") {
		t.Fatalf("list: %s", list)
	}
	if _, err := ws.WriteFile(map[string]string{"path": "", "content": "x"}); err == nil {
		t.Fatal("writing the workspace root itself must fail")
	}
}

func TestRunCommand(t *testing.T) {
	ws := newWS(t)
	out, err := ws.RunCommand(map[string]string{"command": "echo hallo welt"})
	if err != nil || !strings.HasPrefix(out, "Exit-Code 0") || !strings.Contains(out, "hallo welt") {
		t.Fatalf("%q %v", out, err)
	}
	out, _ = ws.RunCommand(map[string]string{"command": "exit 3"})
	if !strings.HasPrefix(out, "Exit-Code 3") {
		t.Fatalf("%q", out)
	}
}

func TestConfirmationPolicy(t *testing.T) {
	def := Config{}
	if !needsConfirmation("run_command", def) || !needsConfirmation("write_file", def) || needsConfirmation("read_file", def) {
		t.Fatal("default: commands and writes need confirmation, reading does not")
	}
	if needsConfirmation("write_file", Config{AllowWrites: true}) || !needsConfirmation("run_command", Config{AllowWrites: true}) {
		t.Fatal("allow-writes")
	}
	if needsConfirmation("run_command", Config{AllowAll: true}) {
		t.Fatal("allow-all")
	}
}

func TestQueryUsesPercent20(t *testing.T) {
	q := query(map[string][]string{"platform": {"Windows (amd64)"}, "workspace": {`C:\Users\A B\x+y`}})
	if strings.Contains(q, "+") && !strings.Contains(q, "%2B") || strings.Contains(q, "A+B") {
		t.Fatalf("%s", q)
	}
}

func TestShorten(t *testing.T) {
	s := strings.Repeat("ä", maxOutput)
	out := shorten(s)
	if len(out) > maxOutput+100 || !strings.Contains(out, "gekürzt") {
		t.Fatalf("len %d", len(out))
	}
}

func TestLogRotates(t *testing.T) {
	dir := t.TempDir()
	t.Setenv("HOME", dir)
	t.Setenv("XDG_CONFIG_HOME", dir)
	logFile, logSize = nil, 0
	line := strings.Repeat("x", 1000)
	for i := 0; i < 2600; i++ { // ~2.6 MB
		writeLog(line)
	}
	logMu.Lock()
	logFile.Close()
	logFile = nil
	logMu.Unlock()
	st, err := os.Stat(logPath())
	if err != nil || st.Size() > logMax+2000 {
		t.Fatalf("current log too big: %v %v", st, err)
	}
	if _, err := os.Stat(logPath() + ".1"); err != nil {
		t.Fatal("no rotated file")
	}
	if _, err := os.Stat(logPath() + ".2"); err == nil {
		t.Fatal("old logs pile up")
	}
}

func TestSaveImage(t *testing.T) {
	ws, err := NewWorkspace(t.TempDir())
	if err != nil {
		t.Fatal(err)
	}
	png := []byte("\x89PNG\r\n\x1a\n" + strings.Repeat("x", 50))
	enc := base64.StdEncoding.EncodeToString(png)
	if _, err := ws.SaveImage(map[string]string{"path": "img/header.png", "data": enc}); err != nil {
		t.Fatal(err)
	}
	if b, _ := os.ReadFile(filepath.Join(ws.Root, "img", "header.png")); !bytes.Equal(b, png) {
		t.Fatal("content differs")
	}
	for name, args := range map[string]map[string]string{
		"not an image":  {"path": "a.png", "data": base64.StdEncoding.EncodeToString([]byte("#!/bin/sh\nrm -rf ~"))},
		"script suffix": {"path": "a.sh", "data": enc},
		"outside":       {"path": "../a.png", "data": enc},
		"bad base64":    {"path": "a.png", "data": "***"},
	} {
		if _, err := ws.SaveImage(args); err == nil {
			t.Fatalf("%s must fail", name)
		}
	}
	if !needsConfirmation("save_image", Config{}) || needsConfirmation("save_image", Config{AllowWrites: true}) {
		t.Fatal("save_image is confirmed like write_file")
	}
}

func TestSearchFiles(t *testing.T) {
	ws := newWS(t)
	ws.WriteFile(map[string]string{"path": "src/a.go", "content": "package a\n// TODO: Fix das\n"})
	ws.WriteFile(map[string]string{"path": "src/b.txt", "content": "nichts\n"})
	ws.WriteFile(map[string]string{"path": "node_modules/x.go", "content": "todo hier\n"})
	if err := os.WriteFile(filepath.Join(ws.Root, "bin.dat"), []byte("todo\x00\x01"), 0o644); err != nil {
		t.Fatal(err)
	}
	got, err := ws.SearchFiles(map[string]string{"query": "todo"})
	if err != nil || got != "src/a.go:2: // TODO: Fix das" {
		t.Fatalf("content search: %q %v", got, err)
	}
	got, _ = ws.SearchFiles(map[string]string{"name": "*.GO"})
	if got != "src/a.go" {
		t.Fatalf("name search: %q", got)
	}
	got, _ = ws.SearchFiles(map[string]string{"query": "gibtsnicht"})
	if got != "Keine Treffer." {
		t.Fatalf("no hit: %q", got)
	}
	if _, err := ws.SearchFiles(map[string]string{}); err == nil {
		t.Fatal("empty search must fail")
	}
	if _, err := ws.SearchFiles(map[string]string{"query": "x", "path": "../"}); err == nil {
		t.Fatal("search outside must fail")
	}
}

func TestMakeMoveDelete(t *testing.T) {
	ws := newWS(t)
	if _, err := ws.MakeDir(map[string]string{"path": "a/b"}); err != nil {
		t.Fatal(err)
	}
	if _, err := ws.MakeDir(map[string]string{"path": "."}); err == nil {
		t.Fatal("root as name must fail")
	}
	ws.WriteFile(map[string]string{"path": "a/x.txt", "content": "1"})
	ws.WriteFile(map[string]string{"path": "y.txt", "content": "2"})
	if _, err := ws.MoveFile(map[string]string{"from": "a/x.txt", "to": "a/b/z.txt"}); err != nil {
		t.Fatal(err)
	}
	if _, err := os.Stat(filepath.Join(ws.Root, "a/b/z.txt")); err != nil {
		t.Fatal("moved file missing")
	}
	if _, err := ws.MoveFile(map[string]string{"from": "y.txt", "to": "a/b/z.txt"}); err == nil {
		t.Fatal("move must not overwrite")
	}
	if _, err := ws.MoveFile(map[string]string{"from": "a", "to": "a/b/c"}); err == nil {
		t.Fatal("folder into itself must fail")
	}
	if _, err := ws.MoveFile(map[string]string{"from": "y.txt", "to": "../out.txt"}); err == nil {
		t.Fatal("move outside must fail")
	}
	if _, err := ws.DeleteFile(map[string]string{"path": "a"}); err == nil {
		t.Fatal("non-empty folder must not be deleted")
	}
	if _, err := ws.DeleteFile(map[string]string{"path": "."}); err == nil {
		t.Fatal("workspace must not be deleted")
	}
	if _, err := ws.DeleteFile(map[string]string{"path": "a/b/z.txt"}); err != nil {
		t.Fatal(err)
	}
	if _, err := ws.DeleteFile(map[string]string{"path": "a/b"}); err != nil {
		t.Fatal("empty folder should be deletable:", err)
	}
	if _, err := ws.DeleteFile(map[string]string{"path": "nope"}); err == nil {
		t.Fatal("missing file must fail")
	}
}

func TestNewToolConfirmation(t *testing.T) {
	def := Config{}
	if needsConfirmation("search_files", def) {
		t.Fatal("search is read-only")
	}
	for _, tool := range []string{"make_dir", "move_file", "delete_file"} {
		if !needsConfirmation(tool, def) {
			t.Fatalf("%s must ask by default", tool)
		}
	}
	w := Config{AllowWrites: true}
	if needsConfirmation("make_dir", w) || needsConfirmation("move_file", w) || !needsConfirmation("delete_file", w) {
		t.Fatal("AllowWrites frees mkdir/move but never delete")
	}
	if needsConfirmation("delete_file", Config{AllowAll: true}) {
		t.Fatal("AllowAll frees everything")
	}
}

func TestParseSums(t *testing.T) {
	h := strings.Repeat("ab", 32)
	text := "deadbeef  other\n" + h + "  family-ai-runner-linux-x64\n" + strings.Repeat("cd", 32) + " *family-ai-runner-macos-x64\n"
	if got := parseSums(text, "family-ai-runner-linux-x64"); got != h {
		t.Fatalf("got %q", got)
	}
	if parseSums(text, "family-ai-runner-macos-x64") != strings.Repeat("cd", 32) {
		t.Fatal("binary marker not handled")
	}
	if parseSums(text, "other") != "" || parseSums(text, "nope") != "" {
		t.Fatal("short or missing hash must not match")
	}
}

func TestStampCompare(t *testing.T) {
	if !stampRe.MatchString("20261126150500") || stampRe.MatchString("2026-11-26") || stampRe.MatchString("") || stampRe.MatchString("<html>") {
		t.Fatal("stamp format")
	}
	if !("20261126150500" > "20261125235959") || "20261126150500" > "20261126150500" {
		t.Fatal("stamps must compare lexicographically")
	}
}

func TestSwapFile(t *testing.T) {
	dir := t.TempDir()
	target, tmp := filepath.Join(dir, "r"), filepath.Join(dir, "r.new")
	os.WriteFile(target, []byte("old"), 0o755)
	os.WriteFile(tmp, []byte("new"), 0o755)
	if err := swapFile(target, tmp); err != nil {
		t.Fatal(err)
	}
	if b, _ := os.ReadFile(target); string(b) != "new" {
		t.Fatalf("target = %q", b)
	}
	if _, err := os.Stat(tmp); err == nil && runtime.GOOS != "windows" {
		t.Fatal("tmp must be gone")
	}
}

func TestSaveFile(t *testing.T) {
	ws := newWS(t)
	enc := base64.StdEncoding.EncodeToString
	zipData := []byte("PK\x03\x04rest")
	out, err := ws.SaveFile(map[string]string{"path": "Lernen/KA1.docx", "data": enc(zipData)})
	if err != nil || !strings.Contains(out, "KA1.docx") {
		t.Fatalf("docx: %v %q", err, out)
	}
	out, err = ws.SaveFile(map[string]string{"path": "Lernen/KA1.docx", "data": enc(zipData)})
	if err != nil || !strings.Contains(out, "KA1 (2).docx") {
		t.Fatalf("existing file must not be overwritten: %v %q", err, out)
	}
	if _, err := ws.SaveFile(map[string]string{"path": "x.docx", "data": enc([]byte("kein zip"))}); err == nil {
		t.Fatal("fake docx accepted")
	}
	if _, err := ws.SaveFile(map[string]string{"path": "x.exe", "data": enc(zipData)}); err == nil {
		t.Fatal("exe accepted")
	}
	if _, err := ws.SaveFile(map[string]string{"path": "../out.pdf", "data": enc([]byte("%PDF-1.4"))}); err == nil {
		t.Fatal("path escape accepted")
	}
	if _, err := ws.SaveFile(map[string]string{"path": "a.txt", "data": enc([]byte("a\x00b"))}); err == nil {
		t.Fatal("binary text accepted")
	}
	if _, err := ws.SaveFile(map[string]string{"path": "a.csv", "data": enc([]byte("a;b\n1;2\n"))}); err != nil {
		t.Fatal(err)
	}
	if !needsConfirmation("save_file", Config{}) || needsConfirmation("save_file", Config{AllowWrites: true}) {
		t.Fatal("save_file asks like write_file")
	}
}

func TestAutoMode(t *testing.T) {
	auto := Config{AutoMode: true}
	yes := []string{"gradle build", ".\\gradlew.bat build", "./mvnw -q package && dir", "cd TimeBanPlugin && gradle.bat build", "java -version & javac -version",
		"where java & where mvn", "git status", "git log --oneline", "mvn -v | echo ok"}
	no := []string{"del /s /q *", "rm -rf x", "powershell -c 1", "python x.py", "gradle build > out.txt", "gradle build & del a.txt", "echo a & curl http://x",
		"git push", "git commit -m x", "cd .. && gradle build", "cd C:\\ && dir", "C:\\tools\\gradle.bat build", "..\\x.exe", "dir %USERPROFILE%", "java $(evil)", "gradle build `x`", "type secret.txt", "", "   "}
	for _, c := range yes {
		if !safeCommand(c) || needsConfirmationFor("run_command", map[string]string{"command": c}, auto) {
			t.Errorf("should run without asking: %q", c)
		}
	}
	for _, c := range no {
		if safeCommand(c) || !needsConfirmationFor("run_command", map[string]string{"command": c}, auto) {
			t.Errorf("must ask: %q", c)
		}
	}
	if !needsConfirmationFor("run_command", map[string]string{"command": "gradle build"}, Config{}) {
		t.Error("without auto mode every command asks")
	}
	if !needsConfirmationFor("delete_file", nil, auto) {
		t.Error("delete always asks in auto mode")
	}
	for _, tool := range []string{"write_file", "save_file", "save_image", "make_dir", "move_file"} {
		if needsConfirmationFor(tool, nil, auto) {
			t.Errorf("%s should not ask in auto mode", tool)
		}
	}
}

func TestEditFile(t *testing.T) {
	ws := newWS(t)
	p := filepath.Join(ws.Root, "a.txt")
	_ = os.WriteFile(p, []byte("eins\nzwei\nzwei\ndrei\n"), 0o644)
	if _, err := ws.EditFile(map[string]string{"path": "a.txt", "old_text": "zwei", "new_text": "2"}); err == nil || !strings.Contains(err.Error(), "2-mal") {
		t.Fatalf("ambiguous edit must fail: %v", err)
	}
	if out, err := ws.EditFile(map[string]string{"path": "a.txt", "old_text": "zwei", "new_text": "2", "replace_all": "true"}); err != nil || !strings.Contains(out, "2 Ersetzungen") {
		t.Fatalf("replace_all: %v %q", err, out)
	}
	if _, err := ws.EditFile(map[string]string{"path": "a.txt", "old_text": "drei", "new_text": "3"}); err != nil {
		t.Fatal(err)
	}
	b, _ := os.ReadFile(p)
	if string(b) != "eins\n2\n2\n3\n" {
		t.Fatalf("content: %q", b)
	}
	if _, err := ws.EditFile(map[string]string{"path": "a.txt", "old_text": "gibt es nicht", "new_text": "x"}); err == nil {
		t.Fatal("missing text must fail")
	}
	// CRLF: \n im Argument passt auf \r\n in der Datei
	_ = os.WriteFile(p, []byte("a\r\nb\r\nc\r\n"), 0o644)
	if _, err := ws.EditFile(map[string]string{"path": "a.txt", "old_text": "a\nb", "new_text": "A\nB"}); err != nil {
		t.Fatal(err)
	}
	b, _ = os.ReadFile(p)
	if string(b) != "A\r\nB\r\nc\r\n" {
		t.Fatalf("crlf: %q", b)
	}
	if _, err := ws.EditFile(map[string]string{"path": "../x.txt", "old_text": "a", "new_text": "b"}); err == nil {
		t.Fatal("escape accepted")
	}
	_ = os.WriteFile(filepath.Join(ws.Root, "bin"), []byte("a\x00b"), 0o644)
	if _, err := ws.EditFile(map[string]string{"path": "bin", "old_text": "a", "new_text": "b"}); err == nil {
		t.Fatal("binary accepted")
	}
}

func TestCopyAndReadBinary(t *testing.T) {
	ws := newWS(t)
	_ = os.WriteFile(filepath.Join(ws.Root, "x.jar"), []byte("PK\x03\x04jar"), 0o644)
	if out, err := ws.CopyFile(map[string]string{"from": "x.jar", "to": "out/y.jar"}); err != nil || !strings.Contains(out, "Kopiert") {
		t.Fatalf("copy: %v %q", err, out)
	}
	if _, err := ws.CopyFile(map[string]string{"from": "x.jar", "to": "out/y.jar"}); err == nil {
		t.Fatal("copy must not overwrite")
	}
	if _, err := ws.CopyFile(map[string]string{"from": "out", "to": "o2"}); err == nil {
		t.Fatal("folders are not copied")
	}
	name, data, err := ws.ReadBinary(map[string]string{"path": "out/y.jar"})
	if err != nil || name != "y.jar" || string(data) != "PK\x03\x04jar" {
		t.Fatalf("read_binary: %v %q %q", err, name, data)
	}
	if _, _, err := ws.ReadBinary(map[string]string{"path": "../x"}); err == nil {
		t.Fatal("escape accepted")
	}
	if _, _, err := ws.ReadBinary(map[string]string{"path": "nope"}); err == nil {
		t.Fatal("missing file accepted")
	}
	for _, tool := range []string{"edit_file", "copy_file"} {
		if !needsConfirmation(tool, Config{}) || needsConfirmation(tool, Config{AllowWrites: true}) {
			t.Fatalf("%s asks like write_file", tool)
		}
	}
	if needsConfirmation("read_binary", Config{}) || needsConfirmation("command_output", Config{}) || needsConfirmation("stop_command", Config{}) {
		t.Fatal("reading and stopping must not ask")
	}
	if !needsConfirmation("start_command", Config{}) || needsConfirmationFor("start_command", map[string]string{"command": "gradle build"}, Config{AutoMode: true}) {
		t.Fatal("start_command follows run_command rules")
	}
}

func TestBackgroundCommand(t *testing.T) {
	if runtime.GOOS == "windows" {
		t.Skip("shell syntax")
	}
	ws := newWS(t)
	out, err := ws.StartCommand(map[string]string{"command": "echo hallo; sleep 1; echo fertig"})
	if err != nil || !strings.Contains(out, "p") {
		t.Fatalf("start: %v %q", err, out)
	}
	id := regexp.MustCompile(`als (p\d+)`).FindStringSubmatch(out)[1]
	o1, _ := ws.CommandOutput(map[string]string{"id": id, "wait_s": "5"})
	if !strings.Contains(o1, "hallo") || !strings.Contains(o1, "läuft") {
		t.Fatalf("first read: %q", o1)
	}
	o2, _ := ws.CommandOutput(map[string]string{"id": id, "wait_s": "5"})
	if !strings.Contains(o2, "fertig") || strings.Contains(o2, "hallo") {
		t.Fatalf("second read must only hold the new output: %q", o2)
	}
	time.Sleep(300 * time.Millisecond)
	o3, _ := ws.CommandOutput(map[string]string{"id": id})
	if !strings.Contains(o3, "beendet, Exit-Code 0") {
		t.Fatalf("finished state: %q", o3)
	}
	// stop beendet auch Kindprozesse
	out, _ = ws.StartCommand(map[string]string{"command": "sleep 30 & sleep 30"})
	id2 := regexp.MustCompile(`als (p\d+)`).FindStringSubmatch(out)[1]
	start := time.Now()
	if _, err := ws.StopCommand(map[string]string{"id": id2}); err != nil || time.Since(start) > 6*time.Second {
		t.Fatalf("stop: %v after %v", err, time.Since(start))
	}
	if st, _ := ws.CommandOutput(map[string]string{"id": id2}); !strings.Contains(st, "beendet") {
		t.Fatalf("after stop: %q", st)
	}
	if _, err := ws.CommandOutput(map[string]string{"id": "p999"}); err == nil {
		t.Fatal("unknown id accepted")
	}
	if got := clampInt("5000", 180, minTimeout, maxTimeout); got != maxTimeout {
		t.Fatalf("timeout clamp: %d", got)
	}
	if got := clampInt("", 180, minTimeout, maxTimeout); got != 180 {
		t.Fatalf("default: %d", got)
	}
	// Ringpuffer: alte Ausgabe wird verworfen, Lesestand bleibt konsistent
	rb := &ringBuf{}
	_, _ = rb.Write(bytes.Repeat([]byte("x"), procBufBytes+100))
	if s, dropped := rb.unread(); !dropped || len(s) != procBufBytes {
		t.Fatalf("ring: dropped=%v len=%d", dropped, len(s))
	}
}
