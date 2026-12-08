// Command labserver runs a standalone HTTP test server with deterministic file
// generation and configurable fault injection for testing NovaDrop.
package main

import (
	"context"
	"errors"
	"flag"
	"fmt"
	"log"
	"net/http"
	"os"
	"os/signal"
	"syscall"
	"time"

	"novadrop/internal/labserver"
)

func main() {
	var (
		port           = flag.Int("port", 8765, "TCP port to listen on (127.0.0.1)")
		maxConns       = flag.Int("max-conns", 0, "maximum simultaneous GET connections (extra get 503; 0=unlimited)")
		dropAfterBytes = flag.Int64("drop-after-bytes", 0, "abort GET connections after writing N bytes (0=disabled)")
		bytesPerSec    = flag.Int64("bytes-per-sec", 0, "throttle GET responses to N bytes/sec (0=unlimited)")
		noRanges       = flag.Bool("no-ranges", false, "disable HTTP Range support")
		changeETag     = flag.Bool("change-etag", false, "emit a new ETag on every request")
		slowFirstConn  = flag.Bool("slow-first-conn", false, "make the first download GET connection 20x slower")
	)
	flag.Parse()

	handler := labserver.New(labserver.Config{
		MaxConns:       *maxConns,
		DropAfterBytes: *dropAfterBytes,
		BytesPerSec:    *bytesPerSec,
		NoRanges:       *noRanges,
		ChangeETag:     *changeETag,
		SlowFirstConn:  *slowFirstConn,
	})

	addr := fmt.Sprintf("127.0.0.1:%d", *port)
	srv := &http.Server{
		Addr:              addr,
		Handler:           handler,
		ReadHeaderTimeout: 15 * time.Second,
	}

	ctx, stop := signal.NotifyContext(context.Background(), os.Interrupt, syscall.SIGTERM)
	defer stop()

	go func() {
		<-ctx.Done()
		shutdownCtx, cancel := context.WithTimeout(context.Background(), 5*time.Second)
		defer cancel()
		_ = srv.Shutdown(shutdownCtx)
	}()

	log.Printf("labserver listening on http://%s", addr)
	if err := srv.ListenAndServe(); err != nil && !errors.Is(err, http.ErrServerClosed) {
		log.Fatalf("labserver failed: %v", err)
	}
}
