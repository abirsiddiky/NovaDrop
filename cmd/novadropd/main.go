// Command novadropd runs the NovaDrop background download daemon, owning the
// download engine, queues, scheduler, SQLite database, and authenticated local
// REST + WebSocket API on 127.0.0.1.
package main

import (
	"context"
	"crypto/rand"
	"encoding/hex"
	"encoding/json"
	"errors"
	"flag"
	"fmt"
	"log"
	"net"
	"net/http"
	"os"
	"os/exec"
	"os/signal"
	"path/filepath"
	"runtime"
	"strings"
	"sync"
	"syscall"
	"time"

	"novadrop/internal/api"
	"novadrop/internal/appdirs"
	"novadrop/internal/devdiag"
	"novadrop/internal/manager"
	"novadrop/internal/redact"
	"novadrop/internal/store"
)

// version is injected at build time via -ldflags "-X main.version=...".
var version = "1.0.1"

var errInstanceAlreadyRunning = errors.New("novadropd is already running")

type daemonInfo struct {
	Port  int    `json:"port"`
	Token string `json:"token"`
	PID   int    `json:"pid"`
}

// failExit prints a single clear error line to stderr AND the log file (when
// available) before exiting with status 1. No silent os.Exit paths exist.
func failExit(logger *log.Logger, format string, args ...any) {
	msg := fmt.Sprintf("novadropd: "+format, args...)
	fmt.Fprintln(os.Stderr, msg)
	if logger != nil {
		logger.Println(msg)
	}
	os.Exit(1)
}

func main() {
	configureProcessSignals()

	noUILaunch := flag.Bool("no-ui-launch", false, "disable launching novadrop_ui automatically on capture requests")
	dataDirOverride := flag.String("data-dir", "", "optional override for NovaDrop data directory")
	printPaths := flag.Bool("print-paths", false, "print resolved NovaDrop paths as JSON and exit")
	showVersion := flag.Bool("version", false, "print novadropd version and exit")
	flag.Parse()

	if *showVersion {
		fmt.Printf("novadropd %s\n", version)
		return
	}

	if *printPaths {
		paths, err := appdirs.ResolvePaths()
		if err != nil {
			failExit(nil, "cannot resolve paths: %v", err)
		}
		if strings.TrimSpace(*dataDirOverride) != "" {
			d := filepath.Clean(*dataDirOverride)
			paths.ConfigDir = d
			paths.DataDir = d
			paths.LogsDir = filepath.Join(d, "logs")
			paths.RuntimeDir = d
			paths.DaemonJSONPath = filepath.Join(d, "daemon.json")
			paths.LockPath = filepath.Join(d, "novadropd.lock")
		}
		enc := json.NewEncoder(os.Stdout)
		enc.SetIndent("", "  ")
		if err := enc.Encode(paths); err != nil {
			failExit(nil, "cannot encode paths: %v", err)
		}
		return
	}

	dataDir := strings.TrimSpace(*dataDirOverride)
	if dataDir == "" {
		var err error
		dataDir, err = appdirs.DataDir()
		if err != nil {
			failExit(nil, "cannot resolve data dir: %v", err)
		}
	} else if err := os.MkdirAll(dataDir, 0o755); err != nil {
		failExit(nil, "cannot create data dir: %v", err)
	}

	daemonJSONPath, err := appdirs.DaemonJSONPath(*dataDirOverride)
	if err != nil {
		failExit(nil, "cannot resolve runtime dir: %v", err)
	}
	lockPath, err := appdirs.LockPath(*dataDirOverride)
	if err != nil {
		failExit(nil, "cannot resolve lock path: %v", err)
	}
	logsDir, err := appdirs.LogsDirFor(*dataDirOverride)
	if err != nil {
		failExit(nil, "cannot resolve logs dir: %v", err)
	}
	logPath := filepath.Join(logsDir, "novadropd.log")

	lock, err := acquireInstanceLock(lockPath)
	if errors.Is(err, errInstanceAlreadyRunning) {
		msg := "NovaDrop daemon already running"
		if info, readErr := readDaemonInfo(daemonJSONPath); readErr == nil && info.Port > 0 {
			msg = fmt.Sprintf("NovaDrop daemon already running on port %d", info.Port)
		}
		fmt.Fprintln(os.Stderr, msg)
		appendLogLine(logPath, msg)
		os.Exit(0)
	}
	if err != nil {
		failExit(nil, "cannot acquire instance lock: %v", err)
	}
	defer func() {
		lock.Release()
	}()

	logWriter, err := newRotatingFileWriter(logPath, logMaxFileBytes, logMaxFiles)
	if err != nil {
		failExit(nil, "cannot open log file: %v", err)
	}
	defer logWriter.Close()

	logger := log.New(logWriter, "", log.LstdFlags|log.LUTC)
	logger.Printf("novadropd starting (pid=%d, version=%s)", os.Getpid(), version)

	diagCtx, diagCancel := context.WithCancel(context.Background())
	defer diagCancel()
	if devdiag.Enabled() {
		devdiag.SetLogger(logger)
		if _, pprofErr := devdiag.StartPprof(diagCtx); pprofErr != nil {
			logger.Printf("devdiag: pprof failed: %v", pprofErr)
		}
		devdiag.StartStatsLoop(diagCtx)
	}

	dbPath := filepath.Join(dataDir, "novadrop.db")
	st, err := store.Open(dbPath)
	if err != nil {
		failExit(logger, "cannot open store: %v", err)
	}
	defer st.Close()

	var startupWarnings []string
	if warn := st.RecoveryWarning(); warn != "" {
		warnLine := "WARNING: " + warn
		fmt.Fprintln(os.Stderr, "novadropd: "+warnLine)
		logger.Println(warnLine)
		startupWarnings = append(startupWarnings, warn)
	}

	token, err := generateAuthToken()
	if err != nil {
		failExit(logger, "cannot generate auth token: %v", err)
	}

	shutdownCh := make(chan struct{})
	var shutdownOnce sync.Once
	triggerShutdown := func() {
		shutdownOnce.Do(func() {
			close(shutdownCh)
		})
	}

	var uiLauncher func() error
	var videoUILauncher func(string) error
	if !*noUILaunch {
		uiLauncher = launchCaptureUI
		videoUILauncher = launchVideoUI
	}

	mgr, err := manager.New(st, manager.Config{
		DataDir:         dataDir,
		UILauncher:      uiLauncher,
		VideoUILauncher: videoUILauncher,
		OnExitApp:       triggerShutdown,
		StartupWarnings: startupWarnings,
		Logf: func(format string, args ...any) {
			logger.Printf("%s", redact.Text(fmt.Sprintf(format, args...)))
		},
	})
	if err != nil {
		failExit(logger, "cannot start manager: %v", err)
	}

	// Safety net for portable and dev builds: ensure nmhost registry keys exist.
	if hostStatus := mgr.HostStatus(); !hostStatus.OK {
		if repaired, repairErr := mgr.RepairHostRegistration(); repairErr != nil {
			logger.Printf("nmhost auto-registration skipped: %v", repairErr)
		} else if repaired.OK {
			logger.Printf("nmhost native messaging host auto-registered")
		}
	}

	apiSrv, err := api.NewServer(mgr, api.Config{
		Token:      token,
		Version:    version,
		OnShutdown: triggerShutdown,
	})
	if err != nil {
		mgr.Close()
		failExit(logger, "cannot initialize api server: %v", err)
	}

	ln, err := api.ListenLoopback()
	if err != nil {
		mgr.Close()
		failExit(logger, "cannot listen on 127.0.0.1:0: %v", err)
	}
	port := ln.Addr().(*net.TCPAddr).Port

	installWatchdogLogger = logger
	startInstallWatchdog(triggerShutdown)

	if err := writeDaemonInfo(daemonJSONPath, daemonInfo{
		Port:  port,
		Token: token,
		PID:   os.Getpid(),
	}); err != nil {
		_ = ln.Close()
		mgr.Close()
		failExit(logger, "cannot write daemon.json: %v", err)
	}
	defer func() {
		_ = os.Remove(daemonJSONPath)
	}()

	httpSrv := &http.Server{
		Handler:           apiSrv.Handler(),
		ReadHeaderTimeout: 15 * time.Second,
	}

	serveErrCh := make(chan error, 1)
	go func() {
		logger.Printf("listening on 127.0.0.1:%d", port)
		if err := httpSrv.Serve(ln); err != nil && !errors.Is(err, http.ErrServerClosed) {
			serveErrCh <- err
		}
		close(serveErrCh)
	}()

	sigCh := make(chan os.Signal, 2)
	signal.Notify(sigCh, os.Interrupt, syscall.SIGTERM)
	defer signal.Stop(sigCh)

	sessWin := startSessionWindow(logger, triggerShutdown)
	defer sessWin.Close()

	select {
	case sig := <-sigCh:
		logger.Printf("received signal %v, starting fast shutdown", sig)
	case <-shutdownCh:
		logger.Printf("shutdown requested (session end / API / scheduler), starting fast shutdown")
	case err := <-serveErrCh:
		if err != nil {
			fmt.Fprintf(os.Stderr, "novadropd: HTTP server error: %v\n", err)
			logger.Printf("HTTP server error: %v", err)
		}
	}

	// Hard 3-second shutdown deadline so Windows Restart/Shutdown or SIGTERM
	// can NEVER hang even if a kernel file write is stalled (sidecars are
	// already saved every second).
	hardExitTimer := time.AfterFunc(3*time.Second, func() {
		logger.Printf("fast shutdown 3s hard deadline reached; removing daemon.json and exiting")
		_ = os.Remove(daemonJSONPath)
		os.Exit(0)
	})
	defer hardExitTimer.Stop()

	shutdownCtx, cancel := context.WithTimeout(context.Background(), 500*time.Millisecond)
	defer cancel()
	if err := httpSrv.Shutdown(shutdownCtx); err != nil {
		logger.Printf("HTTP shutdown warning: %v", err)
	}
	mgr.Close()
	_ = st.Close()
	_ = os.Remove(daemonJSONPath)
	logger.Printf("novadropd stopped cleanly")
}

func readDaemonInfo(path string) (*daemonInfo, error) {
	raw, err := os.ReadFile(path)
	if err != nil {
		return nil, err
	}
	var info daemonInfo
	if err := json.Unmarshal(raw, &info); err != nil {
		return nil, err
	}
	return &info, nil
}

func appendLogLine(logPath, msg string) {
	if err := os.MkdirAll(filepath.Dir(logPath), 0o755); err != nil {
		return
	}
	f, err := os.OpenFile(logPath, os.O_CREATE|os.O_WRONLY|os.O_APPEND, 0o600)
	if err != nil {
		return
	}
	defer f.Close()
	l := log.New(f, "", log.LstdFlags|log.LUTC)
	l.Println(msg)
}

func generateAuthToken() (string, error) {
	buf := make([]byte, 32)
	if _, err := rand.Read(buf); err != nil {
		return "", fmt.Errorf("read random bytes: %w", err)
	}
	return hex.EncodeToString(buf), nil
}

func writeDaemonInfo(path string, info daemonInfo) error {
	data, err := json.MarshalIndent(info, "", "  ")
	if err != nil {
		return fmt.Errorf("marshal daemon.json: %w", err)
	}

	dir := filepath.Dir(path)
	tmp, err := os.CreateTemp(dir, ".daemon-*.tmp")
	if err != nil {
		return fmt.Errorf("create temp daemon.json: %w", err)
	}
	tmpPath := tmp.Name()
	cleanup := func() { _ = os.Remove(tmpPath) }

	_ = tmp.Chmod(0o600)
	if _, err := tmp.Write(data); err != nil {
		_ = tmp.Close()
		cleanup()
		return err
	}
	if err := tmp.Sync(); err != nil {
		_ = tmp.Close()
		cleanup()
		return err
	}
	if err := tmp.Close(); err != nil {
		cleanup()
		return err
	}
	if err := os.Rename(tmpPath, path); err != nil {
		cleanup()
		return err
	}
	return nil
}

func launchUIWithArgs(args ...string) error {
	var uiPath string
	if override := strings.TrimSpace(os.Getenv("NOVADROP_UI_PATH")); override != "" {
		if fi, err := os.Stat(override); err == nil && !fi.IsDir() {
			uiPath = override
		}
	}
	if uiPath == "" {
		exeDir, err := appdirs.ExecutableDir()
		if err != nil {
			return err
		}
		uiName := "novadrop_ui"
		if runtime.GOOS == "windows" {
			uiName += ".exe"
		}
		candidate := filepath.Join(exeDir, uiName)
		if _, err := os.Stat(candidate); err == nil {
			uiPath = candidate
		} else if runtime.GOOS != "windows" {
			for _, bin := range []string{"novadrop-ui", "novadrop_ui"} {
				if found, lookErr := exec.LookPath(bin); lookErr == nil && found != "" {
					uiPath = found
					break
				}
			}
		}
		if uiPath == "" {
			return fmt.Errorf("UI binary not found at %s", candidate)
		}
	}
	cmd := exec.Command(uiPath, args...)
	configureDetachedCmd(cmd)
	return cmd.Start()
}

func launchCaptureUI() error {
	return launchUIWithArgs("--capture")
}

func launchVideoUI(requestID string) error {
	if requestID == "" {
		return launchUIWithArgs("--video")
	}
	return launchUIWithArgs("--video", requestID)
}
