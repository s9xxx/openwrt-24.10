#!/bin/bash
#=================================================
# 全仓库通用：LuCI 首页 / NetworkGuide / iStore 中文化
#
# 由 .github/actions/common-setup/action.yml 调用，所有 build-* workflow 都会执行。
# 背景：
#  1) quickstart 的 Vue 语言来自 luci.i18n.translate("quickstart_vue_lang")，
#     kiddin9 的词条在 po/zh-cn/quickstart.po；独立 luci-i18n-* 包被禁用后
#     该词条缺失，vue_lang() 回退到 en，首页/NetworkGuide 变英文。
#  2) NetworkGuide 菜单标题同样依赖该包的 zh-cn 词条，缺失时显示英文。
#  3) iStore 首页快捷入口未加入 quickstart 默认启动器。
# 这里做最小、无副作用的构建期文本替换，不改 workflow 触发方式。
#=================================================
set -e

cd "$(pwd)"

# ── 1) 默认语言固定 zh-cn（my-default-settings 默认是 auto，会跟随浏览器英文）──
while IFS= read -r f; do
  sed -i "s/set luci.main.lang='auto'/set luci.main.lang='zh-cn'/" "$f"
done < <(find feeds package -type f -path '*/my-default-settings/files/etc/uci-defaults/*' 2>/dev/null || true)

# ── 2) quickstart 控制器：菜单标题与 Vue 语言回退都改中文 ──
q="$(find feeds package -type f -path '*/luci-app-quickstart/luasrc/controller/quickstart.lua' 2>/dev/null | head -n1 || true)"
if [ -n "$q" ]; then
  sed -i 's/_("NetworkGuide")/"网络向导"/' "$q"
  sed -i 's/lang = "en"/lang = "zh-cn"/' "$q"
  echo "✔ quickstart 控制器已中文化（NetworkGuide / vue_lang）"
else
  echo "::warning::未找到 luci-app-quickstart/controller/quickstart.lua，跳过控制器中文化"
fi

# ── 3) 首页启动器加入 iStore 中文快捷入口 ──
h="$(find feeds package -type f -path '*/luci-app-quickstart/root/etc/quickstart/home-launcher.json' 2>/dev/null | head -n1 || true)"
if [ -n "$h" ]; then
  python3 - "$h" <<'PYEOF'
import json, sys
p = sys.argv[1]
try:
    with open(p, encoding='utf-8') as f:
        d = json.load(f)
except Exception as e:
    print('::warning::home-launcher.json 解析失败: %s' % e)
    sys.exit(0)
v = d.setdefault('value', {})
fav = v.setdefault('favorites', [])
links = v.setdefault('links', [])
lid = 'user-link:istore'
if lid not in fav:
    fav.insert(0, lid)
if not any(x.get('id') == lid for x in links):
    links.insert(0, {
        'id': lid,
        'name': 'iStore 软件中心',
        'url': 'http://localhost/cgi-bin/luci/admin/services/store',
        'glyph': 'store',
    })
with open(p, 'w', encoding='utf-8', newline='\n') as f:
    json.dump(d, f, ensure_ascii=False, separators=(',', ':'))
print('✔ 首页启动器已加入 iStore 软件中心入口')
PYEOF
else
  echo "::warning::未找到 home-launcher.json，跳过 iStore 快捷入口"
fi

# ── 4) 兜底：默认简体中文 uci-default（确保独立语言包禁用后仍为中文）──
mkdir -p files/etc/uci-defaults
cat > files/etc/uci-defaults/zzz-zh-cn <<'UCIDEFAULT'
#!/bin/sh
uci -q set luci.main.lang='zh-cn'
uci -q set luci.languages.zh_cn='简体中文 (Simplified Chinese)'
uci -q commit luci
exit 0
UCIDEFAULT
chmod +x files/etc/uci-defaults/zzz-zh-cn

echo "✔ LuCI 首页 / NetworkGuide / iStore 中文化完成"
