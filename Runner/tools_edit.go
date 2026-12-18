package main

import (
	"errors"
	"fmt"
	"io"
	"os"
	"path/filepath"
	"strings"
)

const (
	maxEditBytes   = 4 << 20  // edit_file: largest text file
	maxBinaryBytes = 16 << 20 // read_binary: largest file sent to the server
)

// EditFile replaces text inside an existing file instead of rewriting it as a whole.
// old_text must match exactly once (or replace_all=true). CRLF files accept \n in old_text/new_text.
func (w *Workspace) EditFile(args map[string]string) (string, error) {
	p, err := w.ResolveWrite(args["path"])
	if err != nil {
		return "", err
	}
	oldText, newText := args["old_text"], args["new_text"]
	if oldText == "" {
		return "", errors.New("old_text fehlt (der Text, der ersetzt werden soll)")
	}
	if oldText == newText {
		return "", errors.New("old_text und new_text sind gleich")
	}
	info, err := os.Stat(p)
	if err != nil || info.IsDir() {
		return "", fmt.Errorf("Datei existiert nicht: %s", w.display(p))
	}
	if info.Size() > maxEditBytes {
		return "", errors.New("Datei zu groß zum Bearbeiten")
	}
	raw, err := os.ReadFile(p)
	if err != nil {
		return "", err
	}
	if strings.IndexByte(string(raw), 0) >= 0 {
		return "", errors.New("Binärdatei – nicht bearbeitbar")
	}
	content := string(raw)
	if strings.Contains(content, "\r\n") && !strings.Contains(oldText, "\r") {
		oldText = strings.ReplaceAll(oldText, "\n", "\r\n")
		newText = strings.ReplaceAll(newText, "\n", "\r\n")
	}
	n := strings.Count(content, oldText)
	switch {
	case n == 0:
		return "", errors.New("old_text kommt in der Datei nicht vor (Leerzeichen, Einrückung und Zeilenumbrüche müssen exakt stimmen; lies die Datei mit read_file und kopiere die Stelle)")
	case n > 1 && args["replace_all"] != "true":
		return "", fmt.Errorf("old_text kommt %d-mal vor; nimm mehr Umgebungstext, damit er eindeutig ist, oder setze replace_all=true", n)
	}
	limit := 1
	if args["replace_all"] == "true" {
		limit = -1
	}
	updated := strings.Replace(content, oldText, newText, limit)
	tmp := p + ".fai-tmp"
	if err := os.WriteFile(tmp, []byte(updated), info.Mode().Perm()); err != nil {
		return "", err
	}
	if err := os.Rename(tmp, p); err != nil { // Windows: Ziel darf nicht existieren
		_ = os.Remove(p)
		if err2 := os.Rename(tmp, p); err2 != nil {
			_ = os.Remove(tmp)
			return "", err2
		}
	}
	count := 1
	if limit < 0 {
		count = n
	}
	return fmt.Sprintf("Datei geändert: %s (%d Ersetzung%s)", w.display(p), count, map[bool]string{true: "en", false: ""}[count != 1]), nil
}

// CopyFile copies one file. Never overwrites an existing target, never copies folders.
func (w *Workspace) CopyFile(args map[string]string) (string, error) {
	from, err := w.Resolve(args["from"])
	if err != nil {
		return "", err
	}
	to, err := w.ResolveWrite(args["to"])
	if err != nil {
		return "", err
	}
	info, err := os.Stat(from)
	if err != nil || !info.Mode().IsRegular() {
		return "", fmt.Errorf("Quelle ist keine Datei: %s", w.display(from))
	}
	if _, err := os.Lstat(to); err == nil {
		return "", fmt.Errorf("Ziel existiert schon: %s (wird nicht überschrieben)", w.display(to))
	}
	if err := os.MkdirAll(filepath.Dir(to), 0o755); err != nil {
		return "", err
	}
	in, err := os.Open(from)
	if err != nil {
		return "", err
	}
	defer in.Close()
	out, err := os.OpenFile(to, os.O_WRONLY|os.O_CREATE|os.O_EXCL, info.Mode().Perm())
	if err != nil {
		return "", err
	}
	if _, err := io.Copy(out, in); err != nil {
		out.Close()
		_ = os.Remove(to)
		return "", err
	}
	if err := out.Close(); err != nil {
		return "", err
	}
	return fmt.Sprintf("Kopiert: %s → %s", w.display(from), w.display(to)), nil
}

// ReadBinary returns a file's bytes for the server (documents, images, build results). Read-only.
func (w *Workspace) ReadBinary(args map[string]string) (name string, data []byte, err error) {
	p, err := w.Resolve(args["path"])
	if err != nil {
		return "", nil, err
	}
	info, err := os.Stat(p)
	if err != nil || !info.Mode().IsRegular() {
		return "", nil, fmt.Errorf("Datei existiert nicht: %s", w.display(p))
	}
	if info.Size() > maxBinaryBytes {
		return "", nil, fmt.Errorf("Datei zu groß (%d MB, höchstens %d MB)", info.Size()>>20, maxBinaryBytes>>20)
	}
	if info.Size() == 0 {
		return "", nil, errors.New("Datei ist leer")
	}
	data, err = os.ReadFile(p)
	if err != nil {
		return "", nil, err
	}
	return filepath.Base(p), data, nil
}
