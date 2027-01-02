//go:build !windows && !linux

package main

import "log"

type sessionWindow struct{}

func startSessionWindow(_ *log.Logger, _ func()) *sessionWindow {
	return &sessionWindow{}
}

func (sw *sessionWindow) Close() {}
