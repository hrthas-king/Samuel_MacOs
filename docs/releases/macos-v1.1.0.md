Samuel Finance v1.1.0 新增「投资转入」。在「记账 → 记一笔」选择目标持仓账户，保存后扣减生活现金，并增加该账户的人民币现金与累计净投入。

- 月报、年报和 Excel 单列投资转入。花销和预算只统计实际消费。
- 在记账中更正金额、日期或目标账户，持仓入金会同步更新。撤销会同时冲回两边余额。如果撤销会导致已有买入资金不足，应用会保留原记录。

## 安装与升级

1. 下载 `Samuel-Finance-1.1.0-macos-universal.zip`。同一个安装包适用于运行 macOS 13 或更新版本的 Apple Silicon 和 Intel Mac。下载同页的 `SHA256SUMS-macos.txt` 后，可在下载目录运行 `shasum -a 256 -c SHA256SUMS-macos.txt` 校验安装包。
2. 退出旧版，解压后将 `Samuel Finance.app` 拖入「应用程序」并打开。新版会读取现有的账本、设置和收益历史。

安装包采用临时签名（ad hoc）。[macOS 使用说明](https://github.com/hrthas-king/Samuel_MacOs/blob/macos-v1.1.0/macos/README.md)
