# Samuel for macOS (`Samuel_MacOs`)

<img src="assets/icon.png" alt="Samuel 应用图标" width="160">

**原生 macOS 菜单栏行情监控、多账户高精度持仓账本与 AI 宏观/持仓研判应用（当前版本：1.4.0）。**

[![macOS](https://img.shields.io/badge/macOS-13%2B%20Universal-000000)](https://github.com/hrthas-king/Samuel_MacOs/releases/latest)
![Go](https://img.shields.io/badge/Go-1.24%2B-00ADD8)
![Swift](https://img.shields.io/badge/Swift-SwiftUI%20%2B%20AppKit-F05138)
![License](https://img.shields.io/badge/license-MIT-blue)
[![macOS Build](https://github.com/hrthas-king/Samuel_MacOs/actions/workflows/macos.yml/badge.svg)](https://github.com/hrthas-king/Samuel_MacOs/actions/workflows/macos.yml)

> **关于名字**
>
> Samuel 致敬电报先驱 Samuel F. B. Morse。1844 年，他从华盛顿向巴尔的摩的 Alfred Vail 发送了著名电报，展示了电信号跨越距离传递信息的可能。本仓库是 **Samuel macOS 1.4.0** 独立版主线仓库，包含原生 SwiftUI/AppKit 菜单栏面板、独立后台行情/账本/研判助手 `SamuelData` 以及完整可构建源码。

---

## 核心功能（1.4.0）

- **菜单栏双标的实时行情与网络诊断**：在 macOS 顶部菜单栏展示出口地区、实时网速、延迟与当前关注组合的两个标的报价及涨跌幅；支持 11 组内置行情与自定义美股/A 股/港股组合。
- **分时详情与多源数据校验**：统一按北京时间 `10:00` 至次日 `09:00` 绘制分时图（悬停查看、单击固定），完整区分美股盘前、盘中、盘后与 Blue Ocean 夜盘，结合 Yahoo HTTP 429 自动退避与并行公共图表回退，并在下方展示盘口、美股美元总市值、指数 PE/PB 近 10 年历史分位、宏观日历与关联资讯。
- **我的持仓（1.4.0 新增独立可缩放窗口）**：多账户 `big.Rat` 高精度十进制账本，移动加权平均成本核算、沪深北/美股/独立 `USD/CNY` 汇率实时人民币折算、**清仓亏损与总亏损总览**、**场外基金 24×5 基准跟踪**（如用 `QQQ` 跟踪场外纳指）、**安全删除持仓**、待补录快照校正以及冻结快照导出三表合一原生 Excel（`.xlsx`）。
- **AI 总结与美股宏观择时（1.4.0 + 1.3.x）**：支持基于当前实时持仓敞口、VIX & CNN 恐惧贪婪指数、FRED 利率/通胀与个股近期财经/年报新闻生成中文 **AI 持仓研判报告**（支持 CLI 与兼容 Chat Completions 的 HTTPS API）；同时保留独立的「宏观」面板用于 `left_dca` / `right_confirm` 择时信号生成与 5/20/60 交易日历史回填校准。

---

## 下载与安装

详细界面说明与故障排查请参阅 [macOS 使用说明](macos/README.md) 与 [更新记录](docs/CHANGELOG.md)。

1. 前往 [Releases 最新版本](https://github.com/hrthas-king/Samuel_MacOs/releases/latest)（或 [v1.4.0 发布页](https://github.com/hrthas-king/Samuel_MacOs/releases/tag/macos-v1.4.0)）下载 `Samuel-1.4.0-macos-universal.zip`。
   - 单个 Universal 安装包同时兼容 **macOS 13 及以上** 的 Apple Silicon（M 系列）与 Intel Mac，无需额外安装 Go 或其他运行时。
   - 如需校验压缩包完整性，可同时下载同页的 `SHA256SUMS-macos.txt` 并在目录内执行：
     ```sh
     shasum -a 256 -c SHA256SUMS-macos.txt
     ```
2. 解压后将 `Samuel.app` 拖入 **应用程序（Applications）** 文件夹并启动。
   > **提示**：当前发布包采用临时签名（ad-hoc signing），尚未经过 Apple 公证；首次打开若受 Gatekeeper 拦截，请在 **系统设置 → 隐私与安全性** 中点击「仍要打开」。
3. 点击菜单栏顶部 Samuel 行情条即可打开主面板：
   - 点击 **持仓** 打开独立的「我的持仓」窗口（支持 **AI 总结**、添加持仓/记交易、资金流水、期初/补录与导出 Excel）。
   - 点击 **宏观** 打开美股宏观情绪与择时面板。
   - 点击右上角 **齿轮** 可切换语言（简体中文 / English）、刷新间隔（1 / 2 / 5 秒）、网速显示、涨跌配色（红涨绿跌 / 绿涨红跌）、登录时启动与自定义行情组合。

---

## 我的持仓（1.4.0）

点击菜单栏面板顶部的 **持仓** 打开独立可缩放窗口，窗口保持打开时持仓报价与 `USD/CNY` 汇率持续独立刷新（关闭菜单栏弹层或切换菜单栏分组互不干扰）：

### 资产总览卡片
顶部卡片提供六项核心口径的实时人民币（CNY）汇总：
- **总投入资产（累计净投入）**：`期初净投入 + 外部出入金`（未录期初净投入时标记「待补录」并支持一键校正）。
- **当前总资产**：`各账户现金折算 + 持仓总市值`。
- **现金**：按账户列明人民币/美元可用现金，支持买入卖出扣增与内部换汇。
- **当前持仓盈亏**：未实现浮动盈亏与收益率、推算总成本。
- **清仓亏损**：反映历史已清仓或已实现部分的累计盈亏（按 `总投入资产 − 当前总资产 − 当前持仓盈亏` 口径核对）。
- **总亏损**：整体账户累计总盈亏（`总投入资产 − 当前总资产`）。

### 场外基金 24×5「基准跟踪」与账本机制
- **高精度不可变流水账本**：使用有理数 `big.Rat` 与移动加权平均成本法按时间顺序重放全部交易（`deposit` / `withdraw` / `buy` / `sell` / `fx` / 期初建账 / 估值调整 / 纠错），校验现金不足、超额卖出与幂等提交，并发修改串行化并通过原子写入保存至本机 `portfolio.json`。
- **场外基金基准跟踪（24×5）**：针对无法直接取场内实时分时的基金（如支付宝/场外美股基金），可在「期初/补录」中切至 **基准跟踪**，填写跟踪标的（如 `QQQ`）及同一时点市值与基准价，程序随基准在美股夜盘、盘前、盘中与盘后实时同比例估算当前市值；同时间点同时存在手工估值与基准跟踪调整时按明确并发序列与提交时间保真生效。
- **快照待补、汇总拆分与安全删除**：导入截图市值或无明确份额的场外持仓会自动标记为「快照待补」；后续随时补充实际份额、用券商成本校正或将一笔汇总拆分多条明细。支持**安全删除持仓**（按该标的是否已有买卖成交区分只删快照记录或连同关联流水一并清理，并自动重算净投入与总盈亏）。
- **冻结快照导出 Excel（`.xlsx`）**：点击 **导出 Excel** 瞬间冻结当前屏幕快照与账本修订，在后台生成包含 **资产总览 / 持仓明细 / 交易流水** 三张工作表的原生 `.xlsx` 工作簿，保留前导零文本代码（如 `000001`、`159632`）与带时区的可排序时间字段。

---

## AI 总结（持仓分析与市场研判）

在「我的持仓」窗口左上角（**添加持仓 / 记交易** 左侧）点击 **AI 总结**，或在命令行执行：

```sh
/Applications/Samuel.app/Contents/Helpers/SamuelData sentinel portfolio-ai run
```

运行流程与输出结果：
1. **自动采集多维上下文**：
   - **当前持仓账本快照**：账户结构、集中度、推算成本与盈亏、基准跟踪关系及待补记录。
   - **市场趋势与恐慌/利率通胀指标**：SPX / NDX / 上证距 50 日均线偏离、Cboe VIX 与一年分位、CNN 美股恐惧与贪婪指数、FRED 利率与通胀读数（EFFR `DFF`、10Y 美债 `DGS10`、实际利率 `DFII10`、盈亏平衡通胀 `T10YIE`、CPI 同比、高收益信用利差 `HY OAS`）。
   - **逐标的行情与资讯线索**：各持仓及关联基准的近期涨跌、52 周位置、PE/EPS/财报日期与近期财经/年报/监管/业绩新闻（仅使用可校验的 HTTPS 原始链接）。
2. **模型研判与纯量化降级**：支持通过 **宏观 → 数据与模型设置** 配置兼容 OpenAI Chat Completions 的 HTTPS API 或本机已登录 CLI（Codex、Claude、OpenCode、Antigravity）；未配置模型或调用降级时，保留量化指标并产出纯量化摘要，不臆造结论。
3. **本机结果持久化**：每次生成后自动原子写入：
   - `~/Library/Application Support/Samuel/us_market_sentinel/portfolio-ai-latest.json`
   - 界面内支持实时查看 CLI 思考与进度、**在终端打开 CLI**、一键复制结构化结果以及切换缓存结果/重新生成。

---

## 美股宏观情绪与择时

点击菜单栏面板顶部的 **宏观** 选择策略并点击 **运行今日研判**，显示 `0–100` 风险温度、建议定投倍率、SPX / NDX 偏好、指标覆盖率、Cboe VIX 一年分位与 CNN 美股恐惧与贪婪指数。

**策略与风控规则**：
- **左侧定投 `left_dca`**：基础温度按恐慌与广度 40%、美联储与流动性 30%、系统性信用与趋势 30% 合成；温度越低定投倍率越高。
- **A · 温度重算**：LLM 消息面微调限制在 `-15` 至 `+15` 内，代码保留基础量化分并重算最终温度与信号。
- **B · 衰退熔断**：`HY OAS > 5.0%` 或 20 日走阔超过 `80 bp` 时，信用维度至少 `90` 分，偏多信号降级并限制倍率不超过 `0.50×`。
- **C · 右侧确认 `right_confirm`**：温度 `≤ 40` 时，需 VIX 连降两日且 SPX/NDX 任一收盘站上 5 日或 10 日均线才确认买入，倍率上限 `1.00×`。
- **D · 事件限流 & E · 数据缺失**：未来 48 小时存在高影响宏观事件时倍率限 `1.20×`；HY OAS 缺失或覆盖率低于 `60%` 时倍率上限 `1.00×`。

### 数据源与 CLI 命令行

在 **Samuel → 宏观 → 数据与模型设置** 可直接配置 FRED API 密钥（可选，无密钥时自动回退至 FRED 公开 CSV）与模型后端，或拷贝 [.env.example](.env.example) 至私有配置目录：

```sh
sentinel_dir="$HOME/Library/Application Support/Samuel/us_market_sentinel"
mkdir -p "$sentinel_dir"
test -e "$sentinel_dir/.env" || install -m 600 .env.example "$sentinel_dir/.env"
```

常用命令行（在仓库根目录可用 `go run ./cmd/samuel-data` 替代已安装助手）：

```sh
/Applications/Samuel.app/Contents/Helpers/SamuelData sentinel portfolio-ai run
/Applications/Samuel.app/Contents/Helpers/SamuelData sentinel portfolio-ai latest
/Applications/Samuel.app/Contents/Helpers/SamuelData sentinel run --style left_dca --force-refresh --json
/Applications/Samuel.app/Contents/Helpers/SamuelData sentinel calibrate --force-refresh
```

---

## 本机存储与隐私

所有配置文件、账本与研判缓存均保存在本机，不上传任何第三方统计平台：

| 目录 / 文件 | 用途 |
| --- | --- |
| `~/Library/Application Support/Samuel/config.json` | 菜单栏行情组合、刷新间隔、语言、配色偏好 |
| `~/Library/Application Support/Samuel/portfolio.json` | 「我的持仓」交易流水、期初快照与估值模式状态 |
| `~/Library/Application Support/Samuel/us_market_sentinel/.env` | FRED 密钥与 API / CLI 模型私有配置（`chmod 600`） |
| `~/Library/Application Support/Samuel/us_market_sentinel/portfolio-ai-latest.json` | 最新一次持仓「AI 总结」报告 JSON |
| `~/Library/Application Support/Samuel/us_market_sentinel/snapshots/` | 历次宏观研判快照（供 `calibrate` 回填胜率） |

可以通过环境变量 `SAMUEL_CONFIG` 自定义主配置文件路径（持仓账本默认随配置目录相邻存放）。

---

## 从源码构建与测试

构建环境要求：**macOS 13+**、**Xcode 命令行工具（Command Line Tools）** 与 **Go 1.24+**。

```sh
git clone https://github.com/hrthas-king/Samuel_MacOs.git
cd Samuel_MacOs

# 运行测试、静态检查与代码格式验证
CGO_ENABLED=0 go test -count=1 ./...
CGO_ENABLED=0 go vet ./...
gofmt -l cmd internal

# 构建 Apple Silicon + Intel 双架构 Universal App（输出至 dist/）
bash scripts/build-macos.sh 1.4.0
```

> **源码结构导航**：[`macos/`](macos/)（SwiftUI & AppKit 菜单栏面板、持仓与 AI 总结窗口）· [`cmd/samuel-data/`](cmd/samuel-data/)（macOS 独立行助服务与持仓/研判子命令）· [`internal/portfolio/`](internal/portfolio/)（高精度账本引擎、估值与 `.xlsx` 导出）· [`internal/market/`](internal/market/)（多源实时行情、429 冷却、并行图表回退与个股研究聚合）· [`internal/us_market_sentinel/`](internal/us_market_sentinel/)（宏观情绪量化打分与 AI 持仓/宏观研判）· [`docs/`](docs/)（[架构说明](docs/ARCHITECTURE.md)、[更新记录](docs/CHANGELOG.md)）。
>
> *说明：仓库内同时保留了 [`cmd/pulsebar/`](cmd/pulsebar/) 与 [`scripts/verify.ps1`](scripts/verify.ps1) 等共享跨平台核心包，以便延续完整的 CI 测试检查。*

---

## 许可证

基于 [MIT License](LICENSE) 开源。使用第三方行情、新闻与宏观数据时请遵守对应数据源与交易所的服务条款。
