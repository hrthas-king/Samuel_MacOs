Samuel Finance v1.0.0 是项目更名后的首个 macOS 版本。适用于 macOS 13 及更新版本，一个安装包支持 Apple Silicon 和 Intel Mac。

- 持仓收益曲线同时展示收益额、收益率、期初与期末资产以及净入金，支持今日分时、近 1 周、近 1 月、近 3 月、今年来和全部。
- 持仓表底部的「今日账户收益」与今日分时末点采用相同估值和北京时间零点基准。「按行情浮盈亏」展示持仓相对各自报价基准的盈亏。
- 可使用多账户持仓与独立记账账本、Excel 导出、宏观研判及 AI 持仓总结。

## 安装与升级

1. 下载 `Samuel-Finance-1.0.0-macos-universal.zip` 和 `SHA256SUMS-macos.txt`。在下载目录运行 `shasum -a 256 -c SHA256SUMS-macos.txt` 可以校验压缩包。
2. 退出旧版，解压后将 `Samuel Finance.app` 拖到「应用程序」并打开。新版会从原 Samuel 数据目录读取持仓、记账、收益历史及设置。

安装包采用临时签名（ad-hoc signing）。界面与命令行说明见 [macOS 使用说明](https://github.com/hrthas-king/Samuel_MacOs/blob/macos-v1.0.0/macos/README.md)。
