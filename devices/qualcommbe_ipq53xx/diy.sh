#!/bin/bash

shopt -s extglob

rm -rf target/linux/generic target/linux/qualcommbe package/kernel package/firmware package/boot

git_clone_path main https://github.com/openwrt/openwrt package/kernel

rm -rf package/kernel/mac80211
git_clone_path master https://github.com/coolsnowwolf/lede  target/linux/generic target/linux/qualcommbe package/boot package/firmware package/kernel/mac80211 package/kernel/rtl837x
# 24.10 kernel 6.6.159: 751-01 Hunk#29 上下文用 dev，lede STABLE 版用 eth，修正锚点避免 kernel-headers 补丁失败
sed -i 's/mtk_handle_irq_rx(eth->irq\[2\], eth);/mtk_handle_irq_rx(eth->irq[2], dev);/' target/linux/generic/backport-6.6/751-01-STABLE-net-ethernet-mediatek-split-tx-and-rx-fields-in-mtk_.patch
rm package/kernel/mac80211/patches-qualcommbe/build/160-backports-sockaddr_unsized-is-in-6.18.57.patch

wget -N https://github.com/coolsnowwolf/lede/raw/refs/heads/master/include/kernel-6.18 -P target/linux/generic/

wget -N https://github.com/openwrt/openwrt/raw/refs/heads/main/include/kernel.mk -P include/

wget -N https://github.com/openwrt/openwrt/raw/refs/heads/main/include/netfilter.mk -P include/

rm -rf package/feeds/kiddin9/{quectel_QMI_WWAN,simcom_QMI_WWAN,fibocom_QMI_WWAN,quectel_MHI,rkp-ipid} package/feeds/packages/{v4l2loopback,libpfring,xtables-addons}