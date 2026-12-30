# 交接

**现状**：固件能编、`verify.sh` 通过、QEMU 里全部功能通过；还没有发布包，因为 QEMU 步骤会偶发失败。没有真机验证。

**正在查**：Hysteria 2 连续下载时约每 10 次卡一次（20–30 秒），卡住时网卡收发都停、发包积在队列、CPU 空闲、定时器正常。PCnet 和 e1000 两种虚拟网卡都有，怀疑是 Malta 主板的中断丢失（`malta-int.c` / i8259），即测试环境的问题；**还没证实**，不能排除固件问题。逐秒监控（`/proc/interrupts`、softirq、socket 队列）在 NAS 的 `/var/tmp/hap0py/l1c/work/r?/guest.log`，脚本在同目录上层的 `bt/`。

**下一步**
1. 查清停顿原因并修好测试环境（或固件），`test/` 改动推上去，等 Actions 发布。
2. 下载发布包核对 SHA256、大小、文件头，交给用户。
3. 清 NAS：`/var/tmp/hap0py/l1c`、`/var/cache/hap0py/l1c-go`、镜像 `l1c-build` `l1c-test` `golang:1.26` `koalaman/shellcheck:stable` `rhysd/actionlint` 及本次构建缓存、本地检出。
4. 推 Signal。

**坑**：推送 `test/`、`scripts/` 等会取消正在跑的云编译；NAS 上 `docker build` 必须 `--network host`；测试脚本里不许有重启、关机命令。
