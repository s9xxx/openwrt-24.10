# 设备配方（来自 Kwrt / lede）

本目录保存从 [tvliving/Kwrt](https://github.com/tvliving/Kwrt)（25.12 分支）移植的设备构建配方（38 个平台，233 个文件）。**现已通过 `.github/workflows/build-dev-*.yml` 接入 Actions 独立编译**，不再只是存档。

## 内容
- `devices/<平台>/` — 每个平台一配方，含：
  - `.config` — 该平台的机型/内核/驱动配置片段
  - `diy.sh` — feeds、补丁、主题、iStore、默认 IP 等定制逻辑（Kwrt 专有）
  - `diy/` — 要覆盖到源码树的额外文件（DTS、base-files 等，相对路径）
  - `patches/` — 该平台专用补丁（标准 a/b 格式）
- `common/` — 全平台通用配方（patches、istore-zh.sh、banner 等）

## 与 build 工作流的关系
- `build-*.yml`：主线官方机型分组编译（23 个平台）。
- `build-dev-*.yml`：**本目录 37 个平台的专用编译 workflow**（Actions 里独立显示、可手动触发）。CI 中依次执行：
  1. 把 `devices/common/diy/` 与对应平台 `diy/` 覆盖到临时源码树（DTS 等）
  2. **执行平台 `diy.sh`**：纯文本注入 `filogic.mk` 的 Device 块 / `platform.sh` / `02_network`——这是 Kwrt 特有机型能被 Kconfig 识别的关键，缺这一步会 0 机型可编译
  3. 把 `devices/common/patches/` 与对应平台 `patches/` 用 `patch -p1` 应用
  4. 运行 `devices/common/istore-zh.sh` 树内 vendor iStore + 简体中文
  5. 并入配方 `.config` 的机型/包配置（机型符号中的 `-` 规范化为 `_` 以匹配 Kconfig；有 =y 用精选机型，否则 ALL_PROFILES），按 8 组切片编译
  6. 汇总发布 Release，tag 为 `openwrt-dev-<平台>-<日期>`，同一天更新不重复发布

以上注入**只发生在 CI 临时源码树**，不改动仓库主线源码。平台 `diy.sh` 只做文本替换、默认执行；`devices/common/diy.sh` 含 `git_clone_path` / `wget` 等外部拉取操作，默认不执行，需要时在 workflow_dispatch 勾选 `full_diy`。

所有 workflow 继承主线默认：IPK（`USE_APK=n`）、LuCI + Argon + 简体中文、iStore（闪存 <128M 排除）、ccache 跨运行共享。
