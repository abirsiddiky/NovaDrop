//go:build windows

package main

import (
	"errors"
	"fmt"

	"golang.org/x/sys/windows"
)

const daemonMutexName = `Local\NovaDropDaemon`

type instanceLock struct {
	handle windows.Handle
}

// acquireInstanceLock acquires the Windows session-scoped named mutex
// "Local\NovaDropDaemon". Because the OS automatically releases mutexes when
// the owning process terminates, a crashed daemon never leaves a stale lock.
func acquireInstanceLock(_ string) (*instanceLock, error) {
	namePtr, err := windows.UTF16PtrFromString(daemonMutexName)
	if err != nil {
		return nil, fmt.Errorf("encode mutex name: %w", err)
	}
	h, err := windows.CreateMutex(nil, true, namePtr)
	if errors.Is(err, windows.ERROR_ALREADY_EXISTS) {
		if h != 0 {
			_ = windows.CloseHandle(h)
		}
		return nil, errInstanceAlreadyRunning
	}
	if err != nil {
		return nil, fmt.Errorf("create daemon mutex: %w", err)
	}
	return &instanceLock{handle: h}, nil
}

func (l *instanceLock) Release() {
	if l == nil || l.handle == 0 {
		return
	}
	_ = windows.ReleaseMutex(l.handle)
	_ = windows.CloseHandle(l.handle)
	l.handle = 0
}
