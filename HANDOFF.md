# 交接

**现状**：固件能编、`verify.sh` 通过、QEMU 里全部功能通过；还没有发布包，因为 QEMU 步骤会偶发失败。没有真机验证。

**正在验证**：Hysteria 2 下载偶发停 20–30 秒，是测试环境的问题：QEMU 的 Malta 没有引导程序，PCI 中断是边沿触发（监视器 `info pic` 显示 `elcr=00`），网卡中断会丢。`test/kernel.sh` 已改成电平触发（`elcr=0c`）。修复前 42 次下载卡 4 次，修复后同一负载在复测，结果看 NAS 的 `/var/tmp/hap0py/l1c/work/r?/guest.log`（找 `gap`）。

**下一步**
1. 复测没有停顿、完整一轮通过后，把本地提交推上去，等 Actions 发布。
2. 下载发布包核对 SHA256、大小、文件头，交给用户。
3. 清 NAS：`/var/tmp/hap0py/l1c`、`/var/cache/hap0py/l1c-go`、镜像 `l1c-build` `l1c-test` `golang:1.26` `koalaman/shellcheck:stable` `rhysd/actionlint` 及本次构建缓存、本地检出。
4. 推 Signal。

**坑**：推送 `test/`、`scripts/` 等会取消正在跑的云编译；NAS 上 `docker build` 必须 `--network host`；测试脚本里不许有重启、关机命令。
