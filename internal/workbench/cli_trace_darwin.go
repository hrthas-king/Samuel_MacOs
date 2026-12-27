//go:build darwin

package workbench

import (
	"os"
	"os/exec"
	"path/filepath"
)

func (t *cliTrace) writeViewerScript(_ string) error {
	t.cmdPath = filepath.Join(t.dir, "Samuel CLI.command")
	script := `#!/bin/sh
cd "$(/usr/bin/dirname "$0")" || exit 1
exec 3<progress.log
if IFS= read -r title <&3; then
    printf '\033]0;%s\007%s\n' "$title" "$title"
fi
while :; do
    if IFS= read -r line <&3; then
        printf '%s\n' "$line"
    elif [ -f finished ] || [ ! -f progress.log ]; then
        while IFS= read -r line <&3; do printf '%s\n' "$line"; done
        exit 0
    else
        /bin/sleep 0.2
    fi
done
`
	return os.WriteFile(t.cmdPath, []byte(script), 0700)
}

func (t *cliTrace) openTerminal() error {
	if t == nil || t.cmdPath == "" {
		return nil
	}
	return exec.Command("/usr/bin/open", "-a", "Terminal", t.cmdPath).Start()
}
