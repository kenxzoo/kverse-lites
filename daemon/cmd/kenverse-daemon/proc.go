package main

// Runtime tanpa Docker: tiap server adalah process group dengan UID sendiri.

import (
	"context"
	"fmt"
	"io"
	"os"
	"os/exec"
	"path/filepath"
	"regexp"
	"strconv"
	"strings"
	"syscall"
	"time"

	"kenverse/daemon/internal/files"
)

var (
	reNode = regexp.MustCompile(`node(?:js)?[:_-](\d+)`)
	reJava = regexp.MustCompile(`(?:java|temurin)[:_-](\d+)`)
)

func (s *Server) uid() int {
	n, _ := strconv.ParseUint(s.id[:4], 16, 32)
	return 100000 + int(n)
}

func convertStartup(v string) string {
	return reTpl.ReplaceAllStringFunc(v, func(m string) string { return `"$` + m[2:len(m)-2] + `"` })
}

// command menyiapkan /bin/sh dengan env bersih (rahasia panel tidak diwariskan).
func (s *Server) command(cfg ServerCfg, image, script string) *exec.Cmd {
	path := "/usr/local/sbin:/usr/local/bin:/usr/sbin:/usr/bin:/sbin:/bin"
	if m := reNode.FindStringSubmatch(image); m != nil {
		path = "/opt/node" + m[1] + "/bin:" + path
	}
	if m := reJava.FindStringSubmatch(image); m != nil {
		path = "/usr/lib/jvm/java-" + m[1] + "-openjdk-amd64/bin:" + path
	}
	env := map[string]string{}
	for k, v := range cfg.Env {
		env[k] = v
	}
	env["PATH"], env["HOME"], env["KV_SERVER_ID"] = path, s.dir, s.id
	env["SERVER_MEMORY"] = strconv.FormatInt(cfg.MemoryMb, 10)
	if cfg.MemoryMb == 0 {
		env["SERVER_MEMORY"] = "1024"
	}
	env["SERVER_IP"], env["SERVER_PORT"] = "0.0.0.0", strconv.Itoa(cfg.Primary.Port)
	c := exec.Command("/bin/sh", "-c", strings.ReplaceAll(script, "/home/container", s.dir))
	c.Dir = s.dir
	for k, v := range env {
		c.Env = append(c.Env, k+"="+v)
	}
	u := uint32(s.uid())
	c.SysProcAttr = &syscall.SysProcAttr{Setpgid: true, Credential: &syscall.Credential{Uid: u, Gid: u}}
	return c
}

// run menjalankan cmd; done menerima hasil setelah semua output terbaca.
func (s *Server) run(c *exec.Cmd) (io.WriteCloser, chan error, error) {
	in, err := c.StdinPipe()
	if err != nil {
		return nil, nil, err
	}
	r, w, err := os.Pipe()
	if err != nil {
		return nil, nil, err
	}
	c.Stdout, c.Stderr = w, w
	err = c.Start()
	w.Close()
	if err != nil {
		r.Close()
		return nil, nil, err
	}
	read := make(chan struct{})
	go func() {
		buf := make([]byte, 8192)
		for {
			n, e := r.Read(buf)
			if n > 0 {
				s.con.Feed(buf[:n])
			}
			if e != nil {
				break
			}
		}
		r.Close()
		close(read)
	}()
	done := make(chan error, 1)
	go func() {
		e := c.Wait()
		_ = syscall.Kill(-c.Process.Pid, syscall.SIGKILL) // bersihkan anak yang tertinggal
		select {
		case <-read:
		case <-time.After(3 * time.Second):
		}
		done <- e
	}()
	return in, done, nil
}

func (s *Server) signal(name string) {
	sig := map[string]syscall.Signal{"SIGINT": syscall.SIGINT, "SIGKILL": syscall.SIGKILL, "SIGQUIT": syscall.SIGQUIT, "SIGHUP": syscall.SIGHUP}[name]
	if sig == 0 {
		sig = syscall.SIGTERM
	}
	s.mu.Lock()
	pid := s.pid
	s.mu.Unlock()
	if pid > 0 {
		_ = syscall.Kill(-pid, sig)
	}
}

// killStale mematikan sisa proses milik server ini (mis. setelah daemon crash).
func (s *Server) killStale() {
	dirs, _ := filepath.Glob("/proc/[0-9]*")
	for _, d := range dirs {
		b, _ := os.ReadFile(d + "/environ")
		if strings.Contains(string(b), "KV_SERVER_ID="+s.id+"\x00") {
			pid, _ := strconv.Atoi(filepath.Base(d))
			_ = syscall.Kill(pid, syscall.SIGKILL)
		}
	}
}

func (s *Server) startLocked() {
	switch s.getStatus() {
	case "RUNNING", "STARTING", "STOPPING":
		return
	}
	s.setStatus("STARTING")
	s.setDesired(true)
	cfg := s.config()
	s.killStale()
	c := s.command(cfg, cfg.Image, convertStartup(cfg.Startup))
	in, done, err := s.run(c)
	if err != nil {
		s.con.Info("Gagal menjalankan server: " + err.Error())
		s.setDesired(false)
		s.setStatus("OFFLINE")
		return
	}
	ch := make(chan struct{})
	s.mu.Lock()
	s.exited, s.pid = ch, c.Process.Pid
	s.mu.Unlock()
	s.con.SetStdin(in)
	go s.statsLoop(ch, c.Process.Pid)
	if cfg.DoneRegex == "" {
		s.setStatusIf("STARTING", "RUNNING")
	}
	go func() {
		e := <-done
		s.con.SetStdin(nil)
		if s.m.ctx.Err() != nil {
			close(ch)
			return
		}
		msg := "Server berhenti"
		if e != nil {
			msg += " (" + e.Error() + ")"
		}
		s.con.Info(msg)
		s.mu.Lock()
		s.exited, s.pid = nil, 0
		s.mu.Unlock()
		close(ch)
		s.setDesired(false)
		s.setStatus("OFFLINE")
	}()
}

func (s *Server) stopLocked() {
	s.mu.Lock()
	ch := s.exited
	s.mu.Unlock()
	if ch == nil {
		if st := s.getStatus(); st != "OFFLINE" && st != "INSTALL_FAILED" {
			s.setStatus("OFFLINE")
		}
		return
	}
	s.setStatus("STOPPING")
	s.setDesired(false)
	cfg := s.config()
	if cfg.StopType != "COMMAND" {
		s.signal(cfg.StopValue)
	} else if s.con.WriteLine(cfg.StopValue) != nil {
		s.signal("SIGTERM")
	}
	select {
	case <-ch:
		return
	case <-time.After(30 * time.Second):
	}
	s.con.Info("Server tidak berhenti dalam 30 detik, dipaksa mati")
	s.killLocked()
}

func (s *Server) killLocked() {
	s.mu.Lock()
	ch := s.exited
	s.mu.Unlock()
	if ch == nil {
		return
	}
	s.signal("SIGKILL")
	select {
	case <-ch:
	case <-time.After(10 * time.Second):
	}
}

func (s *Server) doInstall(cfg ServerCfg) bool {
	ctx, cancel := context.WithTimeout(s.m.ctx, 20*time.Minute)
	defer cancel()
	uid := s.uid()
	if err := os.MkdirAll(s.dir, 0o700); err != nil {
		s.con.Info("gagal membuat direktori: " + err.Error())
		return false
	}
	files.ChownTree(s.dir, uid, uid)
	if cfg.InstallScript == "" {
		return true
	}
	s.con.Info("Memulai instalasi ...")
	// paket sistem sudah dipasang di host, jadi apk/apt di skrip egg diabaikan
	script := "apk(){ :; }\napt(){ :; }\n" + strings.ReplaceAll(cfg.InstallScript, "apt-get ", ": ")
	script = strings.ReplaceAll(strings.ReplaceAll(script, "/tmp/", s.dir+"/.tmp/"), "/mnt/server", s.dir)
	c := s.command(cfg, cfg.Image, script)
	in, done, err := s.run(c)
	if err != nil {
		s.con.Info("gagal memulai instalasi: " + err.Error())
		return false
	}
	in.Close()
	select {
	case err = <-done:
	case <-ctx.Done():
		_ = syscall.Kill(-c.Process.Pid, syscall.SIGKILL)
		err = ctx.Err()
	}
	_ = os.RemoveAll(s.dir + "/.tmp")
	if err != nil {
		s.con.Info(fmt.Sprintf("instalasi gagal: %v", err))
		return false
	}
	s.con.Info("Instalasi selesai.")
	return true
}

// statsLoop menjumlahkan CPU dan RSS seluruh proses dalam group, serta menegakkan batas RAM.
func (s *Server) statsLoop(stop chan struct{}, pgid int) {
	var last uint64
	started := time.Now()
	t := time.NewTicker(2 * time.Second)
	defer t.Stop()
	for n := 0; ; n++ {
		select {
		case <-stop:
			return
		case <-t.C:
		}
		var ticks, rss uint64
		stats, _ := filepath.Glob("/proc/[0-9]*/stat")
		for _, p := range stats {
			b, _ := os.ReadFile(p)
			i := strings.LastIndexByte(string(b), ')')
			if i < 0 {
				continue
			}
			f := strings.Fields(string(b)[i+1:])
			if len(f) < 22 || f[2] != strconv.Itoa(pgid) {
				continue
			}
			u, _ := strconv.ParseUint(f[11], 10, 64)
			k, _ := strconv.ParseUint(f[12], 10, 64)
			r, _ := strconv.ParseUint(f[21], 10, 64)
			ticks += u + k
			rss += r * uint64(os.Getpagesize())
		}
		cpu := 0.0
		if last > 0 && ticks >= last {
			cpu = float64(ticks-last) / 2 // 100 tick/detik, interval 2 detik
		}
		last = ticks
		limit := uint64(s.config().MemoryMb) * 1024 * 1024
		if limit > 0 && rss > limit+limit/10 {
			s.con.Info("Melebihi batas RAM, server dimatikan")
			_ = syscall.Kill(-pgid, syscall.SIGKILL)
		}
		if s.subscribed.Load() || n%8 == 0 {
			s.m.send("stats", map[string]any{"serverId": s.id, "cpu": cpu, "memBytes": rss, "memLimit": limit,
				"uptime": int64(time.Since(started).Seconds()), "netRx": 0, "netTx": 0, "diskBytes": s.diskBytes.Load()}, true)
		}
	}
}
