package main

import (
	"encoding/base64"
	"encoding/json"
	"errors"
	"fmt"
	"net/http"
	"net/url"
	"os"
	"strconv"
	"strings"
	"text/tabwriter"

	"github.com/spf13/cobra"

	"novadrop/internal/engine"
	"novadrop/internal/manager"
	"novadrop/internal/store"
	"novadrop/internal/torrentsvc"
)

func buildRootCmd() *cobra.Command {
	var dataDir string

	root := &cobra.Command{
		Use:           "novadrop",
		Short:         "NovaDrop command-line interface",
		Version:       version,
		SilenceUsage:  true,
		SilenceErrors: true,
	}
	root.PersistentFlags().StringVar(&dataDir, "data-dir", "", "override NovaDrop data directory")

	root.AddCommand(
		newAddCmd(&dataDir),
		newListCmd(&dataDir),
		newStatusCmd(&dataDir),
		newPauseCmd(&dataDir),
		newResumeCmd(&dataDir),
		newRmCmd(&dataDir),
		newQueueCmd(&dataDir),
		newSettingsCmd(&dataDir),
	)
	return root
}

func newAddCmd(dataDir *string) *cobra.Command {
	var (
		outDir   string
		fileName string
		conns    int
		limitKB  int64
		headers  []string
		noStart  bool
		quiet    bool
		queueID  string
		desc     string
	)

	cmd := &cobra.Command{
		Use:   "add <url>",
		Short: "Add a download to NovaDrop",
		Args:  cobra.RangeArgs(1, 2),
		RunE: func(cmd *cobra.Command, args []string) error {
			hdrMap := make(map[string]string, len(headers))
			for _, h := range headers {
				k, v, ok := strings.Cut(h, ":")
				if !ok || strings.TrimSpace(k) == "" {
					return fmt.Errorf("invalid header %q (expected 'Key: Value')", h)
				}
				hdrMap[strings.TrimSpace(k)] = strings.TrimSpace(v)
			}

			client, err := connectOrStartDaemon(*dataDir)
			if err != nil {
				return err
			}

			// Support IDM-style /n silent flag alongside --quiet/-q.
			target := ""
			for _, a := range args {
				if strings.EqualFold(strings.TrimSpace(a), "/n") {
					quiet = true
					continue
				}
				if target == "" {
					target = strings.TrimSpace(a)
				}
			}
			if target == "" {
				return errors.New("URL is required")
			}
			wantProgress := !noStart && !quiet

			if strings.HasPrefix(strings.ToLower(target), "magnet:") ||
				strings.HasSuffix(strings.ToLower(target), ".torrent") {
				var addReq torrentsvc.AddRequest
				if strings.HasPrefix(strings.ToLower(target), "magnet:") {
					addReq.Magnet = target
				} else {
					raw, readErr := os.ReadFile(target)
					if readErr != nil {
						return fmt.Errorf("read torrent file: %w", readErr)
					}
					addReq.TorrentFileBase64 = base64.StdEncoding.EncodeToString(raw)
				}
				var meta torrentsvc.TorrentMetadata
				if _, err := client.doJSON(http.MethodPost, "/api/v1/torrents", addReq, &meta); err != nil {
					return err
				}
				indexes := make([]int, len(meta.Files))
				for i := range meta.Files {
					indexes[i] = meta.Files[i].Index
				}
				var dl store.DownloadRecord
				if _, err := client.doJSON(
					http.MethodPost,
					"/api/v1/torrents/"+url.PathEscape(meta.ID)+"/start",
					map[string]any{"fileIndexes": indexes, "savePath": outDir, "showProgress": wantProgress},
					&dl,
				); err != nil {
					return err
				}
				fmt.Fprintf(cmd.OutOrStdout(), "%s\t%s\t%s\t%s\n", dl.ID, dl.Status, dl.FileName, dl.FilePath)
				return nil
			}

			req := manager.AddRequest{
				URL:          target,
				Headers:      hdrMap,
				FileName:     fileName,
				SavePath:     outDir,
				MaxConns:     conns,
				SpeedLimit:   limitKB * 1024,
				QueueID:      queueID,
				StartNow:     !noStart,
				Description:  desc,
				ShowProgress: wantProgress,
			}

			var dl store.DownloadRecord
			if _, err := client.doJSON(http.MethodPost, "/api/v1/downloads", req, &dl); err != nil {
				return err
			}
			fmt.Fprintf(cmd.OutOrStdout(), "%s\t%s\t%s\t%s\n", dl.ID, dl.Status, dl.FileName, dl.FilePath)
			return nil
		},
	}

	cmd.Flags().StringVar(&outDir, "out", "", "output directory")
	cmd.Flags().StringVar(&fileName, "name", "", "override output file name")
	cmd.Flags().IntVar(&conns, "conns", 0, "maximum connections for this download")
	cmd.Flags().Int64Var(&limitKB, "limit", 0, "per-download speed limit in KB/s")
	cmd.Flags().StringArrayVar(&headers, "header", nil, `extra HTTP header ("Key: Value")`)
	cmd.Flags().BoolVar(&noStart, "no-start", false, "add to queue without starting immediately")
	cmd.Flags().BoolVarP(&quiet, "quiet", "q", false, "suppress automatic progress window popup")
	cmd.Flags().StringVar(&queueID, "queue", "", "target queue ID or name")
	cmd.Flags().StringVar(&desc, "desc", "", "optional description")
	return cmd
}

func newListCmd(dataDir *string) *cobra.Command {
	var (
		status   string
		category string
		queueID  string
	)

	cmd := &cobra.Command{
		Use:   "list",
		Short: "List downloads",
		RunE: func(cmd *cobra.Command, _ []string) error {
			client, err := connectOrStartDaemon(*dataDir)
			if err != nil {
				return err
			}

			params := url.Values{}
			if status != "" {
				params.Set("status", status)
			}
			if category != "" {
				params.Set("category", category)
			}
			if queueID != "" {
				params.Set("queueId", queueID)
			}
			path := "/api/v1/downloads"
			if enc := params.Encode(); enc != "" {
				path += "?" + enc
			}

			var items []store.DownloadRecord
			if _, err := client.doJSON(http.MethodGet, path, nil, &items); err != nil {
				return err
			}

			tw := tabwriter.NewWriter(cmd.OutOrStdout(), 0, 2, 2, ' ', 0)
			fmt.Fprintln(tw, "ID\tSTATUS\tPROGRESS\tSPEED\tCATEGORY\tFILE")
			for _, d := range items {
				fmt.Fprintf(tw, "%s\t%s\t%s\t%s\t%s\t%s\n",
					d.ID,
					d.Status,
					formatProgress(d.Downloaded, d.TotalSize),
					formatSpeed(d.SpeedBps),
					d.Category,
					d.FileName,
				)
			}
			return tw.Flush()
		},
	}

	cmd.Flags().StringVar(&status, "status", "", "filter by status")
	cmd.Flags().StringVar(&category, "category", "", "filter by category")
	cmd.Flags().StringVar(&queueID, "queue", "", "filter by queue ID")
	return cmd
}

func newStatusCmd(dataDir *string) *cobra.Command {
	var watch bool

	cmd := &cobra.Command{
		Use:   "status <id>",
		Short: "Show download status (optionally live progress bar with --watch)",
		Args:  cobra.ExactArgs(1),
		RunE: func(cmd *cobra.Command, args []string) error {
			id := args[0]
			client, err := connectOrStartDaemon(*dataDir)
			if err != nil {
				return err
			}

			var dl store.DownloadRecord
			if _, err := client.doJSON(http.MethodGet, "/api/v1/downloads/"+url.PathEscape(id), nil, &dl); err != nil {
				return err
			}

			if !watch {
				printDownloadStatus(cmd.OutOrStdout(), dl)
				return nil
			}

			return watchDownload(cmd.OutOrStdout(), client, dl)
		},
	}

	cmd.Flags().BoolVar(&watch, "watch", false, "stream live progress bar until finished")
	return cmd
}

func printDownloadStatus(w ioWriter, dl store.DownloadRecord) {
	fmt.Fprintf(w, "ID:         %s\n", dl.ID)
	fmt.Fprintf(w, "File:       %s\n", dl.FileName)
	fmt.Fprintf(w, "Path:       %s\n", dl.FilePath)
	fmt.Fprintf(w, "Status:     %s\n", dl.Status)
	fmt.Fprintf(w, "Progress:   %s\n", formatProgress(dl.Downloaded, dl.TotalSize))
	fmt.Fprintf(w, "Speed:      %s\n", formatSpeed(dl.SpeedBps))
	fmt.Fprintf(w, "ETA:        %s\n", formatETA(dl.ETASeconds))
	fmt.Fprintf(w, "Category:   %s\n", dl.Category)
	fmt.Fprintf(w, "Queue:      %s\n", dl.QueueID)
	if dl.ErrorMessage != "" {
		fmt.Fprintf(w, "Error:      %s\n", dl.ErrorMessage)
	}
}

type ioWriter interface {
	Write(p []byte) (n int, err error)
}

func watchDownload(w ioWriter, client *daemonClient, initial store.DownloadRecord) error {
	renderBar(w, initial.FileName, initial.Status, initial.Downloaded, initial.TotalSize, initial.SpeedBps, initial.ETASeconds)
	if initial.Status == engine.StatusCompleted {
		fmt.Fprintln(w)
		return nil
	}
	if initial.Status == engine.StatusError {
		fmt.Fprintln(w)
		return fmt.Errorf("download failed: %s", initial.ErrorMessage)
	}

	conn, err := client.dialEvents()
	if err != nil {
		return err
	}
	defer conn.Close()

	for {
		var raw struct {
			Type string          `json:"type"`
			Data json.RawMessage `json:"data"`
		}
		if err := conn.ReadJSON(&raw); err != nil {
			fmt.Fprintln(w)
			return fmt.Errorf("event stream closed: %w", err)
		}

		switch raw.Type {
		case manager.EventProgress:
			var ev engine.ProgressEvent
			if json.Unmarshal(raw.Data, &ev) == nil && ev.ID == initial.ID {
				renderBar(w, initial.FileName, ev.Status, ev.Downloaded, ev.TotalSize, ev.SpeedBps, ev.ETASeconds)
				if ev.Status == engine.StatusCompleted {
					fmt.Fprintln(w)
					return nil
				}
				if ev.Status == engine.StatusError {
					fmt.Fprintln(w)
					return fmt.Errorf("download failed: %s", ev.Error)
				}
			}
		case manager.EventState:
			var rec store.DownloadRecord
			if json.Unmarshal(raw.Data, &rec) == nil && rec.ID == initial.ID {
				renderBar(w, rec.FileName, rec.Status, rec.Downloaded, rec.TotalSize, rec.SpeedBps, rec.ETASeconds)
				if rec.Status == engine.StatusCompleted {
					fmt.Fprintln(w)
					return nil
				}
				if rec.Status == engine.StatusError {
					fmt.Fprintln(w)
					return fmt.Errorf("download failed: %s", rec.ErrorMessage)
				}
			}
		}
	}
}

func renderBar(w ioWriter, name, status string, downloaded, total, speed, eta int64) {
	const barWidth = 28
	pct := 0.0
	filled := 0
	if total > 0 {
		pct = float64(downloaded) * 100.0 / float64(total)
		if pct > 100 {
			pct = 100
		}
		filled = int(pct / 100.0 * barWidth)
	}
	bar := strings.Repeat("#", filled) + strings.Repeat("-", barWidth-filled)
	fmt.Fprintf(w, "\r[%s] %5.1f%%  %s  %s  ETA %s  (%s) %s   ",
		bar, pct, formatProgress(downloaded, total), formatSpeed(speed), formatETA(eta), status, name)
}

func newPauseCmd(dataDir *string) *cobra.Command {
	return &cobra.Command{
		Use:   "pause <id|all>",
		Short: "Pause one download or all downloads",
		Args:  cobra.ExactArgs(1),
		RunE: func(cmd *cobra.Command, args []string) error {
			client, err := connectOrStartDaemon(*dataDir)
			if err != nil {
				return err
			}
			if strings.EqualFold(args[0], "all") {
				if _, err := client.doJSON(http.MethodPost, "/api/v1/downloads/stop-all", nil, nil); err != nil {
					return err
				}
				fmt.Fprintln(cmd.OutOrStdout(), "Paused all downloads")
				return nil
			}
			var dl store.DownloadRecord
			if _, err := client.doJSON(http.MethodPost, "/api/v1/downloads/"+url.PathEscape(args[0])+"/pause", nil, &dl); err != nil {
				return err
			}
			fmt.Fprintf(cmd.OutOrStdout(), "Paused %s (%s)\n", dl.ID, dl.Status)
			return nil
		},
	}
}

func newResumeCmd(dataDir *string) *cobra.Command {
	return &cobra.Command{
		Use:   "resume <id|all>",
		Short: "Resume one download or all downloads",
		Args:  cobra.ExactArgs(1),
		RunE: func(cmd *cobra.Command, args []string) error {
			client, err := connectOrStartDaemon(*dataDir)
			if err != nil {
				return err
			}
			if strings.EqualFold(args[0], "all") {
				if _, err := client.doJSON(http.MethodPost, "/api/v1/downloads/resume-all", nil, nil); err != nil {
					return err
				}
				fmt.Fprintln(cmd.OutOrStdout(), "Resumed all downloads")
				return nil
			}
			var dl store.DownloadRecord
			if _, err := client.doJSON(http.MethodPost, "/api/v1/downloads/"+url.PathEscape(args[0])+"/resume", nil, &dl); err != nil {
				return err
			}
			fmt.Fprintf(cmd.OutOrStdout(), "Resumed %s (%s)\n", dl.ID, dl.Status)
			return nil
		},
	}
}

func newRmCmd(dataDir *string) *cobra.Command {
	var deleteFile bool
	cmd := &cobra.Command{
		Use:   "rm <id>",
		Short: "Remove a download (optionally deleting its file)",
		Args:  cobra.ExactArgs(1),
		RunE: func(cmd *cobra.Command, args []string) error {
			client, err := connectOrStartDaemon(*dataDir)
			if err != nil {
				return err
			}
			path := fmt.Sprintf("/api/v1/downloads/%s?deleteFile=%t", url.PathEscape(args[0]), deleteFile)
			if _, err := client.doJSON(http.MethodDelete, path, nil, nil); err != nil {
				return err
			}
			fmt.Fprintf(cmd.OutOrStdout(), "Removed %s\n", args[0])
			return nil
		},
	}
	cmd.Flags().BoolVar(&deleteFile, "delete-file", false, "also delete the downloaded file from disk")
	return cmd
}

func newQueueCmd(dataDir *string) *cobra.Command {
	queueCmd := &cobra.Command{
		Use:   "queue",
		Short: "Control download queues",
	}

	startCmd := &cobra.Command{
		Use:   "start <name>",
		Short: "Start a queue by name or ID",
		Args:  cobra.ExactArgs(1),
		RunE: func(cmd *cobra.Command, args []string) error {
			client, err := connectOrStartDaemon(*dataDir)
			if err != nil {
				return err
			}
			if _, err := client.doJSON(http.MethodPost, "/api/v1/queues/"+url.PathEscape(args[0])+"/start", nil, nil); err != nil {
				return err
			}
			fmt.Fprintf(cmd.OutOrStdout(), "Started queue %s\n", args[0])
			return nil
		},
	}

	stopCmd := &cobra.Command{
		Use:   "stop <name>",
		Short: "Stop a queue by name or ID",
		Args:  cobra.ExactArgs(1),
		RunE: func(cmd *cobra.Command, args []string) error {
			client, err := connectOrStartDaemon(*dataDir)
			if err != nil {
				return err
			}
			if _, err := client.doJSON(http.MethodPost, "/api/v1/queues/"+url.PathEscape(args[0])+"/stop", nil, nil); err != nil {
				return err
			}
			fmt.Fprintf(cmd.OutOrStdout(), "Stopped queue %s\n", args[0])
			return nil
		},
	}

	queueCmd.AddCommand(startCmd, stopCmd)
	return queueCmd
}

func newSettingsCmd(dataDir *string) *cobra.Command {
	settingsCmd := &cobra.Command{
		Use:   "settings",
		Short: "Read or update NovaDrop settings",
	}

	getCmd := &cobra.Command{
		Use:   "get [key]",
		Short: "Get all settings or a single setting key",
		Args:  cobra.MaximumNArgs(1),
		RunE: func(cmd *cobra.Command, args []string) error {
			client, err := connectOrStartDaemon(*dataDir)
			if err != nil {
				return err
			}
			var raw map[string]any
			if _, err := client.doJSON(http.MethodGet, "/api/v1/settings", nil, &raw); err != nil {
				return err
			}
			if len(args) == 0 {
				enc := json.NewEncoder(cmd.OutOrStdout())
				enc.SetIndent("", "  ")
				return enc.Encode(raw)
			}
			val, ok := raw[args[0]]
			if !ok {
				return fmt.Errorf("unknown setting key %q", args[0])
			}
			out, err := json.Marshal(val)
			if err != nil {
				return err
			}
			fmt.Fprintln(cmd.OutOrStdout(), string(out))
			return nil
		},
	}

	setCmd := &cobra.Command{
		Use:   "set <key> <value>",
		Short: "Update a single setting key",
		Args:  cobra.ExactArgs(2),
		RunE: func(cmd *cobra.Command, args []string) error {
			key, rawVal := args[0], args[1]
			parsed, err := parseSettingValue(key, rawVal)
			if err != nil {
				return err
			}
			client, err := connectOrStartDaemon(*dataDir)
			if err != nil {
				return err
			}
			var updated store.Settings
			if _, err := client.doJSON(http.MethodPut, "/api/v1/settings", map[string]any{key: parsed}, &updated); err != nil {
				return err
			}
			fmt.Fprintf(cmd.OutOrStdout(), "Updated %s\n", key)
			return nil
		},
	}

	settingsCmd.AddCommand(getCmd, setCmd)
	return settingsCmd
}

func parseSettingValue(key, raw string) (any, error) {
	switch key {
	case "maxConnsDefault":
		v, err := strconv.Atoi(raw)
		if err != nil {
			return nil, fmt.Errorf("%s requires an integer", key)
		}
		return v, nil
	case "globalSpeedLimit", "perDownloadLimit", "minCaptureSizeKB":
		v, err := strconv.ParseInt(raw, 10, 64)
		if err != nil {
			return nil, fmt.Errorf("%s requires an integer", key)
		}
		return v, nil
	case "askBeforeStart":
		v, err := strconv.ParseBool(raw)
		if err != nil {
			return nil, fmt.Errorf("%s requires true or false", key)
		}
		return v, nil
	case "captureExtensions", "captureExcludedHosts":
		if strings.TrimSpace(raw) == "" {
			return []string{}, nil
		}
		parts := strings.Split(raw, ",")
		out := make([]string, 0, len(parts))
		for _, p := range parts {
			if t := strings.TrimSpace(p); t != "" {
				out = append(out, t)
			}
		}
		return out, nil
	case "downloadsRoot", "proxy", "userAgent", "theme", "language":
		return raw, nil
	default:
		return nil, errors.New("unknown setting key: " + key)
	}
}

func formatProgress(downloaded, total int64) string {
	if total <= 0 {
		return formatBytes(downloaded) + " / ?"
	}
	pct := float64(downloaded) * 100.0 / float64(total)
	return fmt.Sprintf("%s / %s (%.1f%%)", formatBytes(downloaded), formatBytes(total), pct)
}

func formatBytes(b int64) string {
	const (
		kb = 1024.0
		mb = kb * 1024
		gb = mb * 1024
	)
	fb := float64(b)
	switch {
	case fb >= gb:
		return fmt.Sprintf("%.2f GiB", fb/gb)
	case fb >= mb:
		return fmt.Sprintf("%.2f MiB", fb/mb)
	case fb >= kb:
		return fmt.Sprintf("%.1f KiB", fb/kb)
	default:
		return fmt.Sprintf("%d B", b)
	}
}

func formatSpeed(bps int64) string {
	if bps <= 0 {
		return "0 B/s"
	}
	return formatBytes(bps) + "/s"
}

func formatETA(secs int64) string {
	if secs < 0 {
		return "--:--"
	}
	h := secs / 3600
	m := (secs % 3600) / 60
	s := secs % 60
	if h > 0 {
		return fmt.Sprintf("%dh%02dm%02ds", h, m, s)
	}
	return fmt.Sprintf("%02d:%02d", m, s)
}
