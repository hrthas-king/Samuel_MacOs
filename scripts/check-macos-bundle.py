"""Run both packaged binaries and exercise their JSON command interface."""

from datetime import datetime, timedelta, timezone
import json
import os
from pathlib import Path
import subprocess
import sys
from tempfile import TemporaryDirectory


bundle = Path(sys.argv[1]).resolve()
version = sys.argv[2]
helper = bundle / "Contents/Helpers/SamuelData"
app = bundle / "Contents/MacOS/Samuel"
for binary in (app, helper):
    architectures = subprocess.check_output(["lipo", "-archs", binary], text=True).split()
    assert set(architectures) == {"arm64", "x86_64"}, (binary, architectures)
    result = subprocess.run([binary, "--version"], check=True, capture_output=True, text=True)
    assert result.stdout.strip() == f"{binary.name} {version}", result.stdout

with TemporaryDirectory() as tmp:
    root = Path(__file__).resolve().parents[1]
    geometry = Path(tmp) / "ChartWindowTests"
    subprocess.run([
        "xcrun", "swiftc", "-parse-as-library", root / "macos/ChartWindow.swift",
        root / "tests/macos/ChartWindowTests.swift", "-o", geometry,
    ], check=True)
    subprocess.run([geometry], check=True)
    book_charts = Path(tmp) / "BookkeepingChartTests"
    subprocess.run([
        "xcrun", "swiftc", "-parse-as-library", root / "macos/ChartDrawing.swift",
        root / "tests/macos/BookkeepingChartTests.swift", "-o", book_charts,
    ], check=True)
    subprocess.run([book_charts], check=True)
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
    assert start.strftime("%H:%M:%S") == "10:00:00" and end.strftime("%H:%M:%S") == "09:00:00"
    assert end - start == timedelta(hours=23)
    stamps = [point["Time"] for point in chart["points"]]
    assert stamps == sorted(set(stamps)) and all(start.timestamp() <= t <= end.timestamp() for t in stamps)
    assert chart["breaks"] == [i for i in range(1, len(stamps)) if stamps[i] - stamps[i-1] > 15 * 60]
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
    assert r1["ok"] and r2["ok"] and not r3["ok"] and r4["ok"]
    snap = r4["snapshot"]
    assert snap["summary"]["cashTotalCny"] == 98995.0
    assert snap["positions"][0]["code"] == "000001" and snap["positions"][0]["symbol"] == "000001.SZ"
    snap_id = snap["snapshotId"]
    p1, _ = send_and_wait({"action": "portfolio_pin_export", "value": snap_id, "reqId": "p1"}, "p1")
    w1, _ = send_and_wait({"action": "portfolio_write_export", "reqId": "w1", "payload": {"snapshotId": snap_id, "path": str(port_xlsx)}}, "w1")
    assert p1["ok"] and w1["ok"]
    proc.stdin.close()
    assert proc.wait(timeout=10) == 0

    subprocess.run([app, "--check-portfolio"], input=json.dumps({"portfolioReply": r4}) + "\n", text=True, check=True)
    if seen_frames:
        subprocess.run([app, "--check-feed"], input=json.dumps(seen_frames[-1]) + "\n", text=True, check=True)
    assert port_xlsx.exists()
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
    def send_book(action, payload, req_id):
        bproc.stdin.write(json.dumps({"action": action, "reqId": req_id, "payload": payload}) + "\n")
        bproc.stdin.flush()
        while True:
            line = bproc.stdout.readline()
            assert line, f"helper exited while waiting for {req_id}"
            obj = json.loads(line)
            if "bookkeepingReply" in obj and obj["bookkeepingReply"].get("reqId") == req_id:
                return obj["bookkeepingReply"]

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


