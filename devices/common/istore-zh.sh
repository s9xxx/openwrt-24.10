#!/bin/bash
#=================================================
# 为「闪存 >= 128M」的机型补齐 iStore 软件中心 + 简体中文
#
# 用法：在 openwrt 源码根目录执行（feeds 已 install、devices/common/patches 已打完）
#         bash devices/common/istore-zh.sh
#
# 背景（两个坑，都是静默失败，产物里看不出来）：
#  1) devices/common/patches/luci_mk.patch 把 po/zh_Hans 的 .lmo 和
#     uci-defaults 直接内嵌进 luci-base / luci-app-* 本体，并注释掉
#     luci.mk 里的独立 LuciTranslation 包生成。
#     如果这里再把独立包生成打开，opkg 安装时会 check_data_file_clashes：
#     luci-i18n-*-zh-cn 与本体抢同一批 lmo/uci-defaults，编译直接 Error 255
#     （run 46590095783 / 46601375690）。因此本脚本只保证内嵌翻译路径有效，
#     中文由内嵌翻译 + zzz-zh-cn 默认语言提供，不生成独立语言包。
#  2) feed 里的 luci-app-store 带 @(x86_64||aarch64) 架构约束，
#     在 defconfig 阶段会被 kconfig 静默丢弃，产物里没有 iStore。
#     改成和 lede 同样「树内 vendor + 去掉架构约束」，并加断言防止再次静默丢失。
#
# 注意：<64M NOR 小闪存机型不要调用本脚本（商店会撑爆 image size）。
#=================================================
set -e
TOP="$(pwd)"

# ── 1. 确保不生成独立 luci-i18n-* 包（中文已由 luci_mk.patch 内嵌）──
# 若 luci.mk 里 LuciTranslation 生成行是启用状态，强制注释掉，避免与内嵌翻译
# 抢同名 lmo / uci-defaults（opkg check_data_file_clashes）。
if [ -f feeds/luci/luci.mk ]; then
  if grep -q '^\$(foreach lang,\$(LUCI_LANGUAGES)' feeds/luci/luci.mk; then
    sed -i 's|^\$(foreach lang,\$(LUCI_LANGUAGES)|# $(foreach lang,$(LUCI_LANGUAGES)|' feeds/luci/luci.mk
  fi
  grep -q '^# \$(foreach lang,\$(LUCI_LANGUAGES)' feeds/luci/luci.mk \
    || { echo "::error::feeds/luci/luci.mk 独立语言包生成未禁用"; exit 1; }
  echo "✔ 已禁用独立 luci-i18n-* 包生成（中文由内嵌翻译提供）"
else
  echo "::error::feeds/luci/luci.mk 不存在，feeds 未安装？"
  exit 1
fi

# ── 2. 树内 vendor iStore（只装软件中心，首页用标准 LuCI 概览）──────
tmp="$(mktemp -d)"
trap 'rm -rf "$tmp" 2>/dev/null || true' EXIT
git clone -q --depth 1 --filter=blob:none --sparse \
  https://github.com/kiddin9/op-packages.git "$tmp/repo"
git -C "$tmp/repo" sparse-checkout set \
  luci-app-store taskd luci-lib-taskd luci-lib-xterm

for p in luci-app-store taskd luci-lib-taskd luci-lib-xterm; do
  # 关键：kiddin9 feed 里也有同名包（package/feeds/kiddin9/<p>），
  # 两处同时存在时 kconfig 仍按 feed 那份（带 @(x86_64||aarch64) 约束）定义，
  # 结果还是被静默丢弃 —— 必须先删掉 feed 里的副本，只留树内这份
  rm -rf "package/feeds/kiddin9/$p" "package/feeds/luci/$p" "package/$p"
  cp -a "$tmp/repo/$p" "package/$p"
  [ -f "package/$p/Makefile" ] || { echo "::error::iStore 包缺失: $p"; exit 1; }
done
# 目标均为 aarch64（MT7981/MT7986/MT7988），去掉 x86_64/aarch64 之外一律不许选的约束
sed -i 's#@(x86_64||aarch64) ##' package/luci-app-store/Makefile
echo "✔ iStore 软件中心已 vendor 到 package/"

# ── 3. 默认简体中文（不依赖浏览器 Accept-Language）──────────────────
mkdir -p files/etc/uci-defaults
cat > files/etc/uci-defaults/zzz-zh-cn <<'UCIDEFAULT'
#!/bin/sh
# 默认使用简体中文界面
uci -q set luci.main.lang='zh-cn'
uci -q set luci.languages.zh_cn='简体中文 (Simplified Chinese)'
uci -q commit luci
exit 0
UCIDEFAULT
chmod +x files/etc/uci-defaults/zzz-zh-cn
echo "✔ 已加入默认中文 uci-defaults：files/etc/uci-defaults/zzz-zh-cn"
exit 0
