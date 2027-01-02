//go:build !windows && !linux

package manager

import "errors"

// ErrUnsupportedPowerAction is returned on non-Windows platforms when a power
// action (shutdown, sleep, hibernate) is requested.
var ErrUnsupportedPowerAction = errors.New("unsupported")

// ExecutePowerAction returns "unsupported" on non-Windows platforms.
func ExecutePowerAction(action string) error {
	return ErrUnsupportedPowerAction
}
