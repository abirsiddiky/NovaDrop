//go:build !windows

package main

import (
	"fmt"
	"os"
)

func main() {
	fmt.Fprintln(os.Stderr, "send-endsession: unsupported on non-Windows platforms (requires Win32 WM_QUERYENDSESSION/WM_ENDSESSION)")
	os.Exit(1)
}
