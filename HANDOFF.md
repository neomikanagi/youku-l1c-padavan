# 交接

**现状**：没有发布包。云端能编出固件，`verify.sh` 通过；QEMU 整轮测试会偶发失败，所以 Actions 不发布。没有真机验证。本地 main 比 GitHub 多出未推送的 `test/` 提交。

**未解决：下载偶发停顿**（Hysteria 2 下载 8 MB，长的 28–40 秒）
- 改电平触发前 42 次下载停 4 次，改后停 2 次：`test/kernel.sh` 里的 ELCR 修改该留（QEMU 原来是 `elcr=00`），但**不是（唯一）原因**。PCnet、e1000 两种虚拟网卡都停过。
- 停顿时 eth0 中断数、收发包数都不动，UDP 发送队列堆积，定时器正常。约 30 秒恢复，与 QUIC 空闲超时接近，只是推测。
- 抓到一次 2.9 秒短停顿的寄存器：IRQ 11 没被屏蔽、没有待处理中断，网卡 `IMS=0x9d`（中断开着）。长停顿的寄存器还没抓到。
- 是测试环境还是固件内核（net core 与固件同一份代码）**没有定论**，发布前要分清。
- 另有一次：Reality 30 条并发只应答 28 条（4 秒），未查；云端上一轮此项通过。

**下一步**
1. 看 NAS `/var/tmp/hap0py/l1c/work/r{1,2,3}/`：`guest.log` 找 `STALL`、`gap`，`stall.log` 是停顿当场的 `info pic` 和 e1000 寄存器（对照 `BUSY`）。抓取脚本是同目录上层的 `bt/mon.py`、`bt/run.sh`、`bt/guest-init.sh`。
2. 查 28/30 的原因。完整一轮：`bash /var/tmp/hap0py/l1c/watch.sh 110 start`，之后再跑 `watch.sh 80` 看结果。
3. 修好并通过后推送，等 Actions 发布；下载发布包核对 SHA256、大小（≤ 16187392）、文件头，交给用户。
4. 清 NAS：`/var/tmp/hap0py/l1c`、`/var/cache/hap0py/l1c-go`（先 `chmod -R u+w`）、镜像 `l1c-build` `l1c-test` `golang:1.26` `koalaman/shellcheck:stable` `rhysd/actionlint:latest` 及本次构建缓存、推送后的本地检出。
5. 推 Signal。

**坑**：推送 `test/`、`scripts/` 会触发云编译并取消正在跑的那次；NAS 上 `docker build` 必须 `--network host`；测试脚本里不许有重启、关机命令；`/var/tmp/hap0py/l1c/dist/` 是旧的试编版，不要交付。
