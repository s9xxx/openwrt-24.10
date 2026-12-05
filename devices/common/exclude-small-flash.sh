#!/bin/bash
#=================================================
# 从 .config 中排除「闪存 < 8M」的机型
#
# 用法（在 openwrt 源码根目录、make defconfig 生成 .config 之后执行）：
#   bash devices/common/exclude-small-flash.sh <target> [subtarget] <config文件>
#
# 背景：
#   全仓库默认预装 LuCI + 中文 + Argon，完整固件约 6MB。4M/8M 小闪存机型
#   （如 ath79-tiny/buffalo_whr-g301n IMAGE_SIZE=3712k、ramips-mt7620/
#   netgear_ex2700 IMAGE_SIZE=3776k）装不下，编译到镜像阶段报
#   "Image file ... is too big: 6xxx > 3xxx" 并导致整轮 world 失败。
#
#   主线 build workflow 为了构建全部机型，会用 sed 把 defconfig 里
#   DEFAULT:=n 的机型强制改成 =y，其中就包括这些小闪存机型。
#   本脚本按 IMAGE_SIZE 自动剔除 <8M 的机型，通用、无需硬编码机型名，
#   与 iStore「≥128M 才注入」的思路一致。
#
# 判定规则：
#   · IMAGE_SIZE < 8m    → 从 .config 里关闭该机型（DEVICE 符号设为 not set）
#   · IMAGE_SIZE >= 8m   → 保留
#   · 无 IMAGE_SIZE      → 保留（eMMC/UBI/大容量机型，通常为 NAND/eMMC）
#
# 机型符号映射（OpenWrt 25.12 multi-profile）：
#   define Device/buffalo_whr-g301n
#     → CONFIG_TARGET_DEVICE_<target>_<sub>_DEVICE_buffalo_whr-g301n=y
#   设备名中的 '-' 必须保留（Kconfig 允许），不转 '_'。
#=================================================
set -euo pipefail

TARGET="${1:-}"
SUBTARGET="${2:-}"
CFG="${3:-.config}"

if [ -z "$TARGET" ] || [ -z "$CFG" ]; then
  echo "用法: bash $0 <target> [subtarget] <config文件>" >&2
  exit 2
fi
[ -f "$CFG" ] || { echo "::error::config 文件不存在: $CFG" >&2; exit 1; }

# 收集该 target 的 image mk 文件：优先 subtarget.mk，否则整个 image 目录
MKS=""
if [ -n "$SUBTARGET" ] && [ -f "target/linux/$TARGET/image/$SUBTARGET.mk" ]; then
  MKS="target/linux/$TARGET/image/$SUBTARGET.mk"
else
  # 用 find 代替 ls：ls 无匹配返回 2，在 set -euo pipefail 下会让赋值语句失败并中断整个步骤
  MKS="$(find target/linux/$TARGET/image -maxdepth 1 -type f -name '*.mk' 2>/dev/null | tr '\n' ' ' || true)"
fi
[ -n "$MKS" ] || { echo "::warning::未找到 target/linux/$TARGET/image/*.mk，跳过小闪存排除"; exit 0; }

python3 - "$TARGET" "$SUBTARGET" "$CFG" $MKS <<'PY'
import re, sys

target, subtarget, cfg = sys.argv[1], sys.argv[2], sys.argv[3]
mks = sys.argv[4:]
MIN_KB = 8 * 1024   # 8M

# 解析 define Device/<name> ... endef，提取 IMAGE_SIZE
DEFINE_RE = re.compile(r'^define Device/([A-Za-z0-9_.\-]+)\s*$')
ENDEF_RE  = re.compile(r'^endef\s*$')
SIZE_RE   = re.compile(r'IMAGE_SIZE\s*:?=\s*(\d+)\s*([kKmMgG]?)\s*$', re.M)

def size_kb(v, unit):
    unit = unit.lower()
    n = int(v)
    return n * {'': 1, 'k': 1, 'm': 1024, 'g': 1024*1024}[unit]

small = set()
for mk in mks:
    try:
        text = open(mk, encoding='utf-8', errors='replace').read()
    except OSError:
        continue
    lines = text.splitlines()
    i = 0
    while i < len(lines):
        m = DEFINE_RE.match(lines[i])
        if not m:
            i += 1
            continue
        name = m.group(1)
        block = [lines[i]]
        i += 1
        while i < len(lines) and not ENDEF_RE.match(lines[i]):
            block.append(lines[i])
            i += 1
        i += 1  # 跳过 endef
        body = '\n'.join(block)
        sm = SIZE_RE.search(body)
        if sm:
            kb = size_kb(sm.group(1), sm.group(2))
            if kb < MIN_KB:
                small.add(name)

if not small:
    print('>>> 小闪存排除: 无 <8M 机型，无需处理')
    sys.exit(0)

# Kconfig 符号前缀：多机型用 CONFIG_TARGET_DEVICE_<target>_<sub>_DEVICE_<name>
# 部分老 target 用 CONFIG_TARGET_<target>_<sub>_DEVICE_<name>，两种都尝试
prefixes = []
if subtarget:
    prefixes.append(f'CONFIG_TARGET_DEVICE_{target}_{subtarget}_DEVICE_')
    prefixes.append(f'CONFIG_TARGET_{target}_{subtarget}_DEVICE_')
else:
    prefixes.append(f'CONFIG_TARGET_DEVICE_{target}_DEVICE_')
    prefixes.append(f'CONFIG_TARGET_{target}_DEVICE_')

cfg_lines = open(cfg, encoding='utf-8', errors='replace').read().split('\n')
out = []
closed = []
for line in cfg_lines:
    hit = False
    if '=y' in line:
        sym = line.split('=')[0]
        for pre in prefixes:
            if sym.startswith(pre):
                name = sym[len(pre):]
                if name in small:
                    out.append(f'# {sym} is not set')
                    closed.append(sym)
                    hit = True
                    break
    if not hit:
        out.append(line)

open(cfg, 'w', encoding='utf-8', newline='\n').write('\n'.join(out))
print(f'>>> 小闪存排除: 关闭 {len(closed)} 个 <8M 机型')
if closed:
    print('    ' + ' '.join(s[:70] for s in closed[:8]))
PY
