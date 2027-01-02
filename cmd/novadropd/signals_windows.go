//go:build windows

package main

import "os/exec"

func configureProcessSignals() {}

func configureDetachedCmd(_ *exec.Cmd) {}
