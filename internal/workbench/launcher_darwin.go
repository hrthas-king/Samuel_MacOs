//go:build darwin

package workbench

import "os/exec"

func LaunchWindow(authURL string, _, _ int) error {
	return exec.Command("/usr/bin/open", authURL).Start()
}

func RevealInFileManager(path string) error {
	if path == "" {
		return nil
	}
	return exec.Command("/usr/bin/open", "-R", path).Start()
}
