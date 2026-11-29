package main

import (
	"context"
	"errors"
	"fmt"
	"os/exec"
	"strconv"
	"strings"
	"sync"
	"time"
)

// Background commands: long builds, servers, watchers. start_command returns an id at once;
// command_output reads what came since the last call; stop_command ends it (with all child processes).

const (
	maxProcs     = 4
	procBufBytes = 256 << 10
	minTimeout   = 10
	maxTimeout   = 900
)

type ringBuf struct {
	mu    sync.Mutex
	data  []byte
	start int // absolute offset of data[0]
	read  int // absolute offset up to which the model has seen the output
}

func (r *ringBuf) Write(p []byte) (int, error) {
	r.mu.Lock()
	defer r.mu.Unlock()
	r.data = append(r.data, p...)
	if over := len(r.data) - procBufBytes; over > 0 {
		r.data = r.data[over:]
		r.start += over
	}
	return len(p), nil
}

// unread returns the output since the last call (and marks it read) plus whether older output was dropped.
func (r *ringBuf) unread() (string, bool) {
	r.mu.Lock()
	defer r.mu.Unlock()
	dropped := r.read < r.start
	from := r.read
	if dropped {
		from = r.start
	}
	out := r.data[from-r.start:]
	r.read = r.start + len(r.data)
	return decodeOutput(out), dropped
}

func (r *ringBuf) pending() bool {
	r.mu.Lock()
	defer r.mu.Unlock()
	return r.read < r.start+len(r.data)
}

type bgProc struct {
	id      string
	command string
	cmd     *exec.Cmd
	buf     *ringBuf
	done    chan struct{}
	exit    int
	started time.Time
}

var procs = struct {
	sync.Mutex
	m map[string]*bgProc
	n int
}{m: map[string]*bgProc{}}

func (p *bgProc) running() bool {
	select {
	case <-p.done:
		return false
	default:
		return true
	}
}

func clampInt(s string, def, lo, hi int) int {
	n, err := strconv.Atoi(strings.TrimSpace(s))
	if err != nil {
		return def
	}
	return max(lo, min(hi, n))
}

func (w *Workspace) StartCommand(args map[string]string) (string, error) {
	command := strings.TrimSpace(args["command"])
	if command == "" {
		return "", errors.New("Kein Befehl angegeben")
	}
	procs.Lock()
	defer procs.Unlock()
	running := 0
	for _, p := range procs.m {
		if p.running() {
			running++
		}
	}
	if running >= maxProcs {
		return "", fmt.Errorf("Es laufen schon %d Hintergrundbefehle; beende zuerst einen (stop_command)", running)
	}
	cmd := shellCommand(context.Background(), command)
	cmd.Dir = w.Root
	buf := &ringBuf{}
	cmd.Stdout, cmd.Stderr = buf, buf
	prepareProc(cmd)
	if err := cmd.Start(); err != nil {
		return "", err
	}
	procs.n++
	p := &bgProc{id: "p" + strconv.Itoa(procs.n), command: command, cmd: cmd, buf: buf, done: make(chan struct{}), started: time.Now()}
	procs.m[p.id] = p
	go func() {
		err := cmd.Wait()
		p.exit = 0
		if err != nil {
			p.exit = -1
			if ee, ok := err.(*exec.ExitError); ok {
				p.exit = ee.ExitCode()
			}
		}
		close(p.done)
	}()
	return fmt.Sprintf("Gestartet als %s: %s\nMit command_output (id=%s) liest du die Ausgabe, mit stop_command beendest du ihn.", p.id, command, p.id), nil
}

func (w *Workspace) CommandOutput(args map[string]string) (string, error) {
	procs.Lock()
	id := strings.TrimSpace(args["id"])
	if id == "" {
		var lines []string
		for _, p := range procs.m {
			state := "läuft"
			if !p.running() {
				state = fmt.Sprintf("beendet (Exit-Code %d)", p.exit)
			}
			lines = append(lines, fmt.Sprintf("%s – %s – %s", p.id, state, p.command))
		}
		procs.Unlock()
		if len(lines) == 0 {
			return "Keine Hintergrundbefehle.", nil
		}
		return strings.Join(lines, "\n"), nil
	}
	p, ok := procs.m[id]
	procs.Unlock()
	if !ok {
		return "", fmt.Errorf("Unbekannte Prozess-ID %q", id)
	}
	wait := time.Duration(clampInt(args["wait_s"], 0, 0, 30)) * time.Second
	deadline := time.Now().Add(wait)
	for wait > 0 && p.running() && !p.buf.pending() && time.Now().Before(deadline) {
		time.Sleep(200 * time.Millisecond)
	}
	out, dropped := p.buf.unread()
	state := fmt.Sprintf("läuft seit %s", time.Since(p.started).Round(time.Second))
	if !p.running() {
		state = fmt.Sprintf("beendet, Exit-Code %d", p.exit)
	}
	res := fmt.Sprintf("[%s: %s]\n", p.id, state)
	if dropped {
		res += "… (ältere Ausgabe verworfen)\n"
	}
	if strings.TrimSpace(out) == "" {
		res += "(keine neue Ausgabe)"
	} else {
		res += shorten(out)
	}
	return res, nil
}

func (w *Workspace) StopCommand(args map[string]string) (string, error) {
	procs.Lock()
	p, ok := procs.m[strings.TrimSpace(args["id"])]
	procs.Unlock()
	if !ok {
		return "", fmt.Errorf("Unbekannte Prozess-ID %q", args["id"])
	}
	if p.running() {
		killProc(p.cmd)
		select {
		case <-p.done:
		case <-time.After(4 * time.Second):
		}
	}
	out, _ := p.buf.unread()
	res := fmt.Sprintf("[%s beendet]\n", p.id)
	if strings.TrimSpace(out) != "" {
		res += shorten(out)
	}
	return res, nil
}

// killAllProcs ends every background command (runner shutdown).
func killAllProcs() {
	procs.Lock()
	defer procs.Unlock()
	for _, p := range procs.m {
		if p.running() {
			killProc(p.cmd)
		}
	}
}
