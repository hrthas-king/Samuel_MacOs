package main

import (
	"encoding/json"
	"errors"
	"fmt"
	"path/filepath"
	"strings"
	"time"

	"github.com/hrthas-king/Samuel/internal/bookkeeping"
	"github.com/hrthas-king/Samuel/internal/portfolio"
	"github.com/hrthas-king/Samuel/internal/xlsx"
)

type bookReply struct {
	ReqID             string                `json:"reqId"`
	OK                bool                  `json:"ok"`
	Error             string                `json:"error,omitempty"`
	View              *bookkeeping.Snapshot `json:"view,omitempty"`
	Token             string                `json:"token,omitempty"`
	investmentChanged bool
}
type bookEnvelope struct {
	Reply bookReply `json:"bookkeepingReply"`
}
type bookRequest struct {
	bookkeeping.Mutation
	Query  bookkeeping.Query `json:"query"`
	Scope  string            `json:"scope"`
	Period string            `json:"period"`
	Token  string            `json:"token"`
	Path   string            `json:"path"`
}
type pinnedBook struct {
	book          bookkeeping.Book
	scope, period string
	at            time.Time
}

// A serial worker owns bookkeeping operations. Only the main loop writes to stdout.
type bookWorker struct {
	input  chan command
	output chan bookEnvelope
	store  bookkeeping.Store
	pins   map[string]pinnedBook
}

func newBookWorker(svc *portfolio.Service) *bookWorker {
	w := &bookWorker{
		input: make(chan command, 32), output: make(chan bookEnvelope, 32),
		store: bookkeeping.Store{Path: bookkeeping.Path(), Portfolio: svc}, pins: map[string]pinnedBook{},
	}
	go func() {
		for cmd := range w.input {
			rep, err := w.handle(cmd)
			rep.ReqID = cmd.ReqID
			rep.OK = err == nil
			if err != nil {
				rep.Error = err.Error()
			}
			w.output <- bookEnvelope{rep}
		}
	}()
	return w
}
func (w *bookWorker) handle(cmd command) (bookReply, error) {
	var r bookRequest
	var rep bookReply
	if err := json.Unmarshal(cmd.Payload, &r); err != nil {
		return rep, err
	}
	now := time.Now()
	action := strings.TrimPrefix(cmd.Action, "bookkeeping_")
	switch action {
	case "discard_export":
		delete(w.pins, r.Token)
		return rep, nil
	case "write_export":
		p, ok := w.pins[r.Token]
		if !ok {
			return rep, errors.New("导出快照已失效 / Export snapshot expired")
		}
		defer delete(w.pins, r.Token)
		if !filepath.IsAbs(r.Path) || !strings.EqualFold(filepath.Ext(r.Path), ".xlsx") {
			return rep, errors.New("请选择 .xlsx 文件 / Choose an .xlsx file")
		}
		sheets, err := p.book.Workbook(p.scope, p.period, p.at)
		if err != nil {
			return rep, err
		}
		return rep, xlsx.Save(sheets, r.Path)
	}
	var b bookkeeping.Book
	var err error
	switch action {
	case "query", "pin_export":
		b, err = w.store.Read(r.Query.Zone)
	default:
		b, err = w.store.Change(action, r.Query.Zone, r.Mutation, now)
	}
	if err != nil {
		return rep, err
	}
	if action == "pin_export" {
		portfolioChanged := r.ExpectedPortfolio != nil && (b.PortfolioRevision == nil || *b.PortfolioRevision != *r.ExpectedPortfolio)
		if r.Expected == nil || *r.Expected != b.Revision || portfolioChanged {
			return rep, errors.New("导出前请刷新账本 / Refresh before export")
		}
		if len(w.pins) >= 8 || cmd.ReqID == "" {
			return rep, fmt.Errorf("已有导出正在进行 / Too many open exports")
		}
		w.pins[cmd.ReqID] = pinnedBook{b, r.Scope, r.Period, now}
		rep.Token = cmd.ReqID
		return rep, nil
	}
	view, err := b.Snapshot(r.Query, now)
	if err != nil {
		return rep, err
	}
	rep.View = &view
	rep.investmentChanged = action != "query" && r.ExpectedPortfolio != nil &&
		b.PortfolioRevision != nil && *r.ExpectedPortfolio != *b.PortfolioRevision
	return rep, nil
}
