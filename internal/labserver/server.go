// Package labserver implements an HTTP test server with deterministic byte
// generation, full HTTP Range support, and configurable fault injection for
// testing NovaDrop's download engine.
package labserver

import (
	"crypto/sha256"
	"encoding/hex"
	"fmt"
	"net/http"
	"strconv"
	"strings"
	"sync/atomic"
	"time"

	"golang.org/x/time/rate"
)

const (
	defaultSlowBaseBytesPerSec int64 = 4 * 1024 * 1024
	slowFirstConnDivisor       int64 = 20
	streamChunkSize                  = 32 * 1024
)

// Config controls fault injection and throttling for a labserver Server.
type Config struct {
	MaxConns       int
	DropAfterBytes int64
	BytesPerSec    int64
	NoRanges       bool
	ChangeETag     bool
	SlowFirstConn  bool
}

// Server serves deterministic files at /file/{sizeMB} with configurable faults.
type Server struct {
	cfg              Config
	activeConns      atomic.Int32
	maxObservedConns atomic.Int32
	etagSeq          atomic.Int64
	downloadGetSeq   atomic.Int64
	totalRequests    atomic.Int64
	lastModified     string
}

// New creates a new labserver Server with cfg.
func New(cfg Config) *Server {
	return &Server{
		cfg:          cfg,
		lastModified: time.Date(2026, 1, 1, 0, 0, 0, 0, time.UTC).Format(http.TimeFormat),
	}
}

// MaxObservedConns returns the peak count of simultaneously accepted GET
// connections seen by this server.
func (s *Server) MaxObservedConns() int32 {
	return s.maxObservedConns.Load()
}

// TotalRequests returns the total number of HTTP requests handled.
func (s *Server) TotalRequests() int64 {
	return s.totalRequests.Load()
}

// ByteAt computes a deterministic, non-periodic byte value for a file offset.
func ByteAt(offset int64) byte {
	x := uint64(offset) + 0x9e3779b97f4a7c15
	x = (x ^ (x >> 30)) * 0xbf58476d1ce4e5b9
	x = (x ^ (x >> 27)) * 0x94d049bb133111eb
	return byte(x ^ (x >> 31))
}

// FillDeterministic writes deterministic bytes into dst starting at startOffset.
func FillDeterministic(dst []byte, startOffset int64) {
	for i := range dst {
		dst[i] = ByteAt(startOffset + int64(i))
	}
}

// ExpectedSHA256 computes the hex-encoded SHA-256 digest of a deterministic
// file of sizeBytes without holding the entire file in memory.
func ExpectedSHA256(sizeBytes int64) string {
	h := sha256.New()
	buf := make([]byte, 64*1024)
	var offset int64
	for offset < sizeBytes {
		rem := sizeBytes - offset
		n := int64(len(buf))
		if rem < n {
			n = rem
		}
		FillDeterministic(buf[:n], offset)
		_, _ = h.Write(buf[:n])
		offset += n
	}
	return hex.EncodeToString(h.Sum(nil))
}

// ServeHTTP handles HEAD and GET requests for /file/{sizeMB}.
func (s *Server) ServeHTTP(w http.ResponseWriter, r *http.Request) {
	s.totalRequests.Add(1)

	if r.Method != http.MethodGet && r.Method != http.MethodHead {
		w.WriteHeader(http.StatusMethodNotAllowed)
		return
	}

	if r.URL.Path == "/redirect/file.zip" {
		http.Redirect(w, r, "/file/5/real-name.zip", http.StatusFound)
		return
	}

	var (
		sizeMB      int64
		fileName    string
		contentType = "application/octet-stream"
	)

	if r.URL.Path == "/download" {
		sizeMB = 1
		fileName = "quarterly-report.pdf"
		contentType = "application/pdf"
	} else if strings.HasPrefix(r.URL.Path, "/file/") {
		rest := strings.TrimPrefix(r.URL.Path, "/file/")
		sizeStr := rest
		if slash := strings.IndexByte(rest, '/'); slash >= 0 {
			sizeStr = rest[:slash]
			fileName = strings.TrimSpace(rest[slash+1:])
		}
		var err error
		sizeMB, err = strconv.ParseInt(sizeStr, 10, 64)
		if err != nil || sizeMB < 0 {
			http.Error(w, "invalid sizeMB", http.StatusBadRequest)
			return
		}
		if fileName == "" {
			fileName = fmt.Sprintf("lab-%dmb.bin", sizeMB)
		} else if strings.HasSuffix(strings.ToLower(fileName), ".zip") {
			contentType = "application/zip"
		} else if strings.HasSuffix(strings.ToLower(fileName), ".iso") {
			contentType = "application/x-iso9660-image"
		} else if strings.HasSuffix(strings.ToLower(fileName), ".pdf") {
			contentType = "application/pdf"
		}
	} else {
		http.NotFound(w, r)
		return
	}

	totalSize := sizeMB * 1024 * 1024

	etag := s.etagFor(totalSize)
	w.Header().Set("ETag", etag)
	w.Header().Set("Last-Modified", s.lastModified)
	w.Header().Set("Content-Type", contentType)
	w.Header().Set("Content-Disposition", fmt.Sprintf(`attachment; filename="%s"`, fileName))
	if !s.cfg.NoRanges {
		w.Header().Set("Accept-Ranges", "bytes")
	}

	if r.Method == http.MethodHead {
		w.Header().Set("Content-Length", strconv.FormatInt(totalSize, 10))
		w.WriteHeader(http.StatusOK)
		return
	}

	rangeHeader := strings.TrimSpace(r.Header.Get("Range"))
	isProbeRange := rangeHeader == "bytes=0-0"

	if s.cfg.MaxConns > 0 {
		cur := s.activeConns.Add(1)
		if int(cur) > s.cfg.MaxConns {
			s.activeConns.Add(-1)
			w.WriteHeader(http.StatusServiceUnavailable)
			return
		}
		defer s.activeConns.Add(-1)
		s.recordPeakConns(cur)
	} else if !isProbeRange {
		cur := s.activeConns.Add(1)
		defer s.activeConns.Add(-1)
		s.recordPeakConns(cur)
	}

	start := int64(0)
	end := totalSize - 1
	statusCode := http.StatusOK

	if !s.cfg.NoRanges && rangeHeader != "" && ifRangeMatches(r.Header.Get("If-Range"), etag, s.lastModified) {
		rStart, rEnd, ok := parseSingleByteRange(rangeHeader, totalSize)
		if !ok {
			w.Header().Set("Content-Range", fmt.Sprintf("bytes */%d", totalSize))
			w.WriteHeader(http.StatusRequestedRangeNotSatisfiable)
			return
		}
		start = rStart
		end = rEnd
		statusCode = http.StatusPartialContent
		w.Header().Set("Content-Range", fmt.Sprintf("bytes %d-%d/%d", start, end, totalSize))
	}

	var length int64
	if totalSize > 0 && end >= start {
		length = end - start + 1
	}

	w.Header().Set("Content-Length", strconv.FormatInt(length, 10))
	w.WriteHeader(statusCode)

	if length == 0 {
		return
	}

	bytesPerSec := s.cfg.BytesPerSec
	if s.cfg.SlowFirstConn && !isProbeRange {
		seq := s.downloadGetSeq.Add(1)
		baseRate := bytesPerSec
		if baseRate <= 0 {
			baseRate = defaultSlowBaseBytesPerSec
		}
		if seq == 1 {
			slowRate := baseRate / slowFirstConnDivisor
			if slowRate < 1024 {
				slowRate = 1024
			}
			bytesPerSec = slowRate
		} else {
			bytesPerSec = baseRate
		}
	}

	var lim *rate.Limiter
	if bytesPerSec > 0 {
		lim = rate.NewLimiter(rate.Limit(bytesPerSec), streamChunkSize)
	}

	flusher, _ := w.(http.Flusher)
	buf := make([]byte, streamChunkSize)
	var sent int64
	offset := start

	for sent < length {
		if r.Context().Err() != nil {
			return
		}
		chunk := length - sent
		if chunk > int64(len(buf)) {
			chunk = int64(len(buf))
		}
		if s.cfg.DropAfterBytes > 0 {
			remBeforeDrop := s.cfg.DropAfterBytes - sent
			if remBeforeDrop <= 0 {
				if flusher != nil {
					flusher.Flush()
				}
				panic(http.ErrAbortHandler)
			}
			if chunk > remBeforeDrop {
				chunk = remBeforeDrop
			}
		}

		if lim != nil {
			if err := lim.WaitN(r.Context(), int(chunk)); err != nil {
				return
			}
		}

		FillDeterministic(buf[:chunk], offset)
		n, err := w.Write(buf[:chunk])
		if n > 0 {
			sent += int64(n)
			offset += int64(n)
		}
		if err != nil {
			return
		}

		if s.cfg.DropAfterBytes > 0 && sent >= s.cfg.DropAfterBytes && sent < length {
			if flusher != nil {
				flusher.Flush()
			}
			panic(http.ErrAbortHandler)
		}
	}
}

func (s *Server) etagFor(totalSize int64) string {
	if s.cfg.ChangeETag {
		n := s.etagSeq.Add(1)
		return fmt.Sprintf(`"lab-%d-v%d"`, totalSize, n)
	}
	return fmt.Sprintf(`"lab-%d-v1"`, totalSize)
}

func (s *Server) recordPeakConns(cur int32) {
	for {
		prev := s.maxObservedConns.Load()
		if cur <= prev {
			return
		}
		if s.maxObservedConns.CompareAndSwap(prev, cur) {
			return
		}
	}
}

func ifRangeMatches(ifRange, etag, lastModified string) bool {
	ifRange = strings.TrimSpace(ifRange)
	if ifRange == "" {
		return true
	}
	return ifRange == etag || ifRange == lastModified
}

func parseSingleByteRange(header string, totalSize int64) (int64, int64, bool) {
	if totalSize <= 0 {
		return 0, 0, false
	}
	const prefix = "bytes="
	if !strings.HasPrefix(strings.ToLower(header), prefix) {
		return 0, 0, false
	}
	spec := strings.TrimSpace(header[len(prefix):])
	if spec == "" || strings.Contains(spec, ",") {
		return 0, 0, false
	}
	dash := strings.IndexByte(spec, '-')
	if dash < 0 {
		return 0, 0, false
	}
	startStr := strings.TrimSpace(spec[:dash])
	endStr := strings.TrimSpace(spec[dash+1:])

	if startStr == "" {
		suffix, err := strconv.ParseInt(endStr, 10, 64)
		if err != nil || suffix <= 0 {
			return 0, 0, false
		}
		if suffix >= totalSize {
			return 0, totalSize - 1, true
		}
		return totalSize - suffix, totalSize - 1, true
	}

	start, err := strconv.ParseInt(startStr, 10, 64)
	if err != nil || start < 0 || start >= totalSize {
		return 0, 0, false
	}

	if endStr == "" {
		return start, totalSize - 1, true
	}

	end, err := strconv.ParseInt(endStr, 10, 64)
	if err != nil || end < start {
		return 0, 0, false
	}
	if end >= totalSize {
		end = totalSize - 1
	}
	return start, end, true
}
