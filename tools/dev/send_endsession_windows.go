//go:build windows

// Command send-endsession locates novadropd's message-only session window
// (HWND_MESSAGE, class "NovaDropDaemonSessionWindow"), sends WM_QUERYENDSESSION
// followed by WM_ENDSESSION (wParam=1), and measures how quickly novadropd exits.
package main

import (
	"flag"
	"fmt"
	"os"
	"time"
	"unsafe"

	"golang.org/x/sys/windows"
)

const (
	sessionWindowClassName = "NovaDropDaemonSessionWindow"
	wmQueryEndSession      = 0x0011
	wmEndSession           = 0x0016
	hwndMessage            = ^uintptr(2)
	smtoAbortIfHung        = 0x0002
)

var (
	user32               = windows.NewLazySystemDLL("user32.dll")
	procFindWindowExW    = user32.NewProc("FindWindowExW")
	procSendMessageTOW   = user32.NewProc("SendMessageTimeoutW")
	procGetWindowThreadP = user32.NewProc("GetWindowThreadProcessId")
)

func main() {
	targetPID := flag.Int("pid", 0, "optional expected novadropd PID")
	timeoutSec := flag.Int("timeout", 5, "seconds to wait for daemon exit")
	flag.Parse()

	classPtr, err := windows.UTF16PtrFromString(sessionWindowClassName)
	if err != nil {
		fmt.Fprintf(os.Stderr, "encode class name: %v\n", err)
		os.Exit(1)
	}

	var hwnd uintptr
	var foundPID uint32
	var cur uintptr
	for {
		next, _, _ := procFindWindowExW.Call(hwndMessage, cur, uintptr(unsafe.Pointer(classPtr)), 0)
		if next == 0 {
			break
		}
		var pid uint32
		_, _, _ = procGetWindowThreadP.Call(next, uintptr(unsafe.Pointer(&pid)))
		if *targetPID == 0 || int(pid) == *targetPID {
			hwnd = next
			foundPID = pid
			break
		}
		cur = next
	}

	if hwnd == 0 {
		fmt.Fprintf(os.Stderr, "could not find %s HWND_MESSAGE window (targetPID=%d)\n", sessionWindowClassName, *targetPID)
		os.Exit(1)
	}
	fmt.Printf("FOUND_WINDOW hwnd=0x%x pid=%d\n", hwnd, foundPID)

	var queryResult uintptr
	ok, _, qErr := procSendMessageTOW.Call(
		hwnd,
		wmQueryEndSession,
		0,
		0,
		smtoAbortIfHung,
		2000,
		uintptr(unsafe.Pointer(&queryResult)),
	)
	if ok == 0 {
		fmt.Fprintf(os.Stderr, "WM_QUERYENDSESSION failed: %v\n", qErr)
		os.Exit(1)
	}
	fmt.Printf("WM_QUERYENDSESSION_RESULT=%d\n", queryResult)
	if queryResult == 0 {
		fmt.Fprintf(os.Stderr, "WM_QUERYENDSESSION returned FALSE (0)\n")
		os.Exit(1)
	}

	// Open process handle before sending WM_ENDSESSION so we can wait accurately for exit.
	procHandle, err := windows.OpenProcess(windows.SYNCHRONIZE, false, foundPID)
	if err != nil {
		fmt.Fprintf(os.Stderr, "OpenProcess(pid=%d): %v\n", foundPID, err)
		os.Exit(1)
	}
	defer windows.CloseHandle(procHandle)

	start := time.Now()
	var endResult uintptr
	ok, _, eErr := procSendMessageTOW.Call(
		hwnd,
		wmEndSession,
		1,
		0,
		smtoAbortIfHung,
		2000,
		uintptr(unsafe.Pointer(&endResult)),
	)
	if ok == 0 {
		fmt.Fprintf(os.Stderr, "WM_ENDSESSION send failed: %v\n", eErr)
		os.Exit(1)
	}
	fmt.Printf("WM_ENDSESSION_SENT result=%d sendMs=%d\n", endResult, time.Since(start).Milliseconds())

	waitMs := uint32(*timeoutSec * 1000)
	ev, waitErr := windows.WaitForSingleObject(procHandle, waitMs)
	elapsed := time.Since(start)
	if waitErr != nil {
		fmt.Fprintf(os.Stderr, "WaitForSingleObject failed: %v\n", waitErr)
		os.Exit(1)
	}
	if ev != windows.WAIT_OBJECT_0 {
		fmt.Fprintf(os.Stderr, "DAEMON_EXIT_TIMEOUT after %dms (waitCode=%d)\n", elapsed.Milliseconds(), ev)
		os.Exit(2)
	}
	fmt.Printf("DAEMON_EXITED_CLEANLY pid=%d exitMs=%d\n", foundPID, elapsed.Milliseconds())
}
