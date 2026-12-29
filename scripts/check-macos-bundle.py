"""Run both packaged binaries and exercise their JSON command interface."""

from copy import deepcopy
from datetime import datetime, timedelta, timezone
import json
import os
from pathlib import Path
import plistlib
import subprocess
import sys
from tempfile import TemporaryDirectory


bundle = Path(sys.argv[1]).resolve()
version = sys.argv[2]
info = plistlib.loads((bundle / "Contents/Info.plist").read_bytes())
assert info["CFBundleName"] == info["CFBundleDisplayName"] == "Samuel Finance", info
assert info["CFBundleIdentifier"] == "io.github.hrthas-king.Samuel", info
assert info["CFBundleShortVersionString"] == version, info
helper = bundle / "Contents/Helpers/SamuelData"
app = bundle / "Contents/MacOS/Samuel"
for binary in (app, helper):
    architectures = subprocess.check_output(["lipo", "-archs", binary], text=True).split()
    assert set(architectures) == {"arm64", "x86_64"}, (binary, architectures)
    result = subprocess.run([binary, "--version"], check=True, capture_output=True, text=True)
    name = "Samuel Finance" if binary == app else "SamuelData"
    assert result.stdout.strip() == f"{name} {version}", result.stdout

with TemporaryDirectory() as tmp:
    root = Path(__file__).resolve().parents[1]
    geometry = Path(tmp) / "ChartWindowTests"
    subprocess.run([
        "xcrun", "swiftc", "-parse-as-library", root / "macos/ChartWindow.swift",
        root / "tests/macos/ChartWindowTests.swift", "-o", geometry,
    ], check=True)
    subprocess.run([geometry], check=True)
    sdk = subprocess.check_output(["xcrun", "--sdk", "macosx", "--show-sdk-path"], text=True).strip()
    book_charts = Path(tmp) / "BookkeepingChartTests"
    subprocess.run([
        "xcrun", "swiftc", "-swift-version", "5", "-parse-as-library", "-sdk", sdk,
        root / "macos/ChartDrawing.swift",
        root / "tests/macos/BookkeepingChartTests.swift", "-o", book_charts,
    ], check=True)
    subprocess.run([book_charts], check=True)
    perf_charts = Path(tmp) / "PortfolioPerformanceChartTests"
    subprocess.run([
        "xcrun", "swiftc", "-swift-version", "5", "-parse-as-library", "-sdk", sdk,
        root / "macos/ChartDrawing.swift", root / "macos/PortfolioPerformanceModel.swift",
        root / "tests/macos/PortfolioPerformanceChartTests.swift", "-o", perf_charts,
    ], check=True)
    subprocess.run([perf_charts], check=True)
    config = Path(tmp) / "config.json"
    commands = [
        {"action": "language", "value": "en"},
        {"action": "theme", "value": "dark"},
        {"action": "interval", "number": 5},
        {"action": "network", "on": True},
        {"action": "group", "value": "soxx_smh"},
        {"action": "open", "value": "SOXX"},
        {"action": "close"},
    ]
    result = subprocess.run(
        [helper], input="".join(json.dumps(command) + "\n" for command in commands),
        env={**os.environ, "SAMUEL_CONFIG": str(config)},
        check=True, capture_output=True, text=True, timeout=20,
    )
    frames = [json.loads(line) for line in result.stdout.splitlines()]
    assert frames[0]["group"] == "voo_qqq" and "chart" not in frames[0]
    assert frames[-1]["group"] == "soxx_smh" and "chart" not in frames[-1]
    assert frames[-1]["language"] == "en" and frames[-1]["theme"] == "dark" and frames[-1]["showNet"] and frames[-1]["interval"] == 5
    groups_by_id = {g["id"]: g for g in frames[-1]["groups"]}
    assert groups_by_id["eu_indices"]["shortName"] == "CAC40/DAX", groups_by_id["eu_indices"]
    assert groups_by_id["voo_qqq"]["shortName"] == "VOO/QQQ", groups_by_id["voo_qqq"]
    chart_frame = next(frame for frame in frames if frame.get("chart", {}).get("symbol") == "SOXX")
    chart = chart_frame["chart"]
    beijing = timezone(timedelta(hours=8))
    start, end = (datetime.fromtimestamp(chart["window"][key], beijing) for key in ("start", "end"))
    from zoneinfo import ZoneInfo
    ny = ZoneInfo("America/New_York")
    assert start.astimezone(ny).strftime("%H:%M:%S") == "21:00:00" and end.astimezone(ny).strftime("%H:%M:%S") == "20:00:00"
    assert end - start == timedelta(hours=23)
    stamps = [point["Time"] for point in chart["points"]]
    assert stamps == sorted(set(stamps)) and all(start.timestamp() <= t <= end.timestamp() for t in stamps)
    assert chart["usSession"] and chart["breaks"] == []
    saved_cfg = json.loads(config.read_text())
    assert saved_cfg["market_group"] == "soxx_smh" and saved_cfg["theme"] == "dark"
    subprocess.run([app, "--check-feed"], input=json.dumps(chart_frame) + "\n", text=True, check=True)
    # Ordinary quote mode must not initialize Sentinel or its storage.
    sentinel_dir = config.parent / "us_market_sentinel"
    assert not sentinel_dir.exists()
    offline = {**os.environ, "SAMUEL_CONFIG": str(config), "HTTPS_PROXY": "http://127.0.0.1:1",
               "NO_PROXY": "", "no_proxy": "", "FRED_API_KEY": "", "OPENAI_API_KEY": "",
               "SAMUEL_LLM_API_KEY": "", "SAMUEL_LLM_MODEL": ""}
    result = subprocess.run([helper, "sentinel", "run", "--style", "right_confirm", "--json"],
                            env=offline, capture_output=True, check=True, timeout=30)
    report = json.loads(result.stdout)
    assert report["quant_base_score"] == 50 and report["coverage_ratio"] == 0
    assert report["strategy_style"] == "right_confirm" and report["analysis_mode"] == "quant_only"
    assert report["fear_indices"]["vix"]["level"] is None
    assert report["fear_indices"]["cnn_fear_greed"]["level"] is None
    assert report["risk_data_throttle_applied"] and report["credit_data_missing"]
    assert report["suggested_dca_multiplier"] <= 1 and "暂停倍投" in report["executive_summary"]
    assert report["key_drivers"] == [] and report["headlines_48h"] == []
    assert len([w for w in report["missing_data_warnings"] if "FRED_API_KEY" in w]) == 1
    subprocess.run([app, "--check-sentinel"], input=result.stdout, check=True)
    # Old snapshots have no fear_indices. Also exercise the native decoder with
    # both real-valued fields and a genuine zero on the CNN scale.
    del report["fear_indices"]
    extra = {k: report.pop(k) for k in ("risk_data_throttle_applied", "credit_data_missing", "risk_data_warning", "headlines_48h")}
    def native_accepts():
        return subprocess.run([app, "--check-sentinel"], input=json.dumps(report).encode()).returncode == 0
    assert native_accepts()
    report.update(extra)
    report["headlines_48h"] = [{"title": "Published headline", "source": "Federal Reserve", "url": "https://www.federalreserve.gov/newsevents/pressreleases/test.htm", "published_at": "2025-03-07T21:00:00Z"}]
    assert native_accepts()
    del report["headlines_48h"][0]["url"]
    assert native_accepts()
    report["headlines_48h"][0]["source"] = 7
    assert not native_accepts()
    report["headlines_48h"] = []
    report["fear_indices"] = {"vix": {"level": 20.5, "percentile_1y": 73.2, "date": "2025-03-07"},
                             "cnn_fear_greed": {"level": 0, "rating": "extreme fear", "rating_zh": "极度恐惧",
                                                "published_at": "2025-03-07T21:00:00Z"}}
    assert native_accepts()
    report["fear_indices"]["vix"]["percentile_1y"] = "malformed"
    assert not native_accepts()
    assert len(list((sentinel_dir / "snapshots").glob("*.json"))) == 1
    latest = subprocess.check_output([helper, "sentinel", "latest", "--style", "right_confirm", "--json"], env=offline)
    assert json.loads(latest)["strategy_style"] == "right_confirm"
    empty_latest = subprocess.check_output([helper, "sentinel", "latest", "--style", "left_dca", "--json"], env=offline)
    assert empty_latest.strip() == b""
    summary = subprocess.check_output([helper, "sentinel", "calibrate", "--json"], env=offline)
    assert json.loads(summary)["groups"][0]["spx"]["20d"]["samples"] == 0
    saved = subprocess.run([helper, "sentinel", "settings", "set"], input=b'{"backend":"opencode","opencodeModel":"opencode/deepseek-v4.1-flash-free","agyModel":"gemini-3.8-flash-high","fredKey":"fixture-only"}',
                           env=offline, capture_output=True, check=True)
    settings = json.loads(subprocess.check_output([helper, "sentinel", "settings", "get"], env=offline))
    assert settings["backend"] == "opencode" and settings["opencodeModel"] == "opencode/deepseek-v4.1-flash-free" and settings["agyModel"] == "gemini-3.8-flash-high" and settings["hasFREDKey"] and b"fixture-only" not in saved.stdout

    # Portfolio 1.4.0 regression on compiled Universal binaries (isolated temp directory, offline-safe).
    port_cfg = Path(tmp) / "portfolio_dir" / "config.json"
    port_xlsx = Path(tmp) / "Samuel_CaseF.xlsx"
    proc = subprocess.Popen(
        [helper],
        stdin=subprocess.PIPE, stdout=subprocess.PIPE, stderr=subprocess.PIPE,
        env={**offline, "SAMUEL_CONFIG": str(port_cfg)},
        text=True,
    )
    def send_and_wait(cmd, target_req):
        proc.stdin.write(json.dumps(cmd) + "\n")
        proc.stdin.flush()
        frames_seen = []
        while True:
            line = proc.stdout.readline()
            assert line, f"helper exited while waiting for {target_req}"
            obj = json.loads(line)
            if "portfolioReply" in obj and obj["portfolioReply"].get("reqId") == target_req:
                return obj["portfolioReply"], frames_seen
            if "portfolio" in obj:
                frames_seen.append(obj)

    r0, _ = send_and_wait({"action": "portfolio_visible", "on": True, "reqId": "r0"}, "r0")
    assert r0["ok"] and r0["snapshot"]["isEmpty"] is True
    r1, _ = send_and_wait({"action": "portfolio_submit_tx", "reqId": "r1", "payload": {
        "id": "b-dep", "type": "deposit", "account": "Simulated", "currency": "CNY", "amount": "100000", "occurred_at": "2026-11-10T10:00:00+08:00"
    }}, "r1")
    r2, _ = send_and_wait({"action": "portfolio_submit_tx", "reqId": "r2", "payload": {
        "id": "b-buy1", "type": "buy", "account": "Simulated", "market": "SZSE", "code": "000001", "name": "PingAnBank", "currency": "CNY",
        "quantity": "100", "price": "10.00", "fee": "5", "occurred_at": "2026-11-10T10:01:00+08:00"
    }}, "r2")
    r3, _ = send_and_wait({"action": "portfolio_submit_tx", "reqId": "r3", "payload": {
        "id": "b-oversell", "type": "sell", "account": "Simulated", "market": "SZSE", "code": "000001", "currency": "CNY",
        "quantity": "999", "price": "10.00", "fee": "0", "occurred_at": "2026-11-10T10:02:00+08:00"
    }}, "r3")
    r4, seen_frames = send_and_wait({"action": "portfolio_snapshot", "reqId": "r4"}, "r4")
    rp, _ = send_and_wait({"action": "portfolio_performance", "reqId": "rp"}, "rp")
    assert r1["ok"] and r2["ok"] and not r3["ok"] and r4["ok"] and rp["ok"]
    assert rp["performance"]["timeZone"] == "Asia/Shanghai"
    assert rp["performance"]["defaultWindowDays"] == 30
    snap = r4["snapshot"]
    assert snap["performance"].get("windows") == rp["performance"].get("windows")
    assert snap["summary"]["cashTotalCny"] == 98995.0
    assert snap["positions"][0]["code"] == "000001" and snap["positions"][0]["symbol"] == "000001.SZ"
    # Incomplete quote offline state must NOT emit a non-null TotalAssetsCny in the performance curve.
    today_pts = rp["performance"]["daily"]
    assert today_pts and today_pts[-1]["quality"] == "pending" and today_pts[-1].get("closingAssetsCny") is None
    snap_id = snap["snapshotId"]
    p1, _ = send_and_wait({"action": "portfolio_pin_export", "value": snap_id, "reqId": "p1"}, "p1")
    w1, _ = send_and_wait({"action": "portfolio_write_export", "reqId": "w1", "payload": {"snapshotId": snap_id, "path": str(port_xlsx)}}, "w1")
    assert p1["ok"] and w1["ok"]
    proc.stdin.close()
    assert proc.wait(timeout=10) == 0

    assert (port_cfg.parent / "portfolio_history.json").exists()
    subprocess.run([app, "--check-portfolio"], input=json.dumps({"portfolioReply": r4}) + "\n", text=True, check=True)
    if seen_frames:
        subprocess.run([app, "--check-feed"], input=json.dumps(seen_frames[-1]) + "\n", text=True, check=True)
    assert port_xlsx.exists()

    # Portfolio 1.6.0 pure cash + manual valuation curve check on compiled Universal helper & native app decoder.
    perf_cfg = Path(tmp) / "perf_dir" / "config.json"
    pproc = subprocess.Popen(
        [helper],
        stdin=subprocess.PIPE, stdout=subprocess.PIPE, stderr=subprocess.PIPE,
        env={**offline, "SAMUEL_CONFIG": str(perf_cfg)},
        text=True,
    )
    def send_perf(cmd, target_req):
        pproc.stdin.write(json.dumps(cmd) + "\n")
        pproc.stdin.flush()
        while True:
            line = pproc.stdout.readline()
            assert line, f"helper exited while waiting for {target_req}"
            obj = json.loads(line)
            if "portfolioReply" in obj and obj["portfolioReply"].get("reqId") == target_req:
                return obj["portfolioReply"]

    assert send_perf({"action": "portfolio_add_opening", "reqId": "g0", "payload": {
        "account": "Main", "cashCurrency": "CNY", "cashAmount": "100000",
        "setNetInvested": True, "netInvestedKnown": True, "netInvestedCny": "100000",
    }}, "g0")["ok"]
    assert send_perf({"action": "portfolio_submit_tx", "reqId": "g1", "payload": {
        "id": "g-dep", "type": "deposit", "account": "Main", "currency": "CNY", "amount": "20000",
    }}, "g1")["ok"]
    g2 = send_perf({"action": "portfolio_submit_tx", "reqId": "g2", "payload": {
        "id": "g-wd", "type": "withdraw", "account": "Main", "currency": "CNY", "amount": "10000",
    }}, "g2")
    assert g2["ok"]
    gperf = send_perf({"action": "portfolio_performance", "reqId": "gp"}, "gp")
    g_snapshot = send_perf({"action": "portfolio_snapshot", "reqId": "gs"}, "gs")
    pproc.stdin.close()
    assert pproc.wait(timeout=10) == 0
    assert gperf["ok"] and gperf["performance"]["daily"][-1]["closingAssetsCny"] == 110000.0
    assert abs(gperf["performance"]["weekly"][-1]["externalInflowCny"] - 10000.0) < 0.01
    assert abs(gperf["performance"]["weekly"][-1]["periodReturnPct"]) < 0.001
    assert g_snapshot["ok"]
    perf = gperf["performance"]
    latest_day = perf["daily"][-1]
    windows = perf["windows"]
    assert set(windows) == {"w1", "m1", "m3", "ytd"}
    by_key = {point["key"]: point for point in perf["daily"]}
    assert sum(len(window["points"]) for window in windows.values()) <= 493
    assert windows == g_snapshot["snapshot"]["performance"]["windows"]
    for name, window in windows.items():
        expected_start = datetime.fromisoformat(perf["asOfDate"]).date()
        if name == "ytd":
            expected_start = expected_start.replace(month=1, day=1)
        else:
            expected_start -= timedelta(days={"w1": 6, "m1": 29, "m3": 89}[name])
        assert window["requestedStartDate"] == expected_start.isoformat()
        assert window["points"].keys() <= by_key.keys()
        assert window["openingAssetsCny"] == 100_000.0
        endpoint = window["points"][latest_day["key"]]
        assert abs(endpoint["pnlCny"]) <= 0.01
        assert abs(endpoint["returnPct"]) < 0.000001
        assert endpoint["netFlowCny"] == 10_000.0
        assert endpoint["method"] == "twr"
    assert latest_day["valuationQuality"] == "verified"
    account_return = g2["snapshot"]["summary"]["totalReturnPct"]
    for granularity in ("today", "daily", "weekly", "monthly"):
        point = gperf["performance"][granularity][-1]
        assert point["netInvestedCny"] == 110000.0
        assert point["accountReturnPct"] == account_return == 0
        assert point["accountPnlCny"] == 0
    def check_native_portfolio(reply):
        subprocess.run([app, "--check-portfolio"], input=json.dumps({"portfolioReply": reply}) + "\n",
                       text=True, check=True)

    check_native_portfolio(g_snapshot)
    legacy_snapshot = deepcopy(g_snapshot)
    legacy_performance = legacy_snapshot["snapshot"]["performance"]
    del legacy_performance["windows"]
    def remove_new_point_fields(points):
        for point in points:
            for field in ("valuationQuality", "periodEstimated", "cumEstimated", "isCarryForward",
                          "periodFlowUnknown", "cumFlowUnknown"):
                point.pop(field, None)
            remove_new_point_fields(point.get("days", []))

    for series in ("daily", "weekly", "monthly", "today"):
        remove_new_point_fields(legacy_performance.get(series, []))
    check_native_portfolio(legacy_snapshot)

    # Exercise the portfolio progress stream without invoking a signed-in CLI.
    mock_cli = Path(tmp) / "mock-claude"
    mock_report = {
        "as_of": "fixture", "overall_health_rating": "test", "confidence": "low",
        "executive_summary": "fixture report", "today_analysis": "test",
        "portfolio_diagnosis": {"allocation_summary": "test", "pnl_and_cost_analysis": "test",
                                "concentration_and_risks": []},
        "macro_environment": {"market_trend_summary": "test", "fear_and_sentiment_summary": "test",
                              "rates_inflation_summary": "test", "macro_catalysts": []},
        "holding_analyses": [], "missing_data_warnings": [],
        "future_outlook": {"short_term": "test", "medium_term": "test", "action_plan": ["test"]},
    }
    mock_events = [
        {"type": "system", "subtype": "init"},
        {"type": "assistant", "message": {"content": [{"type": "thinking", "thinking": "private fixture"}]}},
        {"type": "result", "subtype": "success", "result": json.dumps(mock_report)},
    ]
    mock_cli.write_text("#!/bin/sh\ncat >/dev/null\ncat <<'EVENTS'\n" +
                        "\n".join(map(json.dumps, mock_events)) + "\nEVENTS\n")
    mock_cli.chmod(0o700)
    for hidden in (False, True):
        progress = Path(tmp) / f"portfolio-{hidden}.log"
        args = [helper, "sentinel", "portfolio-ai", "run", "--progress-file", progress]
        if hidden:
            args.append("--progress-stages-only")
        data = subprocess.check_output(args, timeout=30, env={
            **offline, "SAMUEL_CONFIG": str(perf_cfg), "SAMUEL_LLM_BACKEND": "claude",
            "SAMUEL_CLAUDE_PATH": str(mock_cli), "SAMUEL_CLAUDE_MODEL": "fixture",
        })
        report = json.loads(data)
        assert report["analysis_mode"] == "llm" and report["model_label"] == "Claude CLI · fixture"
        log = progress.read_text()
        assert "Claude session started" in log and "Portfolio AI analysis saved" in log
        assert ("private fixture" in log) == (not hidden) and "fixture report" not in log
        subprocess.run([app, "--check-portfolio-ai"], input=data, check=True)

    import zipfile
    import xml.etree.ElementTree as ET
    with zipfile.ZipFile(port_xlsx) as zf:
        wb_xml = ET.fromstring(zf.read("xl/workbook.xml"))
        sheet_names = [el.attrib["name"] for el in wb_xml.iter("{http://schemas.openxmlformats.org/spreadsheetml/2006/main}sheet")]
        assert sheet_names == ["资产总览", "持仓明细", "交易流水"], sheet_names
        sst = [el.text or "" for el in ET.fromstring(zf.read("xl/sharedStrings.xml")).iter("{http://schemas.openxmlformats.org/spreadsheetml/2006/main}t")]
        assert "000001" in sst

    # Bookkeeping 1.5.0 end-to-end regression on compiled Universal binaries (isolated, offline-safe).
    book_dir = Path(tmp) / "bookkeeping_dir"
    book_cfg = book_dir / "config.json"
    book_file = book_dir / "bookkeeping.json"
    book_xlsx = Path(tmp) / "Samuel_Bookkeeping_Check.xlsx"
    bproc = subprocess.Popen(
        [helper],
        stdin=subprocess.PIPE, stdout=subprocess.PIPE, stderr=subprocess.PIPE,
        env={**offline, "SAMUEL_CONFIG": str(book_cfg)},
        text=True,
    )
    def send_book(action, payload, req_id, envelope="bookkeepingReply", **fields):
        bproc.stdin.write(json.dumps({"action": action, "reqId": req_id, "payload": payload, **fields}) + "\n")
        bproc.stdin.flush()
        while True:
            line = bproc.stdout.readline()
            assert line, f"helper exited while waiting for {req_id}"
            obj = json.loads(line)
            if envelope in obj and obj[envelope].get("reqId") == req_id:
                return obj[envelope]

    def q(month, year=2026):
        return {"timeZone": "Asia/Shanghai", "month": month, "year": year, "type": "", "categoryId": "", "search": "", "offset": 0}

    q0 = send_book("bookkeeping_query", {"query": q("2026-01")}, "bk0")
    assert q0["ok"] and q0["view"]["cashFen"] is None and not book_file.exists()

    b1 = send_book("bookkeeping_opening", {"expectedRevision": 0, "date": "2026-01-01", "amountFen": 100000, "query": q("2026-01")}, "bk1")
    rev = b1["view"]["revision"]
    b2 = send_book("bookkeeping_budget", {"expectedRevision": rev, "month": "2026-01", "amountFen": 10000, "query": q("2026-01")}, "bk2")
    rev = b2["view"]["revision"]
    b3 = send_book("bookkeeping_copy_budget", {"expectedRevision": rev, "month": "2026-02", "query": q("2026-01")}, "bk3")
    rev = b3["view"]["revision"]
    b4 = send_book("bookkeeping_add", {"expectedRevision": rev, "id": "inc1", "type": "income", "date": "2026-01-31", "amountFen": 20000, "categoryId": "salary-bonus", "note": "Bonus", "query": q("2026-01")}, "bk4")
    rev = b4["view"]["revision"]
    b5 = send_book("bookkeeping_add", {"expectedRevision": rev, "id": "exp1", "type": "expense", "date": "2026-01-31", "amountFen": 8000, "categoryId": "food-meals", "note": "Dinner", "query": q("2026-01")}, "bk5")
    rev = b5["view"]["revision"]
    assert b5["ok"] and b5["view"]["months"][0]["cashFen"] == 112000 and b5["view"]["budget"]["state"] == "warning"
    assert b5["view"]["expenseBreakdown"][0]["categoryId"] == "food"
    assert b5["view"]["expenseBreakdown"][0]["subcategories"][0]["categoryId"] == "food-meals"
    assert b5["view"]["incomeBreakdown"][0]["categoryId"] == "salary"
    assert b5["view"]["incomeBreakdown"][0]["subcategories"][0]["categoryId"] == "salary-bonus"

    # Idempotent retry & stale revision check.
    b5_dup = send_book("bookkeeping_add", {"expectedRevision": rev - 1, "id": "exp1", "type": "expense", "date": "2026-01-31", "amountFen": 8000, "categoryId": "food-meals", "note": "Dinner", "query": q("2026-01")}, "bk5d")
    assert b5_dup["ok"] and b5_dup["view"]["revision"] == rev
    b_stale = send_book("bookkeeping_add", {"expectedRevision": rev - 1, "id": "exp2", "type": "expense", "date": "2026-01-31", "amountFen": 100, "categoryId": "food-meals", "note": "Stale", "query": q("2026-01")}, "bkst")
    assert not b_stale["ok"]

    # Cross-month move to 2026-02-01 -> Jan recovers to 1200.00 (0%), Feb drops to 1120.00 (80% warning).
    b6 = send_book("bookkeeping_edit", {"expectedRevision": rev, "id": "exp1", "type": "expense", "date": "2026-02-01", "amountFen": 8000, "categoryId": "food-meals", "note": "Dinner", "query": q("2026-02")}, "bk6")
    rev = b6["view"]["revision"]
    assert b6["ok"] and b6["view"]["months"][0]["cashFen"] == 120000 and b6["view"]["months"][1]["cashFen"] == 112000 and b6["view"]["budget"]["state"] == "warning"

    # Edit to 100.00 -> 100% full, then pin export before deleting.
    b7 = send_book("bookkeeping_edit", {"expectedRevision": rev, "id": "exp1", "type": "expense", "date": "2026-02-01", "amountFen": 10000, "categoryId": "food-meals", "note": "Dinner", "query": q("2026-02")}, "bk7")
    rev = b7["view"]["revision"]
    assert b7["ok"] and b7["view"]["budget"]["state"] == "full" and b7["view"]["months"][1]["cashFen"] == 110000

    bpin = send_book("bookkeeping_pin_export", {"expectedRevision": rev, "scope": "year", "period": "2026", "query": q("2026-02")}, "bkpin")
    assert bpin["ok"] and bpin["token"]

    b8 = send_book("bookkeeping_delete", {"expectedRevision": rev, "id": "exp1", "query": q("2026-02")}, "bk8")
    assert b8["ok"] and b8["view"]["months"][1]["cashFen"] == 120000 and b8["view"]["budget"]["state"] == "normal"

    bwrite = send_book("bookkeeping_write_export", {"token": bpin["token"], "path": str(book_xlsx)}, "bkwrite")
    assert bwrite["ok"]
    # A single CNY transfer from household cash must appear in both windows.
    basis = b8["view"]
    transfer = {
        "expectedRevision": basis["revision"], "expectedPortfolioRevision": basis["portfolioRevision"],
        "id": "fund-investment", "type": "investment_transfer", "date": "2026-02-02",
        "amountFen": 25000, "portfolioAccount": basis["portfolioAccounts"][0],
        "note": "Investment savings", "query": q("2026-02"),
    }
    saved = send_book("bookkeeping_add", transfer, "bki1")
    assert saved["ok"], saved.get("error")
    household = saved["view"]
    assert household["cashFen"] == 95000
    assert household["monthly"] == {"incomeFen": 0, "expenseFen": 0, "investmentFen": 25000, "netFen": -25000}
    assert household["budget"]["usedFen"] == 0 and household["expenseBreakdown"] == []
    again = send_book("bookkeeping_add", transfer, "bki2")
    assert again["ok"] and again["view"]["portfolioRevision"] == household["portfolioRevision"]

    position = send_book("portfolio_snapshot", {}, "bkip", envelope="portfolioReply")["snapshot"]
    linked = [row for row in position.get("transactions", []) if row.get("bookkeepingEntryId") == transfer["id"]]
    assert len(linked) == 1 and not linked[0]["editable"] and linked[0]["cashDeltaCny"] == 250
    assert position["summary"]["netInvestedCny"] == 250 and position["summary"]["cashTotalCny"] == 250
    protected = send_book("portfolio_delete_tx", {}, "bkipd", envelope="portfolioReply", value=linked[0]["id"])
    assert not protected["ok"]

    edit = {**transfer, "expectedPortfolioRevision": household["portfolioRevision"],
            "date": "2026-03-02", "amountFen": 30000, "query": q("2026-03")}
    revised = send_book("bookkeeping_edit", edit, "bki3")
    assert revised["ok"], revised.get("error")
    edited = revised["view"]
    assert edited["cashFen"] == 90000 and edited["monthly"]["investmentFen"] == 30000
    assert edited["months"][1]["totals"]["investmentFen"] == 0
    position = send_book("portfolio_snapshot", {}, "bkip3", envelope="portfolioReply")["snapshot"]
    linked = [row for row in position.get("transactions", []) if row.get("bookkeepingEntryId") == transfer["id"]]
    assert len(linked) == 1 and linked[0]["cashDeltaCny"] == 300

    linked_export = send_book("bookkeeping_pin_export", {
        "expectedRevision": edited["revision"], "expectedPortfolioRevision": edited["portfolioRevision"],
        "scope": "year", "period": "2026", "query": q("2026-03"),
    }, "bkipin")
    assert linked_export["ok"]
    undone = send_book("bookkeeping_delete", {
        "expectedRevision": edited["revision"], "expectedPortfolioRevision": edited["portfolioRevision"],
        "id": transfer["id"], "query": q("2026-03"),
    }, "bki4")
    assert undone["ok"] and undone["view"]["cashFen"] == 120000 and undone["view"]["annual"]["investmentFen"] == 0
    position = send_book("portfolio_snapshot", {}, "bkip4", envelope="portfolioReply")["snapshot"]
    assert not any(row.get("bookkeepingEntryId") == transfer["id"] for row in position.get("transactions", []))
    assert not any(row["id"] == transfer["id"] for row in json.loads(book_file.read_text())["entries"])

    transfer_workbook = Path(tmp) / "investment-transfer.xlsx"
    transfer_written = send_book("bookkeeping_write_export", {
        "token": linked_export["token"], "path": str(transfer_workbook),
    }, "bkiwrite")
    assert transfer_written["ok"]
    with zipfile.ZipFile(transfer_workbook) as exported:
        strings = [el.text or "" for el in ET.fromstring(exported.read("xl/sharedStrings.xml")).iter(
            "{http://schemas.openxmlformats.org/spreadsheetml/2006/main}t")]
        assert {"投资转入", "投资转入（元）", "花销（元）", "转入持仓账户", transfer["portfolioAccount"]} <= set(strings)
    subprocess.run([app, "--check-bookkeeping"], input=json.dumps({"bookkeepingReply": revised}) + "\n",
                   text=True, check=True)
    bproc.stdin.close()
    assert bproc.wait(timeout=10) == 0

    subprocess.run([app, "--check-bookkeeping"], input=json.dumps({"bookkeepingReply": b8}) + "\n", text=True, check=True)
    assert book_file.exists() and book_xlsx.exists()
    with zipfile.ZipFile(book_xlsx) as bzf:
        bwb_xml = ET.fromstring(bzf.read("xl/workbook.xml"))
        bsheets = [el.attrib["name"] for el in bwb_xml.iter("{http://schemas.openxmlformats.org/spreadsheetml/2006/main}sheet")]
        assert bsheets == ["流水", "月度预算", "收支与现金汇总"], bsheets
        bsheet2 = bzf.read("xl/worksheets/sheet2.xml")
        assert b't="n"' in bsheet2
        bsst = [el.text or "" for el in ET.fromstring(bzf.read("xl/sharedStrings.xml")).iter("{http://schemas.openxmlformats.org/spreadsheetml/2006/main}t")]
        assert "Dinner" in bsst and "正餐外卖" in bsst and "奖金绩效" in bsst  # Export used pinned pre-delete snapshot & 2-level categories.


