//go:build windows

package workbench

import (
	"fmt"
	"os"
	"os/exec"
	"path/filepath"
	"syscall"

	"github.com/hrthas-king/Samuel/internal/config"
)

// LaunchWindow opens the requested Samuel Finance workbench view in a clean
// isolated Microsoft Edge / Chrome desktop app window (falling back to the
// default browser if neither is installed).
func LaunchWindow(authURL string, width, height int) error {
	if width <= 0 {
		width = 1240
	}
	if height <= 0 {
		height = 800
	}
	profileDir := filepath.Join(filepath.Dir(config.Path()), "WorkbenchProfile")
	_ = os.MkdirAll(profileDir, 0700)
	if browser := findChromiumAppBrowser(); browser != "" {
		cmd := exec.Command(
			browser,
			"--app="+authURL,
			"--user-data-dir="+profileDir,
			fmt.Sprintf("--window-size=%d,%d", width, height),
			"--no-first-run",
			"--no-default-browser-check",
			"--disable-features=msEdgeSidebarV2",
		)
		cmd.SysProcAttr = &syscall.SysProcAttr{HideWindow: true}
		if err := cmd.Start(); err == nil {
			return nil
		}
	}
	cmd := exec.Command("rundll32.exe", "url.dll,FileProtocolHandler", authURL)
	cmd.SysProcAttr = &syscall.SysProcAttr{HideWindow: true}
	return cmd.Start()
}

func findChromiumAppBrowser() string {
	pf := os.Getenv("ProgramFiles")
	pf86 := os.Getenv("ProgramFiles(x86)")
	local := os.Getenv("LOCALAPPDATA")
	candidates := []string{
		filepath.Join(pf86, "Microsoft", "Edge", "Application", "msedge.exe"),
		filepath.Join(pf, "Microsoft", "Edge", "Application", "msedge.exe"),
		filepath.Join(local, "Microsoft", "Edge", "Application", "msedge.exe"),
		filepath.Join(pf, "Google", "Chrome", "Application", "chrome.exe"),
		filepath.Join(pf86, "Google", "Chrome", "Application", "chrome.exe"),
		filepath.Join(local, "Google", "Chrome", "Application", "chrome.exe"),
	}
	for _, c := range candidates {
		if c == "" {
			continue
		}
		if info, err := os.Stat(c); err == nil && !info.IsDir() {
			return c
		}
	}
	for _, name := range []string{"msedge.exe", "chrome.exe"} {
		if p, err := exec.LookPath(name); err == nil {
			return p
		}
	}
	return ""
}

// RevealInFileManager selects the exported file in Windows Explorer.
func RevealInFileManager(path string) error {
	if path == "" {
		return nil
	}
	cmd := exec.Command("explorer.exe", "/select,"+filepath.Clean(path))
	return cmd.Start()
}
