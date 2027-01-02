//go:build !windows && !linux

package main

import (
	"os/exec"
	"os/signal"
	"syscall"
)

func configureProcessSignals() {
	signal.Ignore(syscall.SIGHUP, syscall.SIGPIPE)
}

func configureDetachedCmd(cmd *exec.Cmd) {
	cmd.SysProcAttr = &syscall.SysProcAttr{Setsid: true}
}
