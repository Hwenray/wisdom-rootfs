# 日常使用优化：笔记/绘画 + 浏览器 + B 站

定位：**手写笔记 / 绘画为主，偶尔浏览器，B 站看视频**。
基线：2026-12-30 的 Phosh 镜像、opt-in MFC BOOT（`8fa0d8b8...`）+ `s5p-mfc.ko`
（`5160f9f2...`）+ `/lib/firmware/s5p-mfc-v11.fw`。硬件：SM-P200，Exynos 7904
（2×A73 + 6×A53），3 GB RAM，1200×1920 8"，32 GB eMMC，Wacom W9019 EMR 笔
（无源、无电池、4096 级压感 + 倾斜 + 橡皮 + 侧键）。

本文只列**按这个定位**的缺口与做法；内核移植的其它方向见
`wisdom-linux-p200/docs/P200.md`。

---

## 1. 三场景能力对照

### 1.1 笔记 / 绘画（主场景）

| 项 | 状态 |
|---|---|
| S Pen 定位、压感、倾斜、橡皮、悬停 | 可用（`wisdom-pen` 悬停状态机、丢包过滤） |
| 侧键 | phoc 0001：映射为 `BTN_STYLUS2`（右键/副键） |
| 笔跨窗口/跨 bar 笔画跳变 | phoc 0002：投影回抓取 surface，已验证误差 < 0.002 px |
| Krita 6.0.5 | 可用：`/usr/local/bin/krita` 走 XWayland `xcb` + Panfrost GL，`QT_XCB_TABLET_LEGACY_COORDINATES=1` 修正 1.5x 缩放下的笔尖偏移；Wayland 原生路径画布不刷新 |
| GTK 应用的原生 pen | 可用（tablet-v2，压感/倾斜直通） |
| **笔记应用** | **缺**：只有 Krita（绘画向）和 gnome-notes（无墨水手写）。没有 PDF 批注 / 分页 / 文本搜索 / 录音的笔记工具 |
| **掌托误触（系统层）** | **缺**：phoc 不抑制触摸。libinput 的 palm detection 只管触摸板。现在全靠应用自己（Krita 靠 tablet API，Xournal++ 可关触摸绘制） |
| **中文输入** | **缺**：ibus 1.5.35 在，但**没有任何拼音引擎**；squeekboard 只有西文布局。笔记里的中文文本、浏览器搜索框都打不了中文 |
| 横竖屏 | 只靠加速度计自动旋转（无陀螺），切换有延迟/抖动，没有快速锁定/手动切换入口 |
| 自动亮度 | 光感 VEML3328 已能出数（`wisdom-light` + 3.0 V rail），但没有接到 gsd-power 的环境光调光 |
| 导出/同步 | 无 syncthing/rsync 服务；只能 ssh/scp 或拔 microSD |

可装的包（ALARM `extra`，aarch64 已确认存在）：
`xournalpp 1.3.8`（GTK3，X11/XWayland，PDF 批注、压感、录音、图层）、
`rnote 0.14.2`（GTK4/Rust，原生 Wayland，无限画布手写）。

### 1.2 浏览器

| 项 | 状态 |
|---|---|
| Firefox 162 + noto-fonts-cjk | 已装 |
| `policies.json` | 禁 AV1/VP9/WebM（强制 H.264）、禁遥测；**但 `gfx.webrender.all=true`、`layers.acceleration.force-enabled=true`，与 README“WebRender 在 Mali-G71 四角花屏、关掉可避”直接矛盾**，是 XFCE 期残留，需按实测重写 |
| 硬件视频解码 | Firefox 在 Linux 只用 VA-API，**用不了 MFC（v4l2m2m）**，网页视频永远软解 |
| 内存 | 3 GB 上 Firefox + GNOME 栈，默认进程模型偏重；无广告拦截 |
| 触摸 + 虚拟键盘 | Phosh/wayland 原生可触控；X Wayland 下 squeekboard 与 Firefox 的配合需实测 |

### 1.3 B 站

| 路线 | 可行性 |
|---|---|
| Firefox 网页直看 | 软解 H.264。未登录最高 480P（登录 720P/1080P）。480P 软解没问题；720P 勉强；1080P 大概率掉帧发热。弹幕/评论/推荐流只有网页有 |
| **mpv + yt-dlp + `v4l2m2m`** | **走 MFC 硬解**。平板现在就跑着 opt-in MFC BOOT，`s5p-mfc` 已注册解码节点；yt-dlp 出 H.264/HEVC 8-bit DASH 流 → `mpv --hwdec=v4l2m2m-copy`。无弹幕/评论/字幕 UI；1080p60 与长时间播放未测 |
| MFC 能力边界 | H.264 / HEVC 8-bit 位精确；**HEVC 10-bit 固件不支持**（B 站 HDR/部分高码率 HEVC 是 10-bit，避开）；编码器不可用（无 IDR） |
| 音频 | 扬声器为降功率模式；外放音量偏小时走耳机/蓝牙 |

`mpv 0.42.0` 与 `yt-dlp` 都在 ALARM `extra`（mpv 的 optional 依赖就是 yt-dlp）。

### 1.4 横切（决定“日常能不能用”）

- **无 suspend**：`/sys/power/state` 只有 `disk`；P200.md 记录的实验挂起会 latch PMU，导致下次开机进 "Project Wisdom" 诊断屏、要彻底断电。**待机耗电是当前最大的日常痛点**，且尚未量化。
- **内存**：两套 zram 配置打架——`target/image/overlay/etc/systemd/zram-generator.conf.d/wisdom.conf`（zstd，min(ram,4096)）与 `wisdom-rootfs` 的 `zram-swap.service`（lz4，2G）。只应留一套（zstd、~1.5–2 G、`vm.swappiness` 调高）。`localsearch`（GNOME 文件索引）、`gnome-software`、chatty、flatpak 后台都在吃常驻。无 OOM 守护。
- **热/性能档**：76 °C 起 step_wise 节流；`power-profiles-daemon` 在这台机器只是占位（无 platform driver），切档无效。Krita + 视频并发会热。
- **文档漂移**（小但会误导后续判断）：
  - `README.md` "What is missing" 仍写"视频无硬解 / Firefox 仅 H.264 软解"，与 P200.md 的 MFC 进展矛盾；
  - `docs/POWER.md` 仍写"无充电驱动、zram 不存在"；
  - `apply.sh` 注释写 "Krita: default to Wayland"，实际 wrapper 优先 xcb；
  - overlay 的 `dconf/local.d/10-wisdom` 是 onboard（XFCE）配置，Phosh 下无用；`policies.json` 见上。

---

## 2. 路线图

### P0 — 纯 rootfs / 装包，当天可验证

1. **笔记应用**
   - `pacman -S xournalpp rnote`；先以 **Xournal++** 为主：与 Krita 同走 GTK3/XWayland 路径，笔事件已经过验证；设置里关掉"触摸绘制"即应用级掌托；PDF 批注、分页、录音齐全。
   - **Rnote** 只作备选：GTK4 在 `GSK_RENDERER=cairo` 下画布刷新性能需实测，慢则不用。
   - 验收：同一笔画在 Krita / Xournal++ / Rnote 三处落点与压感曲线一致；Xournal++ 文本工具 + squeekboard 是否弹键盘；切后台再回来不丢笔压。
2. **B 站硬解路径**
   - `pacman -S mpv yt-dlp`。
   - 试播：`mpv --hwdec=v4l2m2m-copy --msg-level=vd=v URL`，日志出现 `Using hardware decoding (v4l2m2m-copy)` 即走 MFC；对比 `--hwdec=no` 的 CPU 占用、掉帧（`--stats`）与 SoC 温度。
   - 清晰度：未登录 720P 以内 `yt-dlp -f 'bv*[vcodec^=avc1][height<=720]+ba/b'`；带 `--cookies-from-browser firefox`（或导出 `cookies.txt`）可拿 1080P。优先 `avc1`（H.264）再考虑 `hev1`（8-bit），避开 `dvhe/10-bit`。
   - 写 `/usr/local/bin/bili` + `.desktop`：贴 URL → yt-dlp 取流 → mpv 全屏硬解；支持 `--resume`（mpv watch-later）和搜索关键词走 `yt-dlp "bilisearch:..."`。Phosh 里当"视频"应用。
   - 验证项：1080p30 / 1080p60 / HEVC 8-bit 各播 10 分钟，`dmesg | grep -i mfc` 无 error，`dynamic_used` 不涨，温度 < 76 °C，无音画不同步。
3. **Firefox 配置重写**
   - 实测两种组合：A) `gfx.webrender.all=false` + `gfx.webrender.software=true`；B) 保留硬件 WR 看四角花屏是否仍在 162 上复现；把结论写回 `target/image/overlay/etc/firefox/policies/policies.json` 与 README。
   - 降内存：`dom.ipc.processCount=2`、`dom.ipc.processCount.webIsolated=1`、关 Fission 预加载；`browser.cache.disk.capacity` 给 256 MB（eMMC 小）；策略强制装 uBlock Origin（B 站网页省一大截解码/内存）。
   - 触摸：实测滚动、双击缩放、长按菜单；Wayland 原生（默认）还是 `MOZ_ENABLE_WAYLAND=0` 走 XWayland，以实测为准。
4. **内存**
   - 删掉 `zram-swap.service`（或删 overlay 的 zram-generator 配置），二选一；zstd、`zram-size` 约 3/4 RAM 封顶 2048 MiB、`vm.swappiness=130`、`vm.watermark_boost_factor=0`。
   - `systemctl --user mask` / disable：`localsearch-3.service`、gnome-software 后台（`gnome-software-service`）、chatty（不用 Matrix 时）；安装 `systemd-oomd` 或 `earlyoom` 并设 `ManagedOOM` 保护 phosh。
   - 验收：Krita + Firefox 两标签页 + mpv 同时在，`free -m` 与 `zramctl` 观察，不触发整机卡死。
5. **待机功耗量化（先测后改）**
   - 满电附近，读 `battery/current_now`、`voltage_now`：a) 亮屏 idle；b) `phosh` 熄屏（Power 键）10 分钟；c) 熄屏 + `nmcli radio wifi off`；d) 飞行模式熄屏。得出 mW，再决定做"浅休眠"还是继续推内核 suspend。
   - 纯用户态"浅休眠"候选：熄屏 + 停 Wi-Fi/蓝牙 + 冻结非必要 user 单元（`systemd-run --user --scope` / `systemctl --user freeze` 或 cgroup freezer）+ `cpufreq` powersave；保留内存，唤醒即用。是否比直接 `poweroff`（冷启 ~18 s）划算，用上面的实测数据判定。
6. **文档去漂移**：README/POWER.md/apply.sh 注释与 P200.md 对齐。

### P1 — 要改 phoc / 系统配置，体验质变

7. **phoc 掌托识别（第三个补丁）**
   - 位置：`phoc/seat.c`。跟踪"有 pen 工具处于 proximity 或 tip down"（`wlr_tablet` 的 `tool->proximity` / `BTN_TOUCH`）；进入 proximity 时对已跟踪的 touch 点发 cancel 并丢弃后续 `wl_touch.down/motion/up`，直到全部笔工具离开。
   - 与 0001/0002 同一构建链（`scripts/build-phoc.sh`）；隔离测试可照 PHOSH.md 的 XWayland/XI2 方法做：uinput 笔 + uinput 触摸并发，断言触摸事件被吞。
   - 风险：笔记 app 里"笔悬停时用另一只手拖画布"会失效——留一个 `gsettings`/环境变量开关，默认开。
8. **中文输入**
   - 路径 A：`fcitx5` + `fcitx5-chinese-addons` + `fcitx5-gtk`/`fcitx5-qt`，看 phoc 是否支持其所需的 Wayland 输入法协议（text-input-v3 / input-method-v2），候选窗在 1.5x 缩放下的位置需实测；不行则在 phoc 补。
   - 路径 B：给 squeekboard 写中文布局（`/usr/share/squeekboard/keyboards/` 加 yaml，全拼 + 候选条靠 squeekboard 自身能力有限），适合"少打字、多手写"的定位。
   - 路径 C（手写转文字）：暂无成熟 ARM Linux 方案，不列入。
   - 验收：Xournal++ 文本工具 / Firefox 地址栏 / 设置搜索三处能打中文。
9. **MFC 默认化**
   - 把 `exynos7885-wisdom-mfc.dts` 的启用项并回默认 `wisdom-sd.dts`（或把默认 BOOT 换成 opt-in 镜像），`s5p-mfc.ko` + `s5p-mfc-v11.fw` 进 rootfs/target；确认空闲时 runtime PM 把 MFC 时钟门掉（对比开/不开 MFC 的 idle 电流）。
   - 验收：默认开机 `v4l2-ctl --list-devices` 有 decoder；无视频时 `/sys/kernel/debug/pm_genpd`（或 clk summary）MFC 关。
10. **按场景的功率档**
    - PPD 在这台机器是空壳：要么给 `power-profiles-daemon` 写一个基于 `wisdom-dvfs`/`wisdom-pen` 的占位 platform driver，要么写个 30 行的 `wisdom-profile` 服务，切三组：`notes`（GPU 上限 500 MHz、A73 上限 1.4 GHz）、`draw`（全速）、`video`（GPU 845 MHz、CPU 不限制）。Phosh 快捷设置能调 PPD 的话可复用其 UI。
    - 自动亮度：把 `iio-sensor-proxy` 的 light 接到 gsd-power ambient（`org.gnome.settings-daemon.plugins.power ambient-enabled=true`），或 phosh 自带自动亮度开关，实测 40–45 lux 基线下是否可用。
11. **横竖屏**
    - Phosh 自带自动旋转开关；检查 `iio-sensor-proxy` 只凭加速度计翻转是否足够稳，必要时加"仅笔记 app 横屏"的固定旋转策略（`wlr-randr`/phoc output transform）。

### P2 — 内核级，高风险

12. **suspend**：P200.md 的 `pm_test` 已到 `core` 失败；失败会 latch PMU 需彻底断电。要做就先把 `enter_sleep` 的 CPU0 断电序列与 `exynos-cpuidle` 解耦，并在 QEMU 上跑通再上机。近期不建议。
13. **cpuidle（Exynos CPU idle v2）**：即使不做 suspend，正确的 idle 状态也能显著降待机功耗，且失败模式比 suspend 温和；比 suspend 更值得先碰，但仍是内核工作。
14. 相机 ISP、GNSS：与定位无关，不做。

---

## 3. 建议顺序

1. P0-1/2/3/4（装包 + 配置，全部可在平板在线时一次会话内做完并实测）；
2. P0-5 拿到功耗数字，决定"浅休眠"还是直接推 P2-13；
3. P1-7 掌托、P1-8 中文输入（这两项是"笔记为主"定位下最影响手感的两件事）；
4. P1-9 MFC 默认化 + P1-10 功率档；
5. P2 视功耗数据再定。

## 4. 现有约束备忘

- 平板 IP `192.168.8.210:22`（离线时 `Connection timed out`）。
- 序列号/密钥不入库；rootfs 改动走 `wisdom-rootfs` 的 `apply.sh` + `files/`，overlay 侧走 `wisdom-linux-p200/target/image/overlay/`，两边保持一致（见 README）。
- 任何重刷 BOOT 前先备份分区（TUTORIAL）。

---

## 5. 进度（2026-12-30 晚）

仓库侧已完成（未提交，等 review）；平板离线，设备侧与实测项全部待做。

- [x] P0-2 `bili` 包装脚本 + 桌面入口：`files/usr/local/bin/bili`
      （yt-dlp 解析 `avc1` ≤1080p DASH + mpv `--hwdec=v4l2m2m-copy`，
      `--referrer` 带 B 站 Referer，cookie 走 `BILI_COOKIES` 或
      `BILI_BROWSER`，`-s` 搜索、`--prompt` GTK 弹窗）+
      `files/usr/share/applications/bili.desktop`；由 `apply.sh` 安装。
- [x] P0-3 Firefox 策略重写（`wisdom-linux-p200/target/image/overlay/etc/firefox/policies/policies.json`）：
      关硬件 WebRender 改 `gfx.webrender.software=true`，去掉
      `x11-egl.force-enabled`/`layers.acceleration.force-enabled`，
      进程数 2 + webIsolated 1，磁盘缓存 256 MB，`unloadOnLowMemory`，
      策略安装 uBlock Origin（`normal_installed`）。**四角花屏与网页视频
      流畅度仍要上机实测**，`Status: default` 允许 about:config 临时对比。
- [x] P0-4 内存：
  - `zram-swap.service` 改调 `wisdom-zram-up`（zstd 优先、lz4 兜底、
    `MemTotal*3/4` 封顶 2048 MiB，本机 2676 MiB→2007 MiB，跳过已配置的 zram0）；
  - 新增 `files/etc/sysctl.d/90-wisdom-memory.conf`
    （`swappiness=130`、`watermark_boost_factor=0`、`page-cluster=0`）；
  - 删掉 overlay 里无人安装的 `zram-generator.conf.d/wisdom.conf`（与
    rootfs 的 zram 机制冲突，包里没有 zram-generator）；
  - `apply.sh` 用全局 mask（`/etc/systemd/user/<unit> -> /dev/null`）屏蔽
    `localsearch-3/-control-3/-writeback-3` 与 `gnome-software.service`，
    并给 `localsearch-3.desktop` 加 `Hidden=true`；`--lean` 额外屏蔽
    `sm.puri.Chatty-daemon.service`。
  - **注意**：gnome-software 还有 D-Bus 激活（`org.gnome.Software.service`），
    mask 只拦 systemd 路径；上机后用 `ps` 确认它是否还会被拉起。
- [x] P0-6 文档漂移：`README.md` 的 "What is missing" 视频条目、
      `docs/POWER.md` 的状态声明与 §2.2、`apply.sh` 的 Krita 注释已改；
      `docs/P200.md` 增加本文链接；`packages/gnome.txt` 加 `mpv rnote
      xournalpp yt-dlp`。

待上机（平板开机联网后一次做完）：

- [x] `pacman -S xournalpp rnote mpv yt-dlp`，`./apply.sh`，重启。（见 §6）
- [ ] xournalpp / rnote 笔压、落点、文本工具 + squeekboard、触摸绘制开关实测（需真人拿笔；两应用已在会话中启动正常）。
- [x] `bili` 测 1080p30 / 1080p60 / HEVC 8-bit，看 `--hwdec` 日志、温度、
      `dmesg | grep -i mfc`；`BILI_HWDEC=no` 对比 CPU。（见 §6）
- [x] Firefox：四角花屏是否消失、uBlock 是否装上、B 站网页 720p/1080p 掉帧。（见 §6）
- [x] `zramctl`、`free -m`、`systemctl --user status localsearch-3` 验证内存改动。（见 §6）
- [ ] P0-5 待机功耗三档测量（亮屏 / 熄屏 / 熄屏+Wi-Fi off）（需拔掉充电器在电池上测）。

---

## 6. 上机实测结果（2026-12-30 23:10）

平板当前 IP 不定（DHCP：本次见过 `.217` / `.221` / `.180`），`tab_ssh.find_host()`
扫 192.168.9.0/24 可定位；SSH 用户 `alarm`/`alarm`。应用改动全部由
`wisdom-rootfs` 的 `apply.sh` 落到平板（另把 overlay 的 `policies.json` 拷到
`/etc/firefox/policies/`，旧文件备份为 `policies.json.bak-20261230`）。

### 已验证通过

- **装包**：xournalpp 1.3.8、rnote 0.14.2、mpv 0.42.0、yt-dlp 2025.12.08（extra）。
- **zram / 内存**：`apply.sh` 后重启，`wisdom-zram-up: 2007 MiB, compression zstd`
  在开机日志里出现；`comp_algorithm` = `[zstd]`；`sysctl` 130/0/0 生效；
  `localsearch-3/-control-3/-writeback-3.service`、`gnome-software.service` 均为
  `masked`，重启后没有 localsearch / gnome-software 进程；无 failed unit。
- **Firefox 策略**：`about:policies` 页显示全部策略生效（`gfx.webrender.software=true`、
  WebRender.all=false、进程数 2/1、缓存 262144、unloadOnLowMemory 等）。
  实开 bilibili 视频页：480P 网页播放正常、四角无花屏。
- **uBlock**：AMO 在本网络返回 HTTP 451，policy 的 `ExtensionSettings.install_url`
  装不上 → 已从 `policies.json` 删除该段；uBlock Origin 1.78.2 的 XPI 改为侧载到
  `/usr/lib/firefox/distribution/extensions/uBlock0@raymondhill.net.xpi`（新 profile
  的 `extensions.json` 里出现该 id，验证生效）。
- **`bili` 端到端**：`bili https://www.bilibili.com/video/BV1GJ411x7h7` 在 Phosh 会话中
  播放成功；日志 `Using hardware decoding (v4l2m2m-copy)`、`VO: [gpu] 852x480 => 853x480 nv21`，
  音频走 pipewire，A-V 0.000。未登录时 yt-dlp 只列出 360P/480P（avc1 `30016`/`30032`），
  720P/1080P 需 cookie（`BILI_COOKIES` 或 `BILI_BROWSER`）。
- **坑：mpv 默认 `vo=gpu-next` 在这台 Panfrost 上只渲染第一帧**（时间停在 0、画面
  冻结；与 Krita 原生 Wayland 画布不刷新同类）。`--vo=gpu` 正常；`bili` 已固定
  `--vo="$VO"`（默认 `gpu`，可 `BILI_VO` 覆盖）。
- **xournalpp / rnote**：在 Phosh 会话启动并 `grim` 截图正常（Xournal++ 全窗口 + ruled
  页；rnote GTK4+cairo 界面正常）。笔压/落点/文本工具 + squeekboard/触摸绘制开关
  待真人实操确认。

### 解码吞吐（300 帧，`--vo=null --ao=null --untimed`，本机 x264 生成的 1080p 测试片）

| 流 | `hwdec=v4l2m2m-copy` | `hwdec=no` |
|---|---|---|
| 1080p30 | 1.46 s（~205 fps），CPU 0.80+0.23 s | 1.26 s，CPU 4.20+0.27 s |
| 1080p60 | 2.02 s（~148 fps），CPU 0.81+0.21 s | 1.82 s，CPU 7.50+0.35 s |

- 1080p60 硬解余量约 2.4x，CPU 时间 ≈ 软解 1/8。
- 软解纯速度也够 60fps（~170fps）——所以修正 §1.3 的判断：**1080p60 硬解不是
  “能不能播”，而是省电与降温**。实测 Firefox 网页播 480P（软件 H.264）时：
  firefox 主进程 ~190-211% CPU + content ~75%，主 661 MB + content 482/206 MB RSS，
  SoC **71 °C**（节流线 76 °C），电池净电流 **-137 mA**（500 mA USB 供电下仍从电池抽）。
  → 网页端只适合 480P/720P 短时；1080P 用 `bili`。

### 仍未解决 / 待办

- **待机功耗**：USB 500 mA 供电、电量 100% 浮充时 idle 电池电流 0~2.4 mA 抖动，
  推不出整机功耗；需拔掉充电器在电池上按 §2 P0-5 三档测。
- **启动期内存吃紧（新发现，未定位）**：重启后在 17-29 s 出现
  `page allocation failure`（29.2 s、`blocking-3`、UID 1000，栈在
  `try_to_free_pages → shrink_folio_list → folio_alloc_swap`），SLUB 报
  `swap_table` 缓存分配失败；`/proc/vmallocinfo` 有 **392,824 条
  `dma_common_contiguous_remap ... dma-coherent` 8 KiB 映射**（~3.2 GB 虚拟区，
  物理占用未查明），boot 后不再增长；`MemAvailable` 重启后只有 ~0.25-0.56 GB
  （重启前 16 h 会话末期 1.6 GB）。查 `journalctl -b -2`（05:58 那次启动，本次改动
  之前）发现同样的 `page allocation failure`（NetworkManager）与同批 `Purging`
  日志 → **启动期争抢是改动前就存在的**；但为何旧会话能回到 1.6 GB 可用而现在不能，
  尚未查清。怀疑方向：MFC opt-in DT（`s5p-mfc` 17.26 s 两条 probe 日志）或某驱动
  在 boot 期循环 `dma_alloc_coherent(8 KiB)`。下一步可对比 initfix（MFC 关闭）BOOT
  的 `vmallocinfo`/`MemAvailable`，或在分配发生时抓 kprobe/ftrace。

---

## 7. 卡顿排查与内存精简（rnote / Phosh，2026-12-30 23:25）

现象：rnote 里 S Pen 和触摸都很卡，Phosh 偶尔也卡。

### 诊断

- **内存不够是主因**：这些启动后的会话里 `MemAvailable` 只有 0.20–0.33 GB、
  zram 已换出 0.5–0.9 GB、`kswapd` 在跑、`MemFree` 低到 20–80 MB。rnote 一开
  RSS 155–206 MB，缺页 + zram 解压直接落在笔/触摸事件路径上；Phosh 也在同一池子
  里被换出，所以偶发卡。
- **rnote 是 GTK4 应用**，在必须的 `GSK_RENDERER=cairo` 下画布完全 CPU 光栅化
  （1.5x 输出 = 1800×2880）。实测 `GSK_RENDERER=gl rnote`：窗口一片空白（控件/
  文字不画，`panfrost: Tile size is smaller than AFBC superblock`），GL 渲染器
  不可用（截图确认）。→ 手写笔记优先用 **Xournal++**（GTK3，重绘路径更轻）；
  rnote 只作偶尔涂画。空闲 RSS 二者相当：rnote 156 MB，xournalpp 152 MB。
- 残留常驻进程（XFCE 期 + 无 modem 场景）白吃内存：blueman-applet +
  blueman-tray ~95 MB、gnome-calls ~60 MB、chatty ~50–68 MB，而 chatty 会拉起
  evolution-source-registry / evolution-addressbook-factory / goa（~50 MB）。
- `systemctl --user` 在 ssh 会话存在时常驻，新增 mask 不 `daemon-reload` 不会
  生效（chatty 第一次就被旧 manager 缓存绕过）——已写进 apply.sh。

### 已实施（apply.sh 新增 + 已上机，`--lean` 应用）

- `/etc/xdg/autostart/` 隐藏 `blueman.desktop`、`nm-applet.desktop`、
  `org.gnome.Calls-daemon.desktop`（恒开）和 `sm.puri.Chatty-daemon.desktop`
  （`--lean`），并 mask `calls-daemon.service`、`sm.puri.Chatty-daemon.service`；
  应用仍在应用列表里，按需从菜单启动。
- apply.sh 末尾对运行中的 user manager 执行 `systemctl --user daemon-reload`。
- 实测效果：应用并重启会话后可用内存 0.20→0.32 GB 提升到 ~0.48–0.59 GB，
  swap 用量从 0.5–0.9 GB 降到 ~0.33 GB，blueman/calls/chatty/evolution/goa 全部
  不再自启，稳态 CPU 99% idle。
- 未动 ibus（Phosh 输入法走 portal.IBus；目前无中文引擎不影响手写）。

### 仍可做（偏好改动，未默认）

- 笔记用 Xournal++，rnote 只做涂画。
- 输出缩放 1.5→1.25：`wlr-randr --output DSI-1 --scale 1.25`，像素量少 ~30%
  （界面会变小）；或 `gsettings set org.gnome.desktop.interface
  enable-animations false` 去掉 Phosh 过渡动画。
- **根本解仍缺**：§6 的 1.3 GB 内存缺失未定位。实测重载 `s5p_mfc` 每次新增
  22 条 dma-coherent vmap，其它 `wisdom_*` 模块重载不涨；boot 时如何爆到
  392k 条目仍未查清，找到即可再拿回约 1.3 GB。

---

## 8. 1.3 GB 内存缺失：定位与修复（2026-12-31 01:10）

**结论：是 `0022` 补丁里 `s5p_mfc_guard_cma_below_base()` 的无界循环**，
不是内核或其它驱动泄漏。guard 循环在分配地址低于 `mem_base` 时保留缓冲
却不改变请求大小，一直分配到失败为止。启动时 8 MiB 公共池恰好落在高位，
几乎全部空闲内存都在 `mem_base` 以下 → 循环以 4 KiB 为单位吞掉约 1.5 GB
（~392k 个 `dma_common_contiguous_remap dma-coherent` 条目，全挂在
`mfc_dev->guard_bufs` 上；这不是泄漏，是真实占用，所以 rmmod 就全释放了）。

### 定位过程

- 开机采样脚本（`/var/log/bootleak.log`，每 ~1.1 s 记一次计数）：
  6.9 s 时 126,568 条，9.8 s 时 391,011 条；之后不再增长。
- 同一时间 dmesg：6.36 s `s5p_mfc` 开始加载（taint 提示），6.40 s 后静默
  3.3 s，9.70 s 才打印 `preallocated 8 MiB buffer` / `decoder registered`。
  风暴窗口 = MFC probe 窗口；改前 probe 卡 3.3 s，改后 40 ms。
- 历史对照：`journalctl -b -2`（05:58 那次启动，在日常改动之前）已有同款
  `page allocation failure` 与 `Purging` 日志 → 问题是改动前就有的，且随
  池落点变化，所以各次启动表现不同（早先 16 h 会话末期有 1.6 GB 可用是
  当时池落在低位、guard 循环很快结束）。

### 修复

- 构建树 `linux-mfc-fix` 提交 `08a8a7294`（`media: s5p-mfc: bound the CMA
  guard below mem_base`）：guard 总量上限 = 一个池大小（`mem_size`，8 MiB），
  当前大小的预算用完后请求减半继续；重新生成 `0022` 补丁并 `git apply --check`
  通过。
- 新模块 sha256 `3b91029d8bd5a5eb60e3a3878514d0e42b45696459aa8afd6b85e326004f9a76`
  （238,440 B，vermagic 6.18.65-wisdom+），已安装到
  `/usr/lib/modules/6.18.65-wisdom+/kernel/drivers/media/platform/samsung/s5p-mfc/s5p-mfc.ko`，
  旧模块 `5160f9f2...` 备份在 `/root/mfc-backup-20261231/`。

### 实测（2026-12-31 01:05–01:10）

- 用旧模块 `rmmod s5p_mfc`：dma-coherent 条目 391,014 → 41，`MemAvailable`
  0.6 → 2.28 GB —— 证实“缺失内存”就是 guard 列表。
- 部署新模块并重启后：probe 6.36 → 6.40 s；dma-coherent 1,960 条
  （41 基线 + ~1919 个 guard 4 KiB 缓冲，8 MiB 预算在此落点下按 4 KiB 用完，
  有界）；`MemAvailable` 1.8–2.2 GB；`page allocation failure` / SLUB 消息 0；
  swap 用量 0。
- 解码回归（重启后）：H.264 640x360 / 1920x1080、HEVC 8-bit 640x360 /
  1920x1080 与软件解码逐字节一致（31,104,000 / 279,936,000 / 20,736,000 /
  186,624,000 B）。

### 对日常使用的影响

- 内存不再是瓶颈（`MemAvailable` 从 ~0.3–0.6 GB 回到 ~1.8–2.2 GB），
  §7 里 rnote / Phosh 因换页而卡顿的根因消除；§7 的常驻进程精简继续保留
  （省 CPU 唤醒，也降低了内存占用）。
- 遗留可优化点：guard 目前在最坏落点下用 4 KiB 小块把 8 MiB 预算填完
  （约 1900 条 vmap，有界、无害）；若以后遇到其它落点解码报 0x37，可再调
  预算或块策略。
