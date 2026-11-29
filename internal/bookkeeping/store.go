package bookkeeping

import (
	"encoding/json"
	"errors"
	"fmt"
	"os"
	"path/filepath"
	"time"

	"github.com/hrthas-king/Samuel/internal/config"
	"github.com/hrthas-king/Samuel/internal/localfile"
)

// Path returns bookkeeping.json adjacent to config.Path(), honoring SAMUEL_CONFIG and PULSEBAR_CONFIG.
func Path() string { return filepath.Join(filepath.Dir(config.Path()), "bookkeeping.json") }

// Store manages atomic, serialized persistence for bookkeeping.json.
type Store struct{ Path string }

func (s Store) Read(zone string) (Book, error) {
	data, err := os.ReadFile(s.Path)
	if errors.Is(err, os.ErrNotExist) {
		return New(zone)
	}
	if err != nil {
		return Book{}, err
	}
	var b Book
	if err = json.Unmarshal(data, &b); err == nil {
		err = b.Validate()
	}
	if err != nil {
		return Book{}, fmt.Errorf("无法读取记账文件，已保留原件 / Ledger preserved (%s): %w", s.Path, err)
	}
	b.ensureDefaultCategories()
	return b, nil
}

// Change validates an expected-revision mutation under an exclusive lock and atomically persists it.
// Opening a new ledger for reading creates no files; Change creates bookkeeping.json on first save.
func (s Store) Change(action, zone string, m Mutation, now time.Time) (Book, error) {
	dir := filepath.Dir(s.Path)
	if err := os.MkdirAll(dir, 0700); err != nil {
		return Book{}, err
	}
	unlock, err := lockDirectory(dir)
	if err != nil {
		return Book{}, err
	}
	defer unlock()

	b, err := s.Read(zone)
	if err != nil {
		return Book{}, err
	}
	if action == "add" {
		for _, e := range b.Entries {
			if e.ID == m.ID && m.matches(e) && m.matchesOpening(b.Opening) {
				return b, nil
			}
		}
	}
	if m.Expected == nil || *m.Expected != b.Revision {
		return Book{}, errors.New("账本已更新，请刷新后重试 / Ledger changed, refresh before saving")
	}
	if err = b.apply(action, m, now); err != nil {
		return Book{}, err
	}
	if err = b.Validate(); err != nil {
		return Book{}, err
	}
	b.Revision++
	data, err := json.MarshalIndent(b, "", "  ")
	if err != nil {
		return Book{}, err
	}
	err = localfile.Write(s.Path, "bookkeeping-*.tmp", append(data, '\n'), 0700, 0600)
	return b, err
}
