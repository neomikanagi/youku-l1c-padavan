#!/usr/bin/env bash
# kernel.sh <upstream-tree> <out-dir>: the router's own kernel source, built for the
# MIPS Malta board that QEMU emulates, with the router's network options built in.
# Runs inside the build container, after the firmware (it reads trunk/linux-3.4.x/.config).
set -euo pipefail
UP=${1:?} OUT=${2:?}
K=$OUT/linux
CROSS=$UP/toolchain/out/bin/mipsel-linux-uclibc-
router=$UP/trunk/linux-3.4.x/.config
[ -s "$router" ] || { echo "no router kernel config"; exit 1; }
if [ ! -d "$K" ]; then
    mkdir -p "$K"
    git -C "$UP" archive HEAD:trunk/linux-3.4.x | tar -x -C "$K"
fi
m() { make -C "$K" ARCH=mips CROSS_COMPILE="$CROSS" "$@"; }
# The router's nvram driver, on memory instead of a flash partition.
sed -i '/depends on MTD_RALINK/d' "$K/drivers/nvram/Kconfig"
grep -q ramflash "$K/drivers/nvram/Makefile" || echo 'obj-y += ramflash.o' >> "$K/drivers/nvram/Makefile"
cat > "$K/drivers/nvram/ramflash.c" <<'C'
#include <linux/kernel.h>
#include <linux/string.h>
static unsigned char flash[0x10000];
int ra_mtd_read_nm(char *name, loff_t from, size_t len, u_char *buf)
{
	if (from + len > sizeof(flash))
		return -1;
	memcpy(buf, flash + from, len);
	return 0;
}
int ra_mtd_write_nm(char *name, loff_t to, size_t len, const u_char *buf)
{
	if (to + len > sizeof(flash))
		return -1;
	memcpy(flash + to, buf, len);
	return 0;
}
C
# Upstream turned the MIPS interrupt controller code into MediaTek's. The emulated
# board has none, so leave it out.
sed -i '/^config MIPS_MALTA$/,/^config /{/select \(IRQ\|CSRC\)_GIC/d}' "$K/arch/mips/Kconfig"
grep -q nogic "$K/arch/mips/mti-malta/Makefile" || echo 'obj-y += nogic.o' >> "$K/arch/mips/mti-malta/Makefile"
sed -i 's/\bfw_getcmdline\b/prom_getcmdline/' "$K"/arch/mips/mti-malta/*.c
cat > "$K/arch/mips/mti-malta/nogic.c" <<'C'
unsigned int gic_present, gic_frequency, gic_irq_base;
void gic_init(void) { }
void gic_irq_dispatch(void) { }
C
# QEMU 10 sometimes loses an interrupt between the board's controller and the CPU: the
# controller shows it pending and unmasked, the CPU's Cause register does not have it, and the
# network stands still until some other device interrupts. Writing the controller's mask makes
# QEMU raise the line again.
grep -q kickpic "$K/arch/mips/mti-malta/Makefile" || echo 'obj-y += kickpic.o' >> "$K/arch/mips/mti-malta/Makefile"
cat > "$K/arch/mips/mti-malta/kickpic.c" <<'C'
#include <linux/init.h>
#include <linux/jiffies.h>
#include <linux/timer.h>
#include <asm/i8259.h>
#include <asm/io.h>
static void kick(unsigned long unused);
static DEFINE_TIMER(timer, kick, 0, 0);
static void kick(unsigned long unused)
{
	unsigned long flags;
	raw_spin_lock_irqsave(&i8259A_lock, flags);
	outb(inb(PIC_MASTER_IMR), PIC_MASTER_IMR);
	raw_spin_unlock_irqrestore(&i8259A_lock, flags);
	mod_timer(&timer, jiffies + HZ / 20);
}
static int __init kick_init(void)
{
	kick(0);
	return 0;
}
late_initcall(kick_init);
C
# Upstream dropped the one feature flag the e1000 driver names.
grep -q 'define NETIF_F_RXFCS' "$K/drivers/net/ethernet/intel/e1000/e1000.h" \
    || sed -i '0,/^#include/s//#define NETIF_F_RXFCS 0\n#include/' "$K/drivers/net/ethernet/intel/e1000/e1000.h"
# A real Malta's boot loader makes the PCI interrupts level-triggered, as the drivers expect.
F="$K/arch/mips/pci/fixup-malta.c"
grep -q 0x4d0 "$F" || sed -i '0,/^\t\/\* Done by YAMON 2.00 onwards \*\//s||\tfor (i = PCIA; i <= PCIA + 3; i++)\n\t\tif (pci_irq[i])\n\t\t\toutb(inb(0x4d0 + pci_irq[i] / 8) \| 1 << (pci_irq[i] % 8), 0x4d0 + pci_irq[i] / 8);\n\n&|' "$F"
grep -q 0x4d0 "$F"
m malta_defconfig > /dev/null
# Network stack as on the router, modules built in.
grep -E '^CONFIG_(NET|NETFILTER|NF|IP|IP6|IPV6|INET|INET6|BRIDGE|VLAN|TUN|SQUASHFS|XZ|XFRM|NAT|DNS)[A-Z0-9_]*=' "$router" \
    | grep -vE 'RALINK|_IMQ|FP_SMB|RA_|NET_VENDOR|NETDEV_1000|NET_ETHERNET|WIRELESS|VENDOR_RALINK' \
    | sed -E 's/=m$/=y/' > "$OUT/router-net"
cat >> "$OUT/router-net" <<'C'
CONFIG_CPU_LITTLE_ENDIAN=y
CONFIG_CPU_MIPS32_R2=y
CONFIG_HZ_250=y
CONFIG_PREEMPT_NONE=y
CONFIG_NET_VENDOR_INTEL=y
CONFIG_E1000=y
CONFIG_SCSI=y
CONFIG_BLK_DEV_SD=y
CONFIG_ATA=y
CONFIG_ATA_SFF=y
CONFIG_ATA_BMDMA=y
CONFIG_ATA_PIIX=y
CONFIG_TMPFS=y
CONFIG_DEVTMPFS=y
CONFIG_NAMESPACES=y
CONFIG_NET_NS=y
CONFIG_VETH=y
CONFIG_MTD=y
CONFIG_ASUS_NVRAM_API=y
CONFIG_SERIAL_8250=y
CONFIG_SERIAL_8250_CONSOLE=y
C
while IFS='=' read -r k v; do
    [ -n "$k" ] || continue
    sed -i -E "/^(# )?$k(=| is not set)/d" "$K/.config"
    echo "$k=$v" >> "$K/.config"
done < "$OUT/router-net"
# MediaTek's own hardware, on by default in this tree; and like the router, no tickless idle.
for k in MTD_RALINK RALINK_GPIO NO_HZ; do
    sed -i "/^CONFIG_$k=/d" "$K/.config"
    echo "# CONFIG_$k is not set" >> "$K/.config"
done
sed -i -E 's/^CONFIG_CPU_BIG_ENDIAN=y/# CONFIG_CPU_BIG_ENDIAN is not set/; s/^CONFIG_CPU_MIPS32_R1=y/# CONFIG_CPU_MIPS32_R1 is not set/; s/^CONFIG_HZ_100=y/# CONFIG_HZ_100 is not set/' "$K/.config"
(yes '' || true) | m oldconfig > "$OUT/oldconfig.log" 2>&1 || true
for need in CONFIG_TUN CONFIG_NETFILTER_XT_TARGET_MARK CONFIG_IP_MULTIPLE_TABLES CONFIG_IP6_NF_MANGLE CONFIG_ASUS_NVRAM_API CONFIG_NET_NS CONFIG_VETH CONFIG_SQUASHFS_XZ CONFIG_E1000 CONFIG_BLK_DEV_SD CONFIG_ATA_PIIX; do
    grep -q "^$need=y" "$K/.config" || { echo "::error::test kernel lost $need"; exit 1; }
done
m -j"$(nproc)" vmlinux
cp "$K/vmlinux" "$OUT/vmlinux"
