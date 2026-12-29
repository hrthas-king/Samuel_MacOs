package market

import (
	"encoding/json"
	"net/url"
	"slices"
	"strconv"
	"strings"
	"time"

	"github.com/hrthas-king/Samuel/internal/watchlist"
)

// The session opens at 21:00 New York time, Sunday through Thursday.
// During the daily pause and over the weekend keep the last trading window.
func usIntradayWindow(now time.Time) IntradayWindow {
	local := now.In(newYorkZone)
	start := time.Date(local.Year(), local.Month(), local.Day(), 21, 0, 0, 0, newYorkZone)
	for start.After(now) || start.Weekday() == time.Friday || start.Weekday() == time.Saturday {
		start = start.AddDate(0, 0, -1)
	}
	return IntradayWindow{start.Unix(), start.Add(23 * time.Hour).Unix()}
}

type robinhoodQuery uint8

const (
	robinhoodHistory robinhoodQuery = iota + 1
	robinhoodTrade
)

func robinhoodSymbol(symbol string) string {
	return url.PathEscape(strings.ReplaceAll(symbol, "-", "."))
}

func robinhoodIntradayPath(symbol string) string {
	// 24_7 can return interpolated prices for the entire overnight session.
	return "/marketdata/historicals/" + robinhoodSymbol(symbol) + "/?interval=5minute&span=day&bounds=24_5"
}

// Only trade prices paired with their venue timestamps can extend the line.
// Quotes, bid/ask times and the response update time are not trades.
func parseRobinhoodTrade(q IntradayQuery, body []byte, now time.Time) []IntradayPoint {
	var trade struct {
		Symbol, State string
		Halted        bool   `json:"trading_halted"`
		Price         string `json:"last_trade_price"`
		Time          string `json:"venue_last_trade_time"`
		ExtendedPrice string `json:"last_non_reg_trade_price"`
		ExtendedTime  string `json:"venue_last_non_reg_trade_time"`
	}
	if json.Unmarshal(body, &trade) != nil || strings.ReplaceAll(trade.Symbol, ".", "-") != q.symbol ||
		trade.Halted || trade.State != "active" || !q.Contains(now.Unix()) {
		return nil
	}
	session := yahooUSWindow(now, "", 0)
	value, stamp := trade.Price, trade.Time
	if session.state != StateRegular {
		value, stamp = trade.ExtendedPrice, trade.ExtendedTime
	}
	at, err := time.Parse(time.RFC3339Nano, stamp)
	if err != nil || at.After(now) || now.Sub(at) > 90*time.Second || !session.contains(at.Unix(), now) || !q.Contains(at.Unix()) {
		return nil
	}
	price, err := strconv.ParseFloat(value, 64)
	if err != nil || !positiveFinite(price) {
		return nil
	}
	return []IntradayPoint{{at.Unix(), price}}
}

// Yahoo labels closes by bar start. Align completed US chart bars with the
// 5-minute closes, leaving the portfolio's separate boundary lookup unchanged.
func alignYahooChartBars(q IntradayQuery, points []IntradayPoint, now time.Time) []IntradayPoint {
	if !watchlist.IsUSSymbol(q.symbol) || q.End-q.Start != 23*3600 {
		return points
	}
	out := points[:0]
	for _, p := range points {
		p.Time += int64(yahooIntradayBar / time.Second)
		if q.includes(p.Time, now.Unix()) {
			out = append(out, p)
		}
	}
	return out
}

func parseRobinhoodIntraday(q IntradayQuery, body []byte, now time.Time) []IntradayPoint {
	var result struct {
		Symbol, Interval, Bounds, Span string
		Historicals                    []struct {
			BeginsAt     string `json:"begins_at"`
			Open         string `json:"open_price"`
			Close        string `json:"close_price"`
			Interpolated *bool  `json:"interpolated"`
		}
	}
	if json.Unmarshal(body, &result) != nil || strings.ReplaceAll(result.Symbol, ".", "-") != q.symbol ||
		result.Interval != "5minute" || result.Bounds != "24_5" || result.Span != "day" {
		return nil
	}
	points := make([]IntradayPoint, 0, len(result.Historicals)+1)
	for _, bar := range result.Historicals {
		if bar.Interpolated == nil || *bar.Interpolated {
			continue
		}
		at, err := time.Parse(time.RFC3339, bar.BeginsAt)
		if err != nil || !q.includes(at.Unix(), now.Unix()) {
			continue
		}
		// The first bar's opening price belongs at the left edge. A bar's
		// closing price is only known at the end of its five minutes.
		if at.Unix() == q.Start {
			if open, err := strconv.ParseFloat(bar.Open, 64); err == nil && positiveFinite(open) {
				points = append(points, IntradayPoint{q.Start, open})
			}
		}
		end := at.Add(5 * time.Minute).Unix()
		if closePrice, err := strconv.ParseFloat(bar.Close, 64); err == nil && positiveFinite(closePrice) && q.includes(end, now.Unix()) {
			points = append(points, IntradayPoint{end, closePrice})
		}
	}
	return sortedIntraday(points)
}

// ObserveUS warms only the currently displayed US symbols. It shares requests
// and real trade samples with open cards, independently of quote availability.
func (c *IntradayClient) ObserveUS(views []View, now time.Time) {
	for _, view := range views {
		if watchlist.IsUSSymbol(view.Symbol) {
			var h IntradayHistory
			h.readUS(view, now, c, true)
		}
	}
}

func (h *IntradayHistory) readUS(view View, now time.Time, client *IntradayClient, warm bool) IntradaySeries {
	w := usIntradayWindow(now)
	out := IntradaySeries{Window: w, USSession: true, Breaks: []int{}}
	var backupTime int64
	if client != nil {
		cache := &client.us
		cache.mu.Lock()
		defer cache.mu.Unlock()
		entry := cache.history(view.Symbol, w, now)
		h = &entry.history
		// Independent requests allow either source to paint the card without
		// waiting for the other one (in particular a rate-limited Yahoo).
		query := IntradayQuery{symbol: view.Symbol, IntradayWindow: w, robinhood: robinhoodHistory, retryAfter: 2 * time.Minute}
		full, loading := client.Request(query)
		out.Loading = loading
		if mergeUSHistory(h, &entry.full, full) {
			cache.dirty = true
		}
		if !warm {
			yahoo, fetching := client.Request(IntradayQuery{symbol: view.Symbol, IntradayWindow: w})
			out.Loading = out.Loading || fetching
			if mergeUSHistory(h, &entry.yahoo, yahoo) {
				cache.dirty = true
			}
		}
		if h.observe(view, now) {
			cache.dirty = true
		}
		// Keep this fallback local to the visible chart. It must never change
		// the portfolio valuation, daily return baseline or the headline quote.
		q := view.Quote
		if !warm && w.Contains(now.Unix()) && (q == nil || !view.Healthy || q.State == StateClosed ||
			q.Reference || q.TradeTime < now.Unix()-30 || q.TradeTime > now.Unix()) {
			query.robinhood, query.retryAfter = robinhoodTrade, 5*time.Second
			if trade, _ := client.Request(query); len(trade) == 1 && h.observePoint(trade[0]) {
				entry.backupTime = trade[0].Time
				cache.dirty = true
			}
		}
		backupTime = entry.backupTime
	} else {
		if h.symbol != view.Symbol || h.window != w {
			*h = IntradayHistory{symbol: view.Symbol, window: w}
		}
		h.observe(view, now)
	}
	if warm {
		return out
	}
	out.Points = h.usPoints()
	out.Sampled = len(h.samples) > 0
	out.BackupTrade = backupTime != 0 && len(out.Points) > 0 && out.Points[len(out.Points)-1].Time == backupTime
	// A missing interval is one visual connection between two observed
	// prices. No synthetic data points enter the chart or the tooltip.
	last := w.Start
	for _, p := range out.Points {
		if p.Time-last > IntradayGapSeconds {
			out.Partial = true
		}
		last = p.Time
	}
	out.Partial = out.Partial || min(w.End, now.Unix())-last > IntradayGapSeconds
	return out
}

func (h *IntradayHistory) usPoints() []IntradayPoint {
	// A trade wins over a bar at the same timestamp. Keep exported frames
	// immutable even when the next tick replaces a sample in the same minute.
	if len(h.bars) == 0 && len(h.samples) > 0 {
		return slices.Clone(h.samples)
	}
	points, _ := mergeIntraday(h.samples, h.bars)
	return points
}

// Request returns immutable slices. Only merge each response once, retaining
// the rest of the session when a provider returns a shorter history.
func mergeUSHistory(h *IntradayHistory, previous *[]IntradayPoint, bars []IntradayPoint) bool {
	if len(bars) == 0 || (len(*previous) > 0 && &(*previous)[0] == &bars[0]) {
		return false
	}
	*previous = bars
	merged, _ := mergeIntraday(bars, h.bars)
	if slices.Equal(h.bars, merged) {
		return false
	}
	h.bars = merged
	return true
}
