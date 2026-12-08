// Command novadrop provides the NovaDrop command-line client supporting both
// modern subcommands and legacy IDM-style "/" switches.
package main

import (
	"errors"
	"fmt"
	"os"
	"strings"
)

// version is injected at build time via -ldflags "-X main.version=...".
var version = "1.0.0"

const (
	exitSuccess           = 0
	exitError             = 1
	exitDaemonUnreachable = 2
)

func main() {
	os.Exit(runCLI(os.Args[1:]))
}

func runCLI(args []string) int {
	var err error
	if len(args) > 0 && strings.HasPrefix(args[0], "/") {
		err = runIDMSwitches(args, "")
	} else {
		root := buildRootCmd()
		root.SetArgs(args)
		err = root.Execute()
	}

	if err == nil {
		return exitSuccess
	}
	fmt.Fprintf(os.Stderr, "novadrop: %v\n", err)
	if errors.Is(err, ErrDaemonUnreachable) {
		return exitDaemonUnreachable
	}
	return exitError
}
