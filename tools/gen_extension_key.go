//go:build ignore

// Generates a 2048-bit RSA key pair, encodes the SubjectPublicKeyInfo (DER)
// as base64 for Chromium manifest.json's "key" field, and computes the exact
// 32-character Chromium Extension ID (SHA-256 first 16 bytes mapped 0..15 -> a..p).
package main

import (
	"crypto/rand"
	"crypto/rsa"
	"crypto/sha256"
	"crypto/x509"
	"encoding/base64"
	"encoding/json"
	"encoding/pem"
	"flag"
	"fmt"
	"os"
	"path/filepath"
)

type keyOutput struct {
	ExtensionID string `json:"extensionId"`
	PublicKey   string `json:"publicKey"`
}

func main() {
	privateOut := flag.String("private-out", "", "optional path to write PEM private key (keep outside extension/)")
	flag.Parse()

	priv, err := rsa.GenerateKey(rand.Reader, 2048)
	if err != nil {
		fmt.Fprintf(os.Stderr, "generate rsa key: %v\n", err)
		os.Exit(1)
	}

	derPub, err := x509.MarshalPKIXPublicKey(&priv.PublicKey)
	if err != nil {
		fmt.Fprintf(os.Stderr, "marshal public key: %v\n", err)
		os.Exit(1)
	}

	sum := sha256.Sum256(derPub)
	idBuf := make([]byte, 32)
	for i := 0; i < 16; i++ {
		idBuf[i*2] = 'a' + (sum[i] >> 4)
		idBuf[i*2+1] = 'a' + (sum[i] & 0x0f)
	}

	if *privateOut != "" {
		if err := os.MkdirAll(filepath.Dir(*privateOut), 0o700); err != nil {
			fmt.Fprintf(os.Stderr, "create private key dir: %v\n", err)
			os.Exit(1)
		}
		pemBytes := pem.EncodeToMemory(&pem.Block{
			Type:  "RSA PRIVATE KEY",
			Bytes: x509.MarshalPKCS1PrivateKey(priv),
		})
		if err := os.WriteFile(*privateOut, pemBytes, 0o600); err != nil {
			fmt.Fprintf(os.Stderr, "write private key: %v\n", err)
			os.Exit(1)
		}
	}

	out := keyOutput{
		ExtensionID: string(idBuf),
		PublicKey:   base64.StdEncoding.EncodeToString(derPub),
	}
	enc := json.NewEncoder(os.Stdout)
	enc.SetIndent("", "  ")
	_ = enc.Encode(out)
}
