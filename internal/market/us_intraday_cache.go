package market

import (
	"encoding/json"
	"io"
	"os"
	"sync"
	"time"

	"github.com/hrthas-king/Samuel/internal/localfile"
	"github.com/hrthas-king/Samuel/internal/watchlist"
)

const maxUSCharts = 16

type usChart struct {
	history     IntradayHistory
	full, yahoo []IntradayPoint
	backupTime  int64
	used        time.Time
}

type usIntradayCache struct {
	mu     sync.Mutex
	window IntradayWindow
	charts map[string]*usChart
	path   string
	dirty  bool
}

func (c *usIntradayCache) history(symbol string, w IntradayWindow, now time.Time) *usChart {
	if c.window != w {
		c.window, c.charts = w, make(map[string]*usChart)
		c.dirty = true
	}
	if existing := c.charts[symbol]; existing != nil {
		existing.used = now
		return existing
	}
	if len(c.charts) >= maxUSCharts {
		var oldest string
		for name, item := range c.charts {
			if oldest == "" || item.used.Before(c.charts[oldest].used) {
				oldest = name
			}
		}
		delete(c.charts, oldest)
	}
	entry := &usChart{history: IntradayHistory{symbol: symbol, window: w}, used: now}
	c.charts[symbol] = entry
	return entry
}

type usChartSnapshot struct {
	Window IntradayWindow
	Prices map[string][]IntradayPoint
}

// UseUSCache opts the quote client into a single session of local price
// history. No portfolio information, credentials or account IDs are stored.
func (c *IntradayClient) UseUSCache(path string, now time.Time) {
	cache := &c.us
	cache.mu.Lock()
	defer cache.mu.Unlock()
	cache.path = path
	f, err := os.Open(path)
	if err != nil {
		return
	}
	defer f.Close()
	var saved usChartSnapshot
	if json.NewDecoder(io.LimitReader(f, 4<<20)).Decode(&saved) != nil ||
		saved.Window != usIntradayWindow(now) || len(saved.Prices) > maxUSCharts {
		return
	}
	for symbol, points := range saved.Prices {
		if !watchlist.IsUSSymbol(symbol) || len(points) > 4096 {
			continue
		}
		chart := cache.history(symbol, saved.Window, now)
		for _, p := range points {
			if saved.Window.Contains(p.Time) && p.Time <= now.Unix() && positiveFinite(p.Price) {
				chart.history.bars = append(chart.history.bars, p)
			}
		}
		chart.history.bars = sortedIntraday(chart.history.bars)
	}
	cache.dirty = false
}

func (c *IntradayClient) SaveUSCache() {
	cache := &c.us
	cache.mu.Lock()
	defer cache.mu.Unlock()
	if !cache.dirty || cache.path == "" {
		return
	}
	saved := usChartSnapshot{cache.window, make(map[string][]IntradayPoint)}
	for symbol, entry := range cache.charts {
		if points := entry.history.usPoints(); len(points) > 0 {
			saved.Prices[symbol] = points
		}
	}
	if data, err := json.Marshal(saved); err == nil && localfile.Write(cache.path, ".intraday-*", data, 0700, 0600) == nil {
		cache.dirty = false
	}
}
