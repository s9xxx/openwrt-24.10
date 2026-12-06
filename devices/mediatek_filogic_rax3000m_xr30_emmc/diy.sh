#!/bin/bash
# CMCC RAX3000M / XR30（eMMC 版）机型注入
#
# 沿用 24.10 上游 FIT external-static-with-rootfs 方案：
#   · sysupgrade.itb = append-kernel + fit(gzip dtb + rootfs) + metadata
#   · eMMC 产物：emmc-gpt.bin / emmc-preloader.bin / emmc-bl31-uboot.fip
#   · 不替换 U-Boot，不改动分区布局
# XR30 与 RAX3000M 硬件同源，只改 model 字样、保留 compatible，复用上游 eMMC overlay。
set -e

python3 - <<'PYEOF'
import io

def load(p):
    return io.open(p, encoding='utf-8', newline='').read()

def save(p, s):
    io.open(p, 'w', encoding='utf-8', newline='').write(s)

DTS = 'target/linux/mediatek/dts'
base = load('%s/mt7981b-cmcc-rax3000m.dts' % DTS)
assert 'model = "CMCC RAX3000M";' in base, 'base dts model 锚点异常'
assert 'compatible = "cmcc,rax3000m", "mediatek,mt7981";' in base, 'compatible 锚点异常'

xr = base.replace('model = "CMCC RAX3000M";', 'model = "CMCC XR30";', 1)
assert 'model = "CMCC XR30";' in xr
assert 'compatible = "cmcc,rax3000m", "mediatek,mt7981";' in xr
save('%s/mt7981b-cmcc-xr30-emmc.dts' % DTS, xr)
print('✔ XR30 eMMC dts 已生成（复用 cmcc,rax3000m overlay）')

p = 'target/linux/mediatek/image/filogic.mk'
mk = load(p)

TPL = '''
define Device/%(dev)s
  DEVICE_VENDOR := CMCC
  DEVICE_MODEL := %(model)s
  DEVICE_DTS := %(dts)s
  DEVICE_DTS_OVERLAY := mt7981b-cmcc-rax3000m-emmc
  DEVICE_DTS_DIR := ../dts
  DEVICE_DTC_FLAGS := --pad 4096
  DEVICE_DTS_LOADADDR := 0x43f00000
  DEVICE_PACKAGES := kmod-mt7915e kmod-mt7981-firmware mt7981-wo-firmware kmod-usb3 \\
\te2fsprogs f2fsck mkf2fs
  KERNEL_LOADADDR := 0x44000000
  KERNEL := kernel-bin | gzip
  KERNEL_INITRAMFS := kernel-bin | lzma | \\
\tfit lzma $$(KDIR)/image-$$(firstword $$(DEVICE_DTS)).dtb with-initrd | pad-to 64k
  KERNEL_INITRAMFS_SUFFIX := -recovery.itb
  KERNEL_IN_UBI := 1
  UBOOTENV_IN_UBI := 1
  IMAGES := sysupgrade.itb
  IMAGE_SIZE := $$(shell expr 64 + $$(CONFIG_TARGET_ROOTFS_PARTSIZE))m
  IMAGE/sysupgrade.itb := append-kernel | \\
\t fit gzip $$(KDIR)/image-$$(firstword $$(DEVICE_DTS)).dtb external-static-with-rootfs | \\
\t pad-rootfs | append-metadata
  ARTIFACTS := emmc-gpt.bin emmc-preloader.bin emmc-bl31-uboot.fip
  ARTIFACT/emmc-gpt.bin := mt798x-gpt emmc
  ARTIFACT/emmc-preloader.bin := mt7981-bl2 emmc-ddr4
  ARTIFACT/emmc-bl31-uboot.fip := mt7981-bl31-uboot cmcc_rax3000m-emmc
  SUPPORTED_DEVICES += cmcc,rax3000m
endef
TARGET_DEVICES += %(dev)s
'''

devices = [
    dict(dev='cmcc_rax3000m_emmc', model='RAX3000M', dts='mt7981b-cmcc-rax3000m'),
    dict(dev='cmcc_xr30_emmc', model='XR30', dts='mt7981b-cmcc-xr30-emmc'),
]

for d in devices:
    if 'define Device/%s\n' % d['dev'] in mk:
        print('filogic.mk: %s 已存在，跳过' % d['dev'])
        continue
    mk += TPL % d
    print('filogic.mk: 已追加 %s' % d['dev'])

save(p, mk)

final = load(p)
for d in devices:
    assert 'define Device/%s\n' % d['dev'] in final, 'filogic.mk 缺少 %s' % d['dev']
    assert 'DEVICE_DTS_OVERLAY := mt7981b-cmcc-rax3000m-emmc\n' in final, 'eMMC overlay 缺失'
    assert 'ARTIFACT/emmc-bl31-uboot.fip :=' in final, 'eMMC FIP 产物缺失'
print('✔ filogic.mk 校验通过（eMMC 双机型）')
PYEOF

# WiFi 双保险：驱动包必须在设备块里
grep -q 'DEVICE_PACKAGES := kmod-mt7915e kmod-mt7981-firmware mt7981-wo-firmware' \
  target/linux/mediatek/image/filogic.mk \
  || { echo "::error::filogic.mk 缺 mt76 驱动，WiFi 会失效"; exit 1; }

echo "RAX3000M / XR30 eMMC 注入完成（dts / filogic.mk / eMMC artifacts）"
