package main

import (
	"context"
	"errors"
	"fmt"
	"net/url"
	"os"
	"path/filepath"
	"strings"

	"github.com/modelcontextprotocol/go-sdk/mcp"
)

// listDownloadsInput defines parameters for the list_downloads MCP tool.
type listDownloadsInput struct {
	Status string `json:"status,omitempty" jsonschema:"Optional status filter: downloading, paused, queued, completed, or error."`
}

type listDownloadsOutput struct {
	Count     int              `json:"count"`
	Downloads []map[string]any `json:"downloads"`
}

// addDownloadInput defines parameters for the add_download MCP tool.
type addDownloadInput struct {
	URL      string `json:"url" jsonschema:"Required download URL. Only http://, https://, and magnet: links are allowed."`
	SaveDir  string `json:"saveDir,omitempty" jsonschema:"Optional destination folder inside the current user's home directory. Omit to use NovaDrop's default category folder."`
	FileName string `json:"fileName,omitempty" jsonschema:"Optional output file name (must not contain path separators)."`
}

type addDownloadOutput struct {
	Result map[string]any `json:"result"`
}

// downloadIDInput defines the download ID parameter shared by pause, resume, and status tools.
type downloadIDInput struct {
	ID string `json:"id" jsonschema:"The unique NovaDrop download identifier returned by list_downloads or add_download."`
}

// removeDownloadInput defines parameters for the remove_download MCP tool.
type removeDownloadInput struct {
	ID         string `json:"id" jsonschema:"The unique NovaDrop download identifier to remove."`
	DeleteFile bool   `json:"deleteFile,omitempty" jsonschema:"When true, also deletes the downloaded file inside NovaDrop's download folder from disk."`
}

type actionOutput struct {
	Result map[string]any `json:"result"`
}

type statusOutput struct {
	ID              string  `json:"id"`
	FileName        string  `json:"fileName"`
	FilePath        string  `json:"filePath"`
	Status          string  `json:"status"`
	TotalSize       int64   `json:"totalSize"`
	Downloaded      int64   `json:"downloaded"`
	ProgressPercent float64 `json:"progressPercent"`
	SpeedBps        int64   `json:"speedBps"`
	EtaSeconds      int64   `json:"etaSeconds"`
	ErrorMessage    string  `json:"errorMessage,omitempty"`
}

// newMCPServer creates a configured MCP server with all NovaDrop tools and
// strict safety enforcement.
func newMCPServer(client *daemonClient, homeDir string) *mcp.Server {
	srv := mcp.NewServer(&mcp.Implementation{
		Name:    "novadrop-mcp",
		Title:   "NovaDrop Download Manager",
		Version: version,
	}, nil)

	mcp.AddTool(srv, &mcp.Tool{
		Name:        "list_downloads",
		Description: "List downloads currently tracked by NovaDrop, optionally filtered by status (downloading, paused, queued, completed, error).",
	}, func(ctx context.Context, _ *mcp.CallToolRequest, in listDownloadsInput) (*mcp.CallToolResult, listDownloadsOutput, error) {
		if in.Status != "" {
			switch strings.ToLower(strings.TrimSpace(in.Status)) {
			case "downloading", "paused", "queued", "completed", "error":
			default:
				return nil, listDownloadsOutput{}, fmt.Errorf("unsupported status filter %q", in.Status)
			}
		}
		items, err := client.listDownloads(ctx, strings.ToLower(strings.TrimSpace(in.Status)))
		if err != nil {
			return nil, listDownloadsOutput{}, err
		}
		return nil, listDownloadsOutput{Count: len(items), Downloads: items}, nil
	})

	mcp.AddTool(srv, &mcp.Tool{
		Name:        "add_download",
		Description: "Add a new HTTP(S) or magnet download to NovaDrop and start it. Rejects non-http(s)/magnet URLs and saveDir paths outside the user's home directory.",
	}, func(ctx context.Context, _ *mcp.CallToolRequest, in addDownloadInput) (*mcp.CallToolResult, addDownloadOutput, error) {
		scheme, err := validateDownloadURL(in.URL)
		if err != nil {
			return nil, addDownloadOutput{}, err
		}
		cleanSaveDir, err := validateSaveDir(in.SaveDir, homeDir)
		if err != nil {
			return nil, addDownloadOutput{}, err
		}
		cleanName, err := validateFileName(in.FileName)
		if err != nil {
			return nil, addDownloadOutput{}, err
		}

		var res map[string]any
		if scheme == "magnet" {
			res, err = client.addMagnetDownload(ctx, strings.TrimSpace(in.URL), cleanSaveDir)
		} else {
			res, err = client.addHTTPDownload(ctx, strings.TrimSpace(in.URL), cleanSaveDir, cleanName)
		}
		if err != nil {
			return nil, addDownloadOutput{}, err
		}
		return nil, addDownloadOutput{Result: res}, nil
	})

	mcp.AddTool(srv, &mcp.Tool{
		Name:        "pause_download",
		Description: "Pause an active or queued download in NovaDrop by its download ID.",
	}, func(ctx context.Context, _ *mcp.CallToolRequest, in downloadIDInput) (*mcp.CallToolResult, actionOutput, error) {
		id := strings.TrimSpace(in.ID)
		if id == "" {
			return nil, actionOutput{}, errors.New("id is required")
		}
		res, err := client.pauseDownload(ctx, id)
		if err != nil {
			return nil, actionOutput{}, err
		}
		return nil, actionOutput{Result: res}, nil
	})

	mcp.AddTool(srv, &mcp.Tool{
		Name:        "resume_download",
		Description: "Resume a paused, queued, or failed download in NovaDrop by its download ID.",
	}, func(ctx context.Context, _ *mcp.CallToolRequest, in downloadIDInput) (*mcp.CallToolResult, actionOutput, error) {
		id := strings.TrimSpace(in.ID)
		if id == "" {
			return nil, actionOutput{}, errors.New("id is required")
		}
		res, err := client.resumeDownload(ctx, id)
		if err != nil {
			return nil, actionOutput{}, err
		}
		return nil, actionOutput{Result: res}, nil
	})

	mcp.AddTool(srv, &mcp.Tool{
		Name:        "remove_download",
		Description: "Remove a download entry from NovaDrop. Set deleteFile=true to also delete the downloaded file from the download folder.",
	}, func(ctx context.Context, _ *mcp.CallToolRequest, in removeDownloadInput) (*mcp.CallToolResult, actionOutput, error) {
		id := strings.TrimSpace(in.ID)
		if id == "" {
			return nil, actionOutput{}, errors.New("id is required")
		}
		res, err := client.removeDownload(ctx, id, in.DeleteFile)
		if err != nil {
			return nil, actionOutput{}, err
		}
		return nil, actionOutput{Result: res}, nil
	})

	mcp.AddTool(srv, &mcp.Tool{
		Name:        "get_status",
		Description: "Get live status, progress percentage, transfer speed, and ETA for a single NovaDrop download by ID.",
	}, func(ctx context.Context, _ *mcp.CallToolRequest, in downloadIDInput) (*mcp.CallToolResult, statusOutput, error) {
		id := strings.TrimSpace(in.ID)
		if id == "" {
			return nil, statusOutput{}, errors.New("id is required")
		}
		item, err := client.getDownload(ctx, id)
		if err != nil {
			return nil, statusOutput{}, err
		}
		out := buildStatusOutput(item)
		return nil, out, nil
	})

	return srv
}

// validateDownloadURL ensures only http://, https://, or magnet: URIs are accepted.
func validateDownloadURL(raw string) (string, error) {
	trimmed := strings.TrimSpace(raw)
	if trimmed == "" {
		return "", errors.New("url is required")
	}
	parsed, err := url.Parse(trimmed)
	if err != nil {
		return "", fmt.Errorf("invalid url: %w", err)
	}
	scheme := strings.ToLower(parsed.Scheme)
	switch scheme {
	case "http", "https":
		if strings.TrimSpace(parsed.Host) == "" {
			return "", errors.New("http(s) url must include a host")
		}
		return scheme, nil
	case "magnet":
		if !strings.Contains(strings.ToLower(parsed.RawQuery), "xt=") {
			return "", errors.New("magnet link must include an xt parameter")
		}
		return scheme, nil
	default:
		return "", fmt.Errorf("unsupported URL scheme %q: only http, https, and magnet are allowed", scheme)
	}
}

// validateSaveDir verifies that a requested destination directory stays strictly
// inside the user's home directory, rejecting path traversal and escaping symlinks.
func validateSaveDir(saveDir, homeDir string) (string, error) {
	trimmed := strings.TrimSpace(saveDir)
	if trimmed == "" {
		return "", nil
	}
	if strings.TrimSpace(homeDir) == "" {
		return "", errors.New("cannot validate saveDir: user home directory is unknown")
	}

	absHome, err := filepath.Abs(filepath.Clean(homeDir))
	if err != nil {
		return "", fmt.Errorf("resolve home directory: %w", err)
	}
	if resolvedHome, err := filepath.EvalSymlinks(absHome); err == nil {
		absHome = resolvedHome
	}

	// Expand leading "~" relative to homeDir.
	if trimmed == "~" {
		trimmed = absHome
	} else if strings.HasPrefix(trimmed, "~/") || strings.HasPrefix(trimmed, `~\`) {
		trimmed = filepath.Join(absHome, trimmed[2:])
	}

	absTarget, err := filepath.Abs(filepath.Clean(trimmed))
	if err != nil {
		return "", fmt.Errorf("invalid saveDir: %w", err)
	}

	// Resolve symlinks and Windows 8.3 short names on the deepest existing
	// ancestor, then re-attach any not-yet-created suffix so containment checks
	// operate on canonical paths and block escaping symlinks.
	resolvedTarget, err := canonicalizeWithNonExistentTail(absTarget)
	if err != nil {
		return "", fmt.Errorf("verify saveDir path: %w", err)
	}
	if !isPathWithinBase(absHome, resolvedTarget) {
		return "", errors.New("saveDir must be inside the user's home directory")
	}

	return resolvedTarget, nil
}

func canonicalizeWithNonExistentTail(absPath string) (string, error) {
	var tail []string
	cur := absPath
	for {
		if _, err := os.Stat(cur); err == nil {
			resolved, err := filepath.EvalSymlinks(cur)
			if err != nil {
				return "", err
			}
			for i := len(tail) - 1; i >= 0; i-- {
				resolved = filepath.Join(resolved, tail[i])
			}
			return filepath.Clean(resolved), nil
		}
		parent := filepath.Dir(cur)
		if parent == cur {
			return filepath.Clean(absPath), nil
		}
		tail = append(tail, filepath.Base(cur))
		cur = parent
	}
}

func isPathWithinBase(base, target string) bool {
	rel, err := filepath.Rel(base, target)
	if err != nil {
		return false
	}
	if rel == "." {
		return true
	}
	if rel == ".." || strings.HasPrefix(rel, ".."+string(filepath.Separator)) {
		return false
	}
	return true
}

func validateFileName(name string) (string, error) {
	trimmed := strings.TrimSpace(name)
	if trimmed == "" {
		return "", nil
	}
	if strings.ContainsAny(trimmed, `/\`) || trimmed == "." || trimmed == ".." {
		return "", errors.New("fileName must not contain path separators or traversal segments")
	}
	return trimmed, nil
}

func buildStatusOutput(item map[string]any) statusOutput {
	total := asInt64(item["totalSize"])
	downloaded := asInt64(item["downloaded"])
	status := asString(item["status"])
	var pct float64
	if status == "completed" {
		pct = 100
	} else if total > 0 {
		pct = float64(downloaded) / float64(total) * 100
		if pct > 100 {
			pct = 100
		}
	}
	return statusOutput{
		ID:              asString(item["id"]),
		FileName:        asString(item["fileName"]),
		FilePath:        asString(item["filePath"]),
		Status:          status,
		TotalSize:       total,
		Downloaded:      downloaded,
		ProgressPercent: pct,
		SpeedBps:        asInt64(item["speedBps"]),
		EtaSeconds:      asInt64(item["etaSeconds"]),
		ErrorMessage:    asString(item["errorMessage"]),
	}
}

func asString(v any) string {
	s, _ := v.(string)
	return s
}

func asInt64(v any) int64 {
	switch n := v.(type) {
	case float64:
		return int64(n)
	case int64:
		return n
	case int:
		return int64(n)
	default:
		return 0
	}
}
