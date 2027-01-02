//go:build linux

package manager

import (
	"bytes"
	"errors"
	"fmt"
	"os/exec"
	"strings"

	"novadrop/internal/store"
)

// ExecutePowerAction runs a Linux system power action (shutdown, sleep, or
// hibernate) using systemctl with fallback to loginctl.
func ExecutePowerAction(action string) error {
	var verb string
	switch action {
	case store.OnFinishShutdown:
		verb = "poweroff"
	case store.OnFinishSleep:
		verb = "suspend"
	case store.OnFinishHibernate:
		verb = "hibernate"
	default:
		return fmt.Errorf("unknown power action %q", action)
	}

	var tool string
	if path, err := exec.LookPath("systemctl"); err == nil && path != "" {
		tool = path
	} else if path, err := exec.LookPath("loginctl"); err == nil && path != "" {
		tool = path
	} else {
		return fmt.Errorf("cannot execute %s: neither systemctl nor loginctl is available", action)
	}

	cmd := exec.Command(tool, verb)
	var out bytes.Buffer
	cmd.Stdout = &out
	cmd.Stderr = &out
	if err := cmd.Run(); err != nil {
		detail := strings.TrimSpace(out.String())
		low := strings.ToLower(detail)
		if strings.Contains(low, "permission") ||
			strings.Contains(low, "access denied") ||
			strings.Contains(low, "interactive authentication") ||
			strings.Contains(low, "not authorized") ||
			strings.Contains(low, "polkit") {
			return fmt.Errorf("permission denied executing %s (%s %s): %s", action, tool, verb, detail)
		}
		if detail != "" {
			return fmt.Errorf("execute %s (%s %s): %s (%w)", action, tool, verb, detail, err)
		}
		var exitErr *exec.ExitError
		if errors.As(err, &exitErr) {
			return fmt.Errorf("execute %s (%s %s) failed with exit code %d", action, tool, verb, exitErr.ExitCode())
		}
		return fmt.Errorf("execute %s (%s %s): %w", action, tool, verb, err)
	}
	return nil
}
