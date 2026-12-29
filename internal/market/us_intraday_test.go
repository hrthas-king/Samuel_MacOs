package market

import (
	"context"
	"path/filepath"
	"slices"
	"testing"
	"time"
)

func usTick(symbol string, at time.Time, price float64) View {
	return View{Symbol: symbol, Healthy: true, Quote: &Quote{
		Symbol: symbol, Currency: "USD", QuoteType: "EQUITY", State: StateOvernight,
		UpdateMode: "yahoo_overnight", QuoteSource: "Yahoo Finance (BOATS Real Time Price)",
		Price: price, TradeTime: at.Unix(),
	}}
}

func TestUSCardOvernightHistory(t *testing.T) {
	now := time.Date(2026, 12, 29, 16, 49, 0, 0, chinaMarketZone)
	w := BeijingIntradayWindow(now)
	query := IntradayQuery{symbol: "NVDA", IntradayWindow: w}
	raw := []byte(`{"symbol":"NVDA","interval":"5minute","bounds":"24_5","span":"day","historicals":[
		{"begins_at":"2026-12-29T01:55:00Z","open_price":"1","close_price":"2","session":"overnight","interpolated":false},
		{"begins_at":"2026-12-29T02:05:00Z","open_price":"142.17","close_price":"142.25","session":"overnight","interpolated":false},
		{"begins_at":"2026-12-29T02:00:00Z","open_price":"142.06","close_price":"142.17","session":"overnight","interpolated":false},
		{"begins_at":"2026-12-29T02:10:00Z","open_price":"1","close_price":"1","session":"overnight","interpolated":true},
		{"begins_at":"2026-12-29T02:15:00Z","open_price":"NaN","close_price":"-1","session":"overnight","interpolated":false},
		{"begins_at":"2026-12-29T08:45:00Z","open_price":"142.82","close_price":"142.79","session":"overnight","interpolated":false},
		{"begins_at":"2026-12-29T09:00:00Z","open_price":"2","close_price":"3","session":"pre","interpolated":false}
	]}`)
	got := parseRobinhoodIntraday(query, raw, now)
	want := []IntradayPoint{{w.Start, 142.06}, {w.Start + 300, 142.17}, {w.Start + 600, 142.25}}
	if !slices.Equal(got, want) {
		t.Errorf("unexpected overnight points %+v", got)
	}
	query.symbol = "AMD"
	if len(parseRobinhoodIntraday(query, raw, now)) > 0 {
		t.Error("different symbol leaked into chart")
	}
	if got := robinhoodIntradayPath("BRK-B"); got != "/marketdata/historicals/BRK.B/?interval=5minute&span=day&bounds=24_5" {
		t.Fatalf("unexpected Robinhood query %q", got)
	}
}

func TestUSCardLiveFallbackRejectsOldClose(t *testing.T) {
	now := time.Date(2026, 12, 29, 17, 10, 40, 0, chinaMarketZone)
	query := IntradayQuery{symbol: "NVDA", IntradayWindow: usIntradayWindow(now), robinhood: robinhoodTrade, retryAfter: 5 * time.Second}
	raw := []byte(`{"symbol":"NVDA","state":"active","last_trade_price":"141.87","venue_last_trade_time":"2026-12-28T20:59:59Z",
		"last_non_reg_trade_price":"142.46","venue_last_non_reg_trade_time":"2026-12-29T09:10:34.300406257Z","updated_at":"2026-12-29T09:10:39Z"}`)
	tick := parseRobinhoodTrade(query, raw, now)
	if !slices.Equal(tick, []IntradayPoint{{now.Unix() - 6, 142.46}}) {
		t.Fatalf("must use the premarket trade time, not a poll time: %+v", tick)
	}
	for _, at := range []time.Time{now.Add(-10 * time.Second), now.Add(5 * time.Minute), now.Add(6 * time.Hour)} {
		if points := parseRobinhoodTrade(query, raw, at); len(points) != 0 {
			t.Fatalf("stale, wrong session or future trade accepted at %v: %+v", at, points)
		}
	}
	client := &IntradayClient{entries: map[IntradayQuery]intradayEntry{query: {tick, time.Now().Add(time.Minute)}}}
	stale := usTick("NVDA", now.Add(-12*time.Hour), 141.85)
	stale.Quote.State = StateClosed
	var h IntradayHistory
	got := h.Read(stale, now, client)
	if !got.BackupTrade || !slices.Equal(got.Points, tick) {
		t.Fatalf("missing fallback trade: %+v", got)
	}
	primary := usTick("NVDA", now, 142.50)
	primary.Quote.State = StatePreMarket
	if got = h.Read(primary, now, client); got.BackupTrade || len(got.Points) != 2 || got.Points[1].Price != 142.50 {
		t.Fatalf("live primary did not recover: %+v", got)
	}
}

func TestUSCardPreloadReopenAndPartialRefresh(t *testing.T) {
	now := time.Date(2026, 12, 29, 16, 49, 0, 0, chinaMarketZone)
	w := BeijingIntradayWindow(now)
	view := usTick("NVDA", now, 142.79)
	ready := make(chan struct{}, 4)
	client := &IntradayClient{ctx: context.Background(), notify: func() { ready <- struct{}{} },
		fetch: func(_ context.Context, q IntradayQuery) []IntradayPoint {
			if q.robinhood == robinhoodHistory && q.symbol == "NVDA" {
				return []IntradayPoint{{w.Start, 142.06}, {w.Start + 300, 142.17}}
			}
			return nil // Yahoo unavailable
		},
	}
	path := filepath.Join(t.TempDir(), "intraday.json")
	client.UseUSCache(path, now)
	client.ObserveUS([]View{view}, now)
	select {
	case <-ready:
	case <-time.After(time.Second):
		t.Fatal("no background history request before opening card")
	}
	want := []IntradayPoint{{w.Start, 142.06}, {w.Start + 300, 142.17}, {now.Unix(), 142.79}}
	check := func(c *IntradayClient, v View, at time.Time, expected []IntradayPoint) {
		t.Helper()
		var card IntradayHistory
		got := card.Read(v, at, c)
		if !slices.Equal(got.Points, expected) || len(got.Breaks) > 0 || !got.Partial {
			t.Fatalf("history lost, segmented, or not marked partial: %+v", got)
		}
	}
	check(client, view, now, want)
	later := now.Add(25 * time.Minute)
	live := usTick("NVDA", later, 143.21)
	live.Quote.State, live.Quote.UpdateMode = StatePreMarket, "yahoo_pre"
	client.ObserveUS([]View{live}, later)
	want = append(want, IntradayPoint{later.Unix(), 143.21})
	check(client, View{Symbol: "NVDA"}, later, want)
	// A truncated refresh must merge, not erase the earlier overnight history.
	client.mu.Lock()
	for k := range client.entries {
		if k.robinhood == robinhoodHistory {
			client.entries[k] = intradayEntry{[]IntradayPoint{{later.Unix(), 142.01}}, time.Now().Add(time.Hour)}
		}
	}
	client.mu.Unlock()
	check(client, live, later, want)
	client.SaveUSCache()
	offline, cancel := context.WithCancel(context.Background())
	cancel()
	restart := &IntradayClient{ctx: offline}
	restart.UseUSCache(path, later)
	check(restart, View{Symbol: "NVDA"}, later, want)
	var other IntradayHistory
	if len(other.Read(View{Symbol: "AMD"}, later, restart).Points) != 0 ||
		len(other.Read(view, later.AddDate(0, 0, 1), restart).Points) != 0 {
		t.Fatal("cache crossed symbols or sessions")
	}
}

func TestUSCardKeepsContinuousTicks(t *testing.T) {
	first := time.Date(2026, 12, 29, 10, 0, 0, 0, chinaMarketZone)
	last := first.Add(6*time.Hour + 49*time.Minute)
	var h IntradayHistory
	h.Read(usTick("NVDA", first, 142.17), first, nil)
	got := h.Read(usTick("NVDA", last, 142.79), last, nil)
	want := []IntradayPoint{{first.Unix(), 142.17}, {last.Unix(), 142.79}}
	if !slices.Equal(got.Points, want) || len(got.Breaks) != 0 {
		t.Fatalf("expected one continuous path between real trades, got %+v", got)
	}
}

func TestUSCardCompleteDayAndLiveTail(t *testing.T) {
	now := time.Date(2026, 12, 29, 19, 59, 30, 0, newYorkZone)
	w := usIntradayWindow(now)
	rh := IntradayQuery{symbol: "QQQ", IntradayWindow: w, robinhood: robinhoodHistory, retryAfter: 2 * time.Minute}
	yahoo := IntradayQuery{symbol: "QQQ", IntradayWindow: w}
	var bars []IntradayPoint
	for at := w.Start; at <= now.Unix(); at += 300 {
		bars = append(bars, IntradayPoint{at, 675})
	}
	closes := alignYahooChartBars(yahoo, []IntradayPoint{{w.End - 240, 678}, {w.End - 120, 677}}, now)
	if !slices.Equal(closes, []IntradayPoint{{w.End - 120, 678}}) {
		t.Fatalf("wrong time or unfinished Yahoo bar: %+v", closes)
	}
	expires := time.Now().Add(time.Hour)
	client := &IntradayClient{entries: map[IntradayQuery]intradayEntry{rh: {bars, expires}, yahoo: {closes, expires}}}
	view := usTick("QQQ", now, 679.35)
	view.Quote.QuoteType, view.Quote.State, view.Quote.UpdateMode = "ETF", StatePostMarket, "yahoo_post"
	var card IntradayHistory
	got := card.Read(view, now, client)
	if !got.USSession || got.Partial || len(got.Breaks) != 0 || len(got.Points) != 278 ||
		got.Points[0].Time != w.Start || got.Points[len(got.Points)-1] != (IntradayPoint{now.Unix(), 679.35}) {
		t.Fatalf("23h timeline incomplete: count=%d partial=%t breaks=%v", len(got.Points), got.Partial, got.Breaks)
	}
	for i := 1; i < len(got.Points); i++ {
		if gap := got.Points[i].Time - got.Points[i-1].Time; gap <= 0 || gap > 300 {
			t.Fatalf("unexpected gap %d", gap)
		}
	}
}

func TestUSCardWindowFollowsNewYork(t *testing.T) {
	for _, tc := range []struct{ at, open string }{
		{"2026-12-29 16:49", "2026-12-29 10:00"},
		{"2026-12-30 09:59", "2026-12-29 10:00"},
		{"2026-12-30 10:00", "2026-12-30 10:00"},
		{"2026-07-14 09:05", "2026-07-14 09:00"},
		{"2026-07-15 08:35", "2026-07-14 09:00"},
		{"2026-07-19 23:00", "2026-07-17 09:00"},
		{"2026-03-09 08:30", "2026-03-06 10:00"},
		{"2026-03-09 09:00", "2026-03-09 09:00"},
	} {
		const layout = "2006-01-02 15:04"
		at, _ := time.ParseInLocation(layout, tc.at, chinaMarketZone)
		var h IntradayHistory
		w := h.Read(View{Symbol: "NVDA"}, at, nil).Window
		if got := BeijingTime(w.Start).Format(layout); got != tc.open || w.End-w.Start != 23*3600 {
			t.Errorf("window at %s starts at %s, want %s for 23h", tc.at, got, tc.open)
		}
		if other := h.Read(View{Symbol: "^NDX"}, at, nil).Window; other != BeijingIntradayWindow(at) {
			t.Fatal("US cash indices must not inherit the stock session")
		}
	}
}
