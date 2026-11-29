package main

import "strings"

// Auto mode ("Automatisch"): writing inside the workspace and a short list of build/inspection commands
// run without asking; deleting and everything else still asks. It is a convenience, not a sandbox:
// java/javac/mvn/gradle can run code the AI has just written, so use it only on a computer where that is fine.

// autoCommands are the programs auto mode lets run without a question.
var autoCommands = map[string]bool{
	"java": true, "javac": true, "jar": true, "javadoc": true,
	"mvn": true, "mvnw": true, "gradle": true, "gradlew": true,
	"git": true, "where": true, "dir": true, "echo": true, "cd": true, "pwd": true,
}

// autoGitSubcommands: only read-only git.
var autoGitSubcommands = map[string]bool{
	"status": true, "log": true, "diff": true, "branch": true, "show": true, "rev-parse": true, "--version": true,
}

// safeCommand reports whether a shell command line only uses allowed programs and no redirection,
// substitution or variable tricks. Anything unclear returns false (= ask).
func safeCommand(cmd string) bool {
	cmd = strings.TrimSpace(cmd)
	if cmd == "" || len(cmd) > 2000 {
		return false
	}
	// Umleitung, Ersetzung, Variablen, Escape-Zeichen, Zeilenumbrüche: immer nachfragen
	if strings.ContainsAny(cmd, "`$<>%^\n\r\x00") {
		return false
	}
	// Trennzeichen vereinheitlichen und zerlegen (Anführungszeichen werden nicht verstanden: bei Zweifel fragt es nach)
	r := strings.NewReplacer("&&", "\x01", "||", "\x01", "&", "\x01", ";", "\x01", "|", "\x01")
	segs := strings.Split(r.Replace(cmd), "\x01")
	any := false
	for _, seg := range segs {
		seg = strings.TrimSpace(seg)
		if seg == "" {
			continue
		}
		any = true
		fields := strings.Fields(seg)
		prog := strings.Trim(fields[0], `"'`)
		// Wrapper im Projektordner (.\gradlew, ./mvnw) erlauben, sonst keine Pfade
		prog = strings.TrimPrefix(strings.TrimPrefix(prog, ".\\"), "./")
		if strings.ContainsAny(prog, `/\:`) {
			return false
		}
		prog = strings.ToLower(prog)
		for _, ext := range []string{".exe", ".bat", ".cmd"} {
			prog = strings.TrimSuffix(prog, ext)
		}
		if !autoCommands[prog] {
			return false
		}
		switch prog {
		case "git":
			if len(fields) < 2 || !autoGitSubcommands[strings.ToLower(fields[1])] {
				return false
			}
		case "cd":
			for _, a := range fields[1:] {
				a = strings.Trim(a, `"'`)
				if strings.Contains(a, "..") || strings.ContainsAny(a, `:`) || strings.HasPrefix(a, "/") || strings.HasPrefix(a, `\`) || strings.HasPrefix(a, "~") {
					return false
				}
			}
		}
	}
	return any
}
