# 1.5 —— 播放器改版

| 项 | 值 |
|---|---|
| 版本 | **1.5**（`MARKETING_VERSION`），构建号由 CI 生成 |
| 状态 | 🧪 开发中，合并到 `develop` 后自动上传 TestFlight |

## 本次改动

- 竖屏播放器：播放键、进度、倍速、±3 秒、Languages 固定在视频下方；A / B / Cancel 按钮保持原样
- 收句栏占自己的位置，直到加入单词表才消失（摇一摇与 Add 按钮同寿命），长句可展开
- 状态行（含片段时长）：循环遍数、本段打卡结果（+Ns / Already counted / Not counted / Couldn't save）；第 3 遍之前提示不能计入的原因
- 打卡显示分:秒，首页 Continue 排在 Today 之前
- 隐私政策补充「每日打卡记录」一节

## 提交前

1. 在 TestFlight 里按下面清单真机验证
2. 部署官网（隐私政策有更新）：`./scripts/deploy-site.sh`
3. 开 `release/1.5` 分支（版本号已是 1.5），TestFlight 通过后运行 **Submit for review**（`version=1.5`），并经 `app-store` 环境批准
4. 截图：播放器画面有变化，需要重拍（见 `../README.md` 的截图步骤）并在 App Store Connect 替换

## 真机验证清单

| # | 操作 | 预期 |
|---|---|---|
| 1 | 打开视频，停留 10 秒 | 播放键、进度仍在，一次点按能暂停；字幕不被遮挡 |
| 2 | 只设 A；再设 B | 状态行依次显示 Set A to start / Set B after A；没设 A 时 Set B 点不了 |
| 3 | 循环 1、2、3 遍 | 三个点逐个点亮；第 3 遍后出现 +Ns today（视频在播放列表且设了英/日语时） |
| 4 | 同一段再设一次相同的 A、B 重练 | 显示 Already counted |
| 5 | 视频不在播放列表 / 播放列表没设音频语言 | 右侧提前显示 Add to playlist / Set audio language；第 3 遍后显示 Not counted 和 Reset A–B |
| 6 | 5:00 前或 23:00 后循环 | 显示 Outside hours；仍可收句 |
| 7 | 第 3 遍后等 10 秒 | 收句栏还在；点 Add 或摇一摇各只写入一次；新行带 Added 标记并滚到可见 |
| 8 | A、B 很近的长视频 | 轨道上合并成一个 AB 标记，选区宽度不被放大 |
| 9 | 点单词输入框 | 键盘弹出时视频不跳，底栏和播放控制收起；收起键盘后恢复 |
| 10 | 锁屏、后台、横屏全屏、摇一摇 | 与 1.4 一致 |
| 11 | 首页 | Continue 在最上面；Today 显示 0:48 / 5:00 这样的分秒 |
