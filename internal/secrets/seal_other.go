//go:build !windows

package secrets

import "errors"

func supportsPersistentSealing() bool {
	return false
}

func sealBytes(_ string, _ []byte) ([]byte, error) {
	return nil, errors.New("persistent secret sealing is not supported on this platform")
}

func unsealBytes(_ string, _ []byte) ([]byte, error) {
	return nil, errors.New("persistent secret sealing is not supported on this platform")
}
