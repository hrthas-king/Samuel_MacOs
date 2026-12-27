//go:build darwin

package sentinel

import (
	"os"
	"os/exec"
	"path/filepath"
	"syscall"
)

func cliCandidates(tool, home string) []string {
	candidates := []string{"/opt/homebrew/bin/" + tool, "/usr/local/bin/" + tool, filepath.Join(home, ".local", "bin", tool)}
	switch tool {
	case "codex":
		candidates = append(candidates, "/Applications/Codex.app/Contents/Resources/codex", "/Applications/ChatGPT.app/Contents/Resources/codex-cli/CodexCLI.app/Contents/MacOS/codex")
	case "claude":
		candidates = append(candidates, filepath.Join(home, ".claude", "local", "claude"))
	case "agy":
		candidates = append(candidates, filepath.Join(home, ".gemini", "antigravity", "bin", "agy"))
	case "opencode":
		candidates = append(candidates, filepath.Join(home, ".opencode", "bin", "opencode"), filepath.Join(home, ".bun", "bin", "opencode"), "/Applications/OpenCode.app/Contents/MacOS/opencode")
	}
	return candidates
}

func cliBasePaths(path string) []string {
	return []string{filepath.Dir(path), "/opt/homebrew/bin", "/usr/local/bin", "/usr/bin", "/bin"}
}

func configureCLIProcess(cmd *exec.Cmd) {
	// CLI launchers may spawn a model worker. Cancel the complete process group.
	cmd.SysProcAttr = &syscall.SysProcAttr{Setpgid: true}
	cmd.Cancel = func() error {
		err := syscall.Kill(-cmd.Process.Pid, syscall.SIGKILL)
		if err == syscall.ESRCH {
			return os.ErrProcessDone
		}
		return err
	}
}
