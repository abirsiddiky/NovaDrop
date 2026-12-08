package main

import (
	"errors"
	"fmt"
	"net/http"
	"strings"

	"novadrop/internal/manager"
	"novadrop/internal/store"
)

// idmOptions holds parsed legacy IDM-style "/" command-line switches.
type idmOptions struct {
	URL        string
	SavePath   string
	FileName   string
	Silent     bool
	AddOnly    bool
	StartQueue bool
	QuitAfter  bool
	HangUp     bool
}

func parseIDMSwitches(args []string) (idmOptions, error) {
	var opts idmOptions
	for i := 0; i < len(args); i++ {
		arg := strings.TrimSpace(args[i])
		if arg == "" {
			continue
		}
		switch strings.ToLower(arg) {
		case "/d":
			if i+1 >= len(args) {
				return opts, errors.New("/d requires a URL")
			}
			i++
			opts.URL = args[i]
		case "/p":
			if i+1 >= len(args) {
				return opts, errors.New("/p requires a directory path")
			}
			i++
			opts.SavePath = args[i]
		case "/f":
			if i+1 >= len(args) {
				return opts, errors.New("/f requires a file name")
			}
			i++
			opts.FileName = args[i]
		case "/n":
			opts.Silent = true
		case "/a":
			opts.AddOnly = true
		case "/s":
			opts.StartQueue = true
		case "/q":
			opts.QuitAfter = true
		case "/h":
			opts.HangUp = true
		default:
			return opts, fmt.Errorf("unknown switch %q", arg)
		}
	}
	if opts.URL == "" && !opts.StartQueue && !opts.QuitAfter && !opts.HangUp {
		return opts, errors.New("no action specified (expected /d URL or /s)")
	}
	return opts, nil
}

func runIDMSwitches(args []string, dataDirOverride string) error {
	opts, err := parseIDMSwitches(args)
	if err != nil {
		return err
	}

	client, err := connectOrStartDaemon(dataDirOverride)
	if err != nil {
		return err
	}

	// Map /q or /h to main queue's onFinish action.
	if opts.HangUp || opts.QuitAfter {
		onFinish := store.OnFinishExitApp
		if opts.HangUp {
			onFinish = store.OnFinishShutdown
		}
		var updated store.QueueRecord
		if _, err := client.doJSON(http.MethodPut, "/api/v1/queues/"+store.DefaultQueueID, map[string]any{
			"onFinish": onFinish,
		}, &updated); err != nil {
			return err
		}
	}

	if opts.URL != "" {
		req := manager.AddRequest{
			URL:      opts.URL,
			SavePath: opts.SavePath,
			FileName: opts.FileName,
			QueueID:  store.DefaultQueueID,
			StartNow: !opts.AddOnly,
		}
		var created store.DownloadRecord
		if _, err := client.doJSON(http.MethodPost, "/api/v1/downloads", req, &created); err != nil {
			return err
		}
		if !opts.Silent {
			fmt.Printf("Added %s (%s) [%s]\n", created.ID, created.FileName, created.Status)
		}
	}

	if opts.StartQueue {
		if _, err := client.doJSON(http.MethodPost, "/api/v1/queues/"+store.DefaultQueueID+"/start", nil, nil); err != nil {
			return err
		}
		if !opts.Silent {
			fmt.Println("Started queue Main")
		}
	}

	return nil
}
