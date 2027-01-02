package manager

import (
	"context"
	"errors"
	"path/filepath"
	"runtime"
	"strings"
	"time"

	"novadrop/internal/video"
)

const toolPathsSettingKey = "tool_paths"

func (m *Manager) resolvedToolsDir() string {
	if strings.TrimSpace(m.toolsDir) != "" {
		return m.toolsDir
	}
	if strings.TrimSpace(m.dataDir) != "" {
		return filepath.Join(m.dataDir, "tools")
	}
	return video.DefaultToolsDir()
}

func (m *Manager) loadToolPaths() {
	var saved map[string]string
	if err := m.store.GetSetting(toolPathsSettingKey, &saved); err != nil || len(saved) == 0 {
		return
	}
	m.mu.Lock()
	defer m.mu.Unlock()
	for k, v := range saved {
		k = strings.ToLower(strings.TrimSpace(k))
		v = strings.TrimSpace(v)
		if (k == "yt-dlp" || k == "ffmpeg") && v != "" {
			m.toolPaths[k] = v
		}
	}
}

func (m *Manager) copyToolPathsLocked() map[string]string {
	if len(m.toolPaths) == 0 {
		return nil
	}
	cp := make(map[string]string, len(m.toolPaths))
	for k, v := range m.toolPaths {
		cp[k] = v
	}
	return cp
}

func (m *Manager) copyToolPaths() map[string]string {
	m.mu.Lock()
	defer m.mu.Unlock()
	return m.copyToolPathsLocked()
}

func isJobRunning(state string) bool {
	return state == "downloading" || state == "extracting" || state == "verifying"
}

// ToolsStatus reports installed status, versions, paths, and current install
// job state for yt-dlp and ffmpeg.
func (m *Manager) ToolsStatus() video.ToolStatus {
	m.mu.Lock()
	custom := m.copyToolPathsLocked()
	job := m.toolJob
	m.mu.Unlock()

	if job.State == "" {
		job.State = "idle"
	}
	st := video.LocateTools(m.resolvedToolsDir(), custom)
	st.Job = job
	return st
}

// StartToolsInstall starts an asynchronous background installation job for the
// requested tools (defaulting to any missing tools among yt-dlp and ffmpeg).
// Calling it while a job is already running reuses and returns the running job.
func (m *Manager) StartToolsInstall(requested []string) (video.ToolInstallJob, video.ToolStatus) {
	m.mu.Lock()
	if isJobRunning(m.toolJob.State) {
		running := m.toolJob
		custom := m.copyToolPathsLocked()
		m.mu.Unlock()
		st := video.LocateTools(m.resolvedToolsDir(), custom)
		st.Job = running
		return running, st
	}
	custom := m.copyToolPathsLocked()
	m.mu.Unlock()

	// Run filesystem & binary checks OUTSIDE m.mu.Lock().
	toolsDir := m.resolvedToolsDir()
	currentStatus := video.LocateTools(toolsDir, custom)

	m.mu.Lock()
	if isJobRunning(m.toolJob.State) {
		running := m.toolJob
		m.mu.Unlock()
		currentStatus.Job = running
		return running, currentStatus
	}

	queue := normalizeRequestedTools(requested, currentStatus, m.effectiveToolSources())
	if len(queue) == 0 {
		m.toolJob = video.ToolInstallJob{
			ID:      newID(),
			State:   "done",
			Percent: 100,
		}
		doneJob := m.toolJob
		m.mu.Unlock()
		currentStatus.Job = doneJob
		m.bus.Publish(Event{Type: EventToolsProgress, Data: currentStatus})
		return doneJob, currentStatus
	}

	jobCtx, cancel := context.WithCancel(m.ctx)
	job := video.ToolInstallJob{
		ID:      newID(),
		State:   "downloading",
		Tool:    queue[0],
		Percent: 0,
	}
	m.toolJob = job
	m.toolJobCancel = cancel
	cfg := m.settings
	m.mu.Unlock()

	initialStatus := m.ToolsStatus()
	m.bus.Publish(Event{Type: EventToolsProgress, Data: initialStatus})

	m.wg.Add(1)
	go func() {
		defer m.wg.Done()
		defer cancel()
		m.runToolsInstallJob(jobCtx, job.ID, queue, toolsDir, m.runtimeProxyString(cfg))
	}()

	return job, initialStatus
}

func (m *Manager) effectiveToolSources() map[string]video.ToolSource {
	if len(m.toolSources) > 0 {
		return m.toolSources
	}
	return video.ToolSourcesForOS(runtime.GOOS)
}

func normalizeRequestedTools(requested []string, current video.ToolStatus, sources map[string]video.ToolSource) []string {
	var out []string
	seen := make(map[string]bool)

	addIfAvailable := func(name string) {
		name = strings.ToLower(strings.TrimSpace(name))
		if seen[name] {
			return
		}
		if _, ok := sources[name]; !ok {
			return
		}
		seen[name] = true
		out = append(out, name)
	}

	if len(requested) > 0 {
		for _, r := range requested {
			addIfAvailable(r)
		}
		return out
	}

	if !current.YtDlp.Installed {
		addIfAvailable("yt-dlp")
	}
	if !current.Ffmpeg.Installed {
		addIfAvailable("ffmpeg")
	}
	if !current.Deno.Installed {
		addIfAvailable("deno")
	}
	return out
}

func (m *Manager) runToolsInstallJob(
	ctx context.Context,
	jobID string,
	queue []string,
	toolsDir string,
	proxy string,
) {
	sources := m.effectiveToolSources()
	opts := m.toolDownloadOpts
	if strings.TrimSpace(opts.Proxy) == "" {
		opts.Proxy = proxy
	}

	publishJob := func(job video.ToolInstallJob) {
		m.mu.Lock()
		if m.toolJob.ID != jobID {
			m.mu.Unlock()
			return
		}
		m.toolJob = job
		custom := m.copyToolPathsLocked()
		m.mu.Unlock()

		st := video.LocateTools(toolsDir, custom)
		st.Job = job
		m.bus.Publish(Event{Type: EventToolsProgress, Data: st})
	}

	for _, toolName := range queue {
		if ctx.Err() != nil {
			m.resetCanceledToolJob(jobID)
			return
		}
		src, ok := sources[toolName]
		if !ok {
			continue
		}

		var (
			speedStart     = time.Now()
			speedStartByte int64
			lastSpeedBps   int64
		)

		err := video.InstallSingleTool(ctx, src, toolsDir, opts, func(stage string, done, total int64) {
			now := time.Now()
			if stage == "downloading" {
				if done < speedStartByte {
					speedStart = now
					speedStartByte = done
				}
				if elapsed := now.Sub(speedStart); elapsed >= 400*time.Millisecond && done > speedStartByte {
					lastSpeedBps = int64(float64(done-speedStartByte) / elapsed.Seconds())
					if elapsed >= 2*time.Second {
						speedStart = now
						speedStartByte = done
					}
				}
			} else {
				lastSpeedBps = 0
			}

			pct := 0
			if total > 0 && done >= 0 {
				pct = int((done * 100) / total)
				if pct > 100 {
					pct = 100
				}
			} else if stage == "extracting" {
				pct = 99
			}

			publishJob(video.ToolInstallJob{
				ID:         jobID,
				State:      stage,
				Tool:       toolName,
				Percent:    pct,
				BytesDone:  done,
				BytesTotal: total,
				SpeedBps:   lastSpeedBps,
			})
		})
		if err != nil {
			if errors.Is(err, context.Canceled) || ctx.Err() != nil {
				m.resetCanceledToolJob(jobID)
				return
			}
			publishJob(video.ToolInstallJob{
				ID:    jobID,
				State: "error",
				Tool:  toolName,
				Error: err.Error(),
			})
			return
		}
	}

	publishJob(video.ToolInstallJob{
		ID:      jobID,
		State:   "done",
		Percent: 100,
	})
}

func (m *Manager) resetCanceledToolJob(jobID string) {
	m.mu.Lock()
	if m.toolJob.ID != jobID {
		m.mu.Unlock()
		return
	}
	m.toolJob = video.ToolInstallJob{State: "idle"}
	m.toolJobCancel = nil
	custom := m.copyToolPathsLocked()
	m.mu.Unlock()

	st := video.LocateTools(m.resolvedToolsDir(), custom)
	st.Job = video.ToolInstallJob{State: "idle"}
	m.bus.Publish(Event{Type: EventToolsProgress, Data: st})
}

// CancelToolsInstall cancels an in-progress tool installation job and returns
// the updated tool status.
func (m *Manager) CancelToolsInstall() video.ToolStatus {
	m.mu.Lock()
	cancel := m.toolJobCancel
	m.toolJobCancel = nil
	if isJobRunning(m.toolJob.State) {
		m.toolJob = video.ToolInstallJob{State: "idle"}
	}
	custom := m.copyToolPathsLocked()
	m.mu.Unlock()

	if cancel != nil {
		cancel()
	}

	st := video.LocateTools(m.resolvedToolsDir(), custom)
	st.Job = video.ToolInstallJob{State: "idle"}
	m.bus.Publish(Event{Type: EventToolsProgress, Data: st})
	return st
}

// SetToolPath validates an existing yt-dlp or ffmpeg binary and stores its
// absolute path in the settings table.
func (m *Manager) SetToolPath(ctx context.Context, tool, rawPath string) (video.ToolStatus, error) {
	tool = strings.ToLower(strings.TrimSpace(tool))
	absPath, _, err := video.ValidateToolBinary(ctx, tool, rawPath)
	if err != nil {
		return m.ToolsStatus(), err
	}

	m.mu.Lock()
	m.toolPaths[tool] = absPath
	saved := m.copyToolPathsLocked()
	if m.toolJob.State == "error" && (m.toolJob.Tool == "" || m.toolJob.Tool == tool) {
		m.toolJob = video.ToolInstallJob{State: "idle"}
	}
	m.mu.Unlock()

	if err := m.store.SetSetting(toolPathsSettingKey, saved); err != nil {
		return m.ToolsStatus(), err
	}

	st := m.ToolsStatus()
	m.bus.Publish(Event{Type: EventToolsProgress, Data: st})
	return st, nil
}

// UpdateYtDlp runs `yt-dlp -U` and returns the command output plus updated
// tool status.
func (m *Manager) UpdateYtDlp(ctx context.Context) (string, video.ToolStatus, error) {
	out, st, err := video.UpdateYtDlp(ctx, m.resolvedToolsDir(), m.copyToolPaths())
	m.mu.Lock()
	st.Job = m.toolJob
	m.mu.Unlock()
	m.bus.Publish(Event{Type: EventToolsProgress, Data: st})
	return out, st, err
}

// RemoveTools cancels any active install, removes helper binaries from
// DataDir()/tools, clears custom tool paths, and broadcasts the new status.
func (m *Manager) RemoveTools() (video.ToolStatus, error) {
	m.CancelToolsInstall()
	if err := video.RemoveTools(m.resolvedToolsDir()); err != nil {
		return m.ToolsStatus(), err
	}

	m.mu.Lock()
	m.toolPaths = make(map[string]string)
	m.toolJob = video.ToolInstallJob{State: "idle"}
	m.mu.Unlock()
	_ = m.store.SetSetting(toolPathsSettingKey, map[string]string{})

	st := m.ToolsStatus()
	m.bus.Publish(Event{Type: EventToolsProgress, Data: st})
	return st, nil
}
