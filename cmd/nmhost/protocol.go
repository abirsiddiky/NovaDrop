// Command nmhost is NovaDrop's browser native messaging host. It speaks the
// browser stdio protocol (4-byte little-endian length prefix + UTF-8 JSON) and
// forwards messages to the local novadropd REST API.
package main

import (
	"encoding/binary"
	"encoding/json"
	"errors"
	"fmt"
	"io"
)

const (
	// HostName is the native messaging host identifier registered with browsers.
	HostName = "com.novadrop.host"
	// ChromiumExtensionID is the fixed extension ID derived from extension/manifest.json's RSA public key.
	ChromiumExtensionID = "eebbegjifheedangafebkkcjfgfejmbc"
	// FirefoxExtensionID is the Gecko add-on identifier in extension/manifest.json.
	FirefoxExtensionID = "novadrop@novadrop.local"
	// MaxNativeMessageBytes is the maximum allowed inbound or outbound message size (1 MiB).
	MaxNativeMessageBytes = 1024 * 1024
)

var (
	// ErrMessageTooLarge is returned when a browser native message exceeds 1 MiB.
	ErrMessageTooLarge = errors.New("message exceeds 1 MiB limit")
	// ErrEmptyMessage is returned when a zero-length frame is received.
	ErrEmptyMessage = errors.New("empty native message")
)

// readNativeMessage reads one length-prefixed JSON frame from r.
func readNativeMessage(r io.Reader) ([]byte, error) {
	var lenBuf [4]byte
	if _, err := io.ReadFull(r, lenBuf[:]); err != nil {
		return nil, err
	}
	msgLen := binary.LittleEndian.Uint32(lenBuf[:])
	if msgLen == 0 {
		return nil, ErrEmptyMessage
	}
	if msgLen > MaxNativeMessageBytes {
		return nil, fmt.Errorf("%w: %d bytes", ErrMessageTooLarge, msgLen)
	}
	payload := make([]byte, msgLen)
	if _, err := io.ReadFull(r, payload); err != nil {
		return nil, err
	}
	return payload, nil
}

// writeNativeMessage marshals payload as JSON and writes one length-prefixed
// frame to w.
func writeNativeMessage(w io.Writer, payload any) error {
	data, err := json.Marshal(payload)
	if err != nil {
		return fmt.Errorf("marshal native reply: %w", err)
	}
	if len(data) > MaxNativeMessageBytes {
		return fmt.Errorf("%w: reply is %d bytes", ErrMessageTooLarge, len(data))
	}
	var lenBuf [4]byte
	binary.LittleEndian.PutUint32(lenBuf[:], uint32(len(data)))
	if _, err := w.Write(lenBuf[:]); err != nil {
		return err
	}
	_, err = w.Write(data)
	return err
}
