# 优酷路由宝 YK-L1c：老毛子 + sing-box（TUN 全局代理）

自动跟上游编译：老毛子跟 [nilabsent/padavan-ng](https://github.com/nilabsent/padavan-ng)，代理核心跟 [sing-box](https://github.com/SagerNet/sing-box) 正式版。每天查一次，任一边有更新就重编；发布前先在 QEMU 里当路由器跑一遍代理。

**只能刷 YK-L1c（MT7620A，16 MB 闪存，128 MB 内存，只有 2.4G）。** 32 MB 的 YK-L1 分区不同，不能刷。真机上从 hiboy 版网页刷入成功（2026-12-31），代理还没在真机上试过。

## 刷机

1. 要先有 [Breed](https://breed.hackpascal.net/) 之类的不死引导，原厂引导不认老毛子固件。Breed 官网里优酷 MT7620 的是 `breed-mt7620-youku-yk1.bin`。
2. 进 Breed，备份整片闪存；`Factory` 分区里是无线校准和 MAC，丢了找不回。
3. 发布页下载 `YK-L1c-*.trx`（不带 `from-hiboy` 的那个），核对 `SHA256SUMS`。
4. Breed「固件更新」只勾固件，选这个文件，闪存布局用公版（起点 `0x50000`）。
5. 从别的固件换过来，刷完在老毛子里恢复一次出厂设置；在那之前地址和密码还是原来固件的。已经是本固件的，直接在「系统管理 → 固件升级」里升级，设置保留。

**路由器上已经是 hiboy 版老毛子**（型号显示 `RT-N14U-GPIO`）：不用进 Breed，在它的「系统管理 → 固件升级」里传 `YK-L1c-*-from-hiboy.trx`，再做第 5 步。普通的 `.trx` 会报「升级固件失败」：它只认自己的型号名，留给固件的分区也小 448 KB。两个文件内容一样，只差文件头里的型号；换过来以后都用普通的那个。hiboy 的固件 L1 和 L1c 通用，型号检查挡不住刷错，32 MB 的 L1 不要传。

默认地址 `192.168.1.1`，账号 `admin` / `admin`，Wi-Fi 密码 `1234567890`。首次登录先改掉。界面语言跟浏览器走，也可以在右上角选「简体中文」。

## 用代理

「高级设置 → 服务 → sing-box」：

1. 在 `config.json` 里把 `proxy` 那一段换成自己的节点。出厂模板是 VLESS + Reality，其他协议照 [sing-box 文档](https://sing-box.sagernet.org/zh/configuration/outbound/) 替换，`tag` 保持 `proxy`。Hysteria 2 是这样：

   ```json
   {
     "type": "hysteria2",
     "tag": "proxy",
     "server": "你的服务器",
     "server_port": 443,
     "password": "密码",
     "tls": { "enabled": true, "server_name": "证书域名" }
   }
   ```

2. 打开开关，应用。约半分钟后刷新页面，「状态」显示运行中就好了。

接上的设备不用任何设置，TCP、UDP、IPv6 和 DNS 都走代理；内网和私有地址直连。

- **只给部分设备用**：「哪些设备走代理」选名单模式。填 IP、网段或 MAC。填 IP 只管 IPv4，设备有 IPv6 时填 MAC。
- **代理断了**：sing-box 意外退出时流量会断开而不是漏出去，5 秒后自动重启；一分钟内连续退出 5 次才停用代理、恢复直连。配置写错时不启动，网络不受影响。
- **日志**：「系统日志」里找 `sing-box` 和 `singbox`。
- **命令行**：`singbox.sh start|stop|restart|status`，配置在 `/etc/storage/singbox/config.json`。
- 网页保存的配置会自动保留；用命令行改的，要再跑 `mtd_storage.sh save`。

配置要求：

- 要有一个 `tun` 入站和一个监听 `127.0.0.1:5335` 的 `direct` 入站（接 DNS），模板里都有。
- 从别处贴来的 `auto_route`、`strict_route`、`gvisor` 会自动改掉：路由由固件接管，内核 3.4 用不了 sing-box 自己那套。
- `route.default_domain_resolver` 不要指向 `local`，那会绕回路由器自己。

支持的出站：VLESS（含 Reality）、VMess、Trojan、Shadowsocks、Hysteria 1/2、TUIC、AnyTLS、ShadowTLS、SOCKS、HTTP。为省空间去掉了 Tor、SSH、Snell、gVisor 和 WireGuard 出站；WireGuard 用老毛子自己的 VPN 客户端，可以和 sing-box 同时开。带 Clash API，可以配面板切节点。

**速度**：MT7620A 是 580 MHz 单核，没有加密指令，加解密全靠软件，代理速度会明显低于直连。选哪种协议差别很大，下面是 QEMU 里量的 CPU 时间，只看相对大小，不是真机速度：

| 出站 | 每条新连接 | 每传 8 MB |
|---|---|---|
| Shadowsocks（chacha20-ietf-poly1305） | 31 ms | 6.3 s |
| Hysteria 2 | 48 ms | 13.0 s |
| VLESS + Reality，不用 Vision，开 `multiplex` | 54 ms | 6.6 s |
| VLESS + Reality + Vision（模板） | 127 ms | 6.6 s |

看网页连接多，Hysteria 2 更顺；下载大文件，Reality 更快。Reality 每条连接都要单独握手，同时开 30 条没问题；150 条时 CPU 来不及握手，会大量超时（QEMU 里三次各成 115、9、122 条），Hysteria 2 没事。`multiplex` 要服务端也是 sing-box 并开启。两样都占便宜的是 Shadowsocks，但它容易被识别。

## 和上游的区别

- L1c 的闪存改回 16 MB。上游这个型号是照 32 MB 的 L1 抄的，设置分区落在闪存之外。
- 加 sing-box、它的网页和开机启动，加简体中文。
- 去掉影音、下载、Samba、FTP、打印机、OpenVPN、IPsec 和其他 DNS / DPI 工具，给 sing-box 腾出约 9 MB。留着 WireGuard、IPv6、USB（FAT / ext4）、HTTPS、SSH、SFTP、curl、zram。

## 目录

| 路径 | 内容 |
|---|---|
| `patches/` | 对上游源码的改动 |
| `scripts/build-singbox.sh` | 裁剪 sing-box，并放宽它的一个 300 毫秒写期限：这颗 CPU 忙时赶不上，Reality + Vision 的连接会随机断 |
| `overlay/` | 新增文件：sing-box 服务脚本、配置模板、网页 |
| `config/` | 功能取舍 |
| `dict/` | 中文界面 |
| `scripts/build.sh` | 编译，只需要 Docker：`bash scripts/build.sh work` |
| `scripts/verify.sh` | 检查大小、分区表和内容，不合格不发布 |
| `scripts/hiboy-image.py` | 换上 hiboy 的型号名，生成 `from-hiboy` 那个文件 |
| `scripts/emulate.sh`、`test/` | QEMU 验证：同版本内核、128 MB 内存、固件自己的程序（网页、防火墙、dnsmasq、sing-box），从一台局域网设备登录网页填配置、测代理、测断流和恢复 |

编译停在 `patches` 说明上游改了同一处；停在 `config/overrides` 说明选项改名；停在大小检查，说明 sing-box 又长大了（现在余 0.4 MB），在 `config/overrides` 里再关一两项，先关 `FS_TOOLS`；`mt76x2_ap` 驱动不能删，2.4G 靠它；发布里没有 `from-hiboy` 文件，说明固件超过了 hiboy 的 15 MB 分区（现在只余约 8 KB），要么同样再关一项，要么走 Breed；停在 QEMU 验证，日志在构建附件 `logs` 里。
