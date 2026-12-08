//go:build windows

package manager

import (
	"fmt"
	"os/exec"

	"novadrop/internal/store"
)

// ExecutePowerAction runs a Windows system power action (shutdown, sleep, or
// hibernate).
func ExecutePowerAction(action string) error {
	var cmd *exec.Cmd
	switch action {
	case store.OnFinishShutdown:
		cmd = exec.Command("shutdown", "/s", "/t", "0")
	case store.OnFinishSleep:
		cmd = exec.Command("rundll32.exe", "powrprof.dll,SetSuspendState", "0,1,0")
	case store.OnFinishHibernate:
		cmd = exec.Command("shutdown", "/h")
	default:
		return fmt.Errorf("unknown power action %q", action)
	}
	if err := cmd.Run(); err != nil {
		return fmt.Errorf("execute %s: %w", action, err)
	}
	return nil
}
