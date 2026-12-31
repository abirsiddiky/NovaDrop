//go:build windows

package secrets

import (
	"fmt"
	"unsafe"

	"golang.org/x/sys/windows"
)

const appEntropyPrefix = "NovaDrop.SecretStore.v1:"

func supportsPersistentSealing() bool {
	return true
}

func makeDataBlob(b []byte) *windows.DataBlob {
	if len(b) == 0 {
		return &windows.DataBlob{}
	}
	return &windows.DataBlob{
		Size: uint32(len(b)),
		Data: &b[0],
	}
}

func scopeEntropy(scope string) []byte {
	return []byte(appEntropyPrefix + scope)
}

func sealBytes(scope string, plaintext []byte) ([]byte, error) {
	inBlob := makeDataBlob(plaintext)
	entropy := scopeEntropy(scope)
	entropyBlob := makeDataBlob(entropy)
	var outBlob windows.DataBlob

	err := windows.CryptProtectData(
		inBlob,
		nil,
		entropyBlob,
		0,
		nil,
		windows.CRYPTPROTECT_UI_FORBIDDEN,
		&outBlob,
	)
	if err != nil {
		return nil, fmt.Errorf("CryptProtectData: %w", err)
	}
	defer func() {
		if outBlob.Data != nil {
			buf := unsafe.Slice(outBlob.Data, outBlob.Size)
			ZeroBytes(buf)
			_, _ = windows.LocalFree(windows.Handle(unsafe.Pointer(outBlob.Data)))
		}
	}()

	if outBlob.Size == 0 || outBlob.Data == nil {
		return []byte{}, nil
	}
	out := make([]byte, outBlob.Size)
	copy(out, unsafe.Slice(outBlob.Data, outBlob.Size))
	return out, nil
}

func unsealBytes(scope string, sealed []byte) ([]byte, error) {
	inBlob := makeDataBlob(sealed)
	entropy := scopeEntropy(scope)
	entropyBlob := makeDataBlob(entropy)
	var outBlob windows.DataBlob

	err := windows.CryptUnprotectData(
		inBlob,
		nil,
		entropyBlob,
		0,
		nil,
		windows.CRYPTPROTECT_UI_FORBIDDEN,
		&outBlob,
	)
	if err != nil {
		return nil, fmt.Errorf("CryptUnprotectData: %w", err)
	}
	defer func() {
		if outBlob.Data != nil {
			buf := unsafe.Slice(outBlob.Data, outBlob.Size)
			ZeroBytes(buf)
			_, _ = windows.LocalFree(windows.Handle(unsafe.Pointer(outBlob.Data)))
		}
	}()

	if outBlob.Size == 0 || outBlob.Data == nil {
		return []byte{}, nil
	}
	out := make([]byte, outBlob.Size)
	copy(out, unsafe.Slice(outBlob.Data, outBlob.Size))
	return out, nil
}
