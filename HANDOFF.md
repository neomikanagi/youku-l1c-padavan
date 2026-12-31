# 交接

**现状**：固件由 GitHub Actions 编译、在 QEMU 里跑完整测试后才发布到 Releases；每天查上游，有更新就重编。真机上用 `from-hiboy` 文件从 hiboy 版网页刷入成功（2026-12-31）；Wi-Fi、代理和 WireGuard 还没在真机上确认。用法、目录和编译失败的处理都在 README。

**接手要知道**
- sing-box 有一处打了补丁（`scripts/build-singbox.sh`）：客户端 300 毫秒内没发数据时，它给「先发一个空开头」也只留 300 毫秒，单核忙时赶不上，连接就断（路由器日志 `connection upload handshake: … i/o timeout`，服务端 `bad record MAC`）。同样负载下原版 420 条坏 161 条，放宽后 390 条全好。上游改了这行时编译会出警告，再看是否还需要。
- 测试内核补了两处 QEMU 自己的毛病（`test/kernel.sh`）：PCI 中断设成电平触发；定时重写中断控制器屏蔽字，因为 QEMU 10 会偶尔丢掉它送给 CPU 的中断（控制器显示在等，CPU 的 Cause 里没有），表现为网络停 30 秒左右。真机没有这条路径。
- hiboy 版老毛子（L1c 用的是 `RT-N14U-GPIO-1-youku1-128M`）的升级页只收型号以 `RT-N14U` 开头、不超过 15,728,640 字节的固件：它的 Storage 分区是 0xB0000。两个数字都从它的固件里读出来过。`from-hiboy` 文件为此而设，余量只有约 8 KB。
- 老毛子的 WireGuard 客户端（`wgc.sh`）会从连接上恢复标记，排在 `singbox.sh` 的链后面，所以代理标记要同时写进连接，否则两个一起开时流量会直连出去。
- 推送 `test/`、`scripts/` 等会触发云编译并取消正在跑的那次；测试脚本里不许有重启、关机命令。

**下一步**：无。真机上的代理和 Wi-Fi 按用户反馈处理。
