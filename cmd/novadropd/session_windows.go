//go:build windows

package main

import (
	"log"
	"runtime"
	"sync"
	"syscall"
	"unsafe"

	"golang.org/x/sys/windows"
)

const (
	sessionWindowClassName = "NovaDropDaemonSessionWindow"
	wmQueryEndSession      = 0x0011
	wmEndSession           = 0x0016
	wmClose                = 0x0010
	wmDestroy              = 0x0002
	hwndMessage            = ^uintptr(2) // (HWND)-3
)

var (
	user32DLL             = windows.NewLazySystemDLL("user32.dll")
	kernel32DLL           = windows.NewLazySystemDLL("kernel32.dll")
	procRegisterClassExW  = user32DLL.NewProc("RegisterClassExW")
	procCreateWindowExW   = user32DLL.NewProc("CreateWindowExW")
	procDestroyWindow     = user32DLL.NewProc("DestroyWindow")
	procDefWindowProcW    = user32DLL.NewProc("DefWindowProcW")
	procGetMessageW       = user32DLL.NewProc("GetMessageW")
	procTranslateMessage  = user32DLL.NewProc("TranslateMessage")
	procDispatchMessageW  = user32DLL.NewProc("DispatchMessageW")
	procPostMessageW      = user32DLL.NewProc("PostMessageW")
	procPostQuitMessage   = user32DLL.NewProc("PostQuitMessage")
	procGetModuleHandleW  = kernel32DLL.NewProc("GetModuleHandleW")

	sessionCallbackMu sync.RWMutex
	sessionCallbacks  = make(map[uintptr]func())
	sessionLogger     *log.Logger
	sessionWndProc    = syscall.NewCallback(sessionWindowProc)
)

type wndClassExW struct {
	cbSize        uint32
	style         uint32
	lpfnWndProc   uintptr
	cbClsExtra    int32
	cbWndExtra    int32
	hInstance     uintptr
	hIcon         uintptr
	hCursor       uintptr
	hbrBackground uintptr
	lpszMenuName  *uint16
	lpszClassName *uint16
	hIconSm       uintptr
}

type winPoint struct {
	x int32
	y int32
}

type winMsg struct {
	hwnd    uintptr
	message uint32
	wParam  uintptr
	lParam  uintptr
	time    uint32
	pt      winPoint
}

func sessionWindowProc(hwnd uintptr, msg uint32, wParam, lParam uintptr) uintptr {
	switch msg {
	case wmQueryEndSession:
		sessionCallbackMu.RLock()
		l := sessionLogger
		sessionCallbackMu.RUnlock()
		if l != nil {
			l.Printf("session: received WM_QUERYENDSESSION (returning TRUE)")
		}
		return 1
	case wmEndSession:
		if wParam != 0 {
			sessionCallbackMu.RLock()
			cb := sessionCallbacks[hwnd]
			l := sessionLogger
			sessionCallbackMu.RUnlock()
			if l != nil {
				l.Printf("session: received WM_ENDSESSION (wParam=%d), triggering fast shutdown", wParam)
			}
			if cb != nil {
				go cb()
			}
		}
		return 0
	case wmClose:
		_, _, _ = procDestroyWindow.Call(hwnd)
		return 0
	case wmDestroy:
		_, _, _ = procPostQuitMessage.Call(0)
		return 0
	}
	ret, _, _ := procDefWindowProcW.Call(hwnd, uintptr(msg), wParam, lParam)
	return ret
}

type sessionWindow struct {
	hwnd uintptr
	done chan struct{}
}

// startSessionWindow runs a hidden HWND_MESSAGE window on an OS-locked thread
// so novadropd receives Windows WM_QUERYENDSESSION / WM_ENDSESSION notifications
// even when built with -H=windowsgui.
func startSessionWindow(logger *log.Logger, onEndSession func()) *sessionWindow {
	ready := make(chan uintptr, 1)
	done := make(chan struct{})

	sessionCallbackMu.Lock()
	sessionLogger = logger
	sessionCallbackMu.Unlock()

	go func() {
		runtime.LockOSThread()
		defer runtime.UnlockOSThread()
		defer close(done)

		classPtr, err := windows.UTF16PtrFromString(sessionWindowClassName)
		if err != nil {
			ready <- 0
			return
		}
		hInst, _, _ := procGetModuleHandleW.Call(0)

		wc := wndClassExW{
			cbSize:        uint32(unsafe.Sizeof(wndClassExW{})),
			lpfnWndProc:   sessionWndProc,
			hInstance:     hInst,
			lpszClassName: classPtr,
		}
		// RegisterClassExW may return ERROR_CLASS_ALREADY_EXISTS on repeat runs; ignore.
		_, _, _ = procRegisterClassExW.Call(uintptr(unsafe.Pointer(&wc)))

		hwnd, _, createErr := procCreateWindowExW.Call(
			0,
			uintptr(unsafe.Pointer(classPtr)),
			uintptr(unsafe.Pointer(classPtr)),
			0,
			0, 0, 0, 0,
			hwndMessage,
			0,
			hInst,
			0,
		)
		if hwnd == 0 {
			if logger != nil {
				logger.Printf("session: CreateWindowExW failed: %v", createErr)
			}
			ready <- 0
			return
		}

		sessionCallbackMu.Lock()
		sessionCallbacks[hwnd] = onEndSession
		sessionCallbackMu.Unlock()
		defer func() {
			sessionCallbackMu.Lock()
			delete(sessionCallbacks, hwnd)
			sessionCallbackMu.Unlock()
		}()

		if logger != nil {
			logger.Printf("session: message-only window created (hwnd=0x%x, class=%s)", hwnd, sessionWindowClassName)
		}
		ready <- hwnd

		var m winMsg
		for {
			ret, _, _ := procGetMessageW.Call(uintptr(unsafe.Pointer(&m)), 0, 0, 0)
			if int32(ret) <= 0 {
				return
			}
			_, _, _ = procTranslateMessage.Call(uintptr(unsafe.Pointer(&m)))
			_, _, _ = procDispatchMessageW.Call(uintptr(unsafe.Pointer(&m)))
		}
	}()

	hwnd := <-ready
	return &sessionWindow{hwnd: hwnd, done: done}
}

func (sw *sessionWindow) Close() {
	if sw == nil || sw.hwnd == 0 {
		return
	}
	_, _, _ = procPostMessageW.Call(sw.hwnd, wmClose, 0, 0)
	<-sw.done
}
