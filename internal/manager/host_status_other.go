//go:build !windows && !linux

package manager

func inspectNativeHostStatus() HostStatusResponse {
	browsers := []string{"chrome", "edge", "brave", "firefox", "opera", "vivaldi"}
	statuses := make([]HostBrowserStatus, 0, len(browsers))
	for _, b := range browsers {
		statuses = append(statuses, HostBrowserStatus{
			Browser:    b,
			Registered: false,
		})
	}
	return HostStatusResponse{
		OK:       false,
		Browsers: statuses,
	}
}
