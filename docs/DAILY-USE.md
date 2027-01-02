# 日常使用优化：笔记/绘画 + 浏览器 + B 站

定位：**手写笔记 / 绘画为主，偶尔浏览器，B 站看视频**。
硬件：SM-P200，Exynos 7885（2×A73 + 6×A53），3 GB RAM，1200×1920 8"，
32 GB eMMC，Wacom W9019 EMR 笔（无源、无电池、4096 级压感 + 倾斜 + 橡皮 + 侧键）。
2026-12-30 初始基线：Phosh 镜像、opt-in MFC BOOT（`8fa0d8b8...`）+ `s5p-mfc.ko`
（`5160f9f2...`）+ `/lib/firmware/s5p-mfc-v11.fw`；此后已演进为默认 BOOT 内置
MFC（见 §9）与 120 s 自动熄屏（见 §21）。

**阅读顺序**：§0 是当前状态总览；§1–§6 是 2026-12-30 的初始基线与路线图，
保留为历史排查起点；**§7–§21 是 2026-12-31 至 2027-01-02 的实际改动与实测结果，
凡与前文冲突一律以后者为准**。内核移植的其它方向见
`wisdom-linux-p200/docs/P200.md`。

---

## 0. 当前状态总览（2027-01-02）

| 项 | 当前状态 | 详见 |
|---|---|---|
| 内核 / BOOT | `6.18.65-wisdom+ #5`，MFC 固化进默认 DT，initramfs 可恢复脏 ext4 journal 并重试 eMMC probe，不再卡诊断屏 | §9、wisdom-linux-p200 `P200.md` |
| 内存 | MFC guard 无界循环已加 8 MiB 预算上限；`MemAvailable` 由 0.2–0.9 GB 升至 1.5–2.2 GB；zstd zram + `swappiness=130`；屏蔽 localsearch/gnome-software/avahi/geoclue | §7、§8、§21 |
| 中文输入 | fcitx5 拼音 + wvkbd 4 行 Android 风格键盘 + fcitx5-gtk 候选条贴键盘上沿，底部全出血条带与 home pill；Hide/自动弹出/中英切换/Shift/Caps/连删均实测；键盘与笔记手感本轮冻结保留 | §10、§12、§18 |
| S Pen / 掌托 | phoc 0001–0005：非手写 app 笔转触摸回退、手写 app 走 tablet-v2、笔 proximity 期间掌托抑制（与三星原厂一致，不加开关） | §17 |
| 自动亮度 / 旋转 | VEML3328 → `iio-sensor-proxy` → Phosh 9 档分桶（phosh 0005 修复 claim 偶发失效）；LIS2DS12 → Phosh 自动旋转四方向实测 | §14–§16 |
| 相机 | `wisdom-camera`（V4L2 BA10 GRBG，软件双线性去马赛克 + AWB/AE，最近邻预览缩放，~10 fps，JPEG 拍照，前后摄切换）；GNOME Camera/Webcamoid 仍不可用 | §13 |
| B 站 / Firefox | `bili` 用 MFC `v4l2m2m-copy` 播 1080p H.264；画质记忆、播放列表、历史、剪贴板预填 GTK 弹窗、`bilibili://`/`b23.tv` MIME 关联、mpv 触控绑定；Firefox 软 WebRender + 进程/缓存/内存/自动播放/触控策略 + 侧载 uBlock | §6、§20、§22 |
| 场景性能档 | `wisdom-profile`：默认 `notes`（GPU 450 / A73 1352 / A53 1144 MHz）、Krita 自动 `draw`、bili 自动 `video`、应用网格「性能档」手动循环；四档实测 | §19 |
| 待机功耗 | `idle-delay` 0→120 s 自动熄屏（最大收益，熄屏省 ~220 mA）；稳定熄屏 ~110 mA、开屏 ~336 mA；Wi-Fi ~20 mA；软件服务/DVFS ±1 mA；剩余属常开硬件域，不做内核 cpuidle/suspend | §21 |

本轮用户定稿：**键盘维持现状、笔记暂不管、掌托抑制维持始终生效**；已完成
1（待机功耗）、4（场景性能档）、6（B站/浏览器闭环）。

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
| **笔记应用** | **已装**（2026-12-31）：Xournal++ 1.3.8 + rnote 0.14.2。rnote 在 `GSK_RENDERER=cairo` 下 S Pen/触摸卡顿，手写笔记以 **Xournal++** 为主力，Krita 绘画表现不错（§7） |
| **掌托误触（系统层）** | **已做**：phoc 0005 在笔工具 proximity（及离开后 400 ms）内吞掉新的触摸 down，进入 proximity 时取消已按下的触摸；见 §17。与三星原厂「必须移开笔才能触摸」一致，用户确认不加开关 |
| **中文输入** | **已解决**（2026-12-31～2027-01-01）：fcitx5 拼音 + wvkbd 4 行 Android 风格键盘 + fcitx5-gtk 候选条贴键盘上沿，Phosh 搜索框/mousepad 实测上屏；见 §10、§12、§18 |
| 横竖屏 | **已可用**：加速度计（LIS2DS12）→ `iio-sensor-proxy` → Phosh 0.59 自动旋转（四方向，无陀螺）；35° 阈值 + 5° 回差，平放不乱转；快捷设置旋转按钮可锁定/长按切固定，见 §15 |
| 自动亮度 | **已可用**：光感 VEML3328（`wisdom-light`）→ `iio-sensor-proxy` → Phosh 0.59 原生自动亮度（9 档分桶），不用改 rootfs，见 §14 |
| 导出/同步 | 无 syncthing/rsync 服务；只能 ssh/scp 或拔 microSD |

可装的包（ALARM `extra`，aarch64 已确认存在）：
`xournalpp 1.3.8`（GTK3，X11/XWayland，PDF 批注、压感、录音、图层）、
`rnote 0.14.2`（GTK4/Rust，原生 Wayland，无限画布手写）。

### 1.2 浏览器

| 项 | 状态 |
|---|---|
| Firefox 162 + noto-fonts-cjk | 已装 |
| `policies.json` | **已按实测重写**：禁 AV1/VP9/WebM、禁遥测、软 WebRender、进程数 2/1、磁盘缓存 256 MiB + 内存缓存 96 MiB、5 min 标签卸载、`unloadOnLowMemory`、阻止有声自动播放；uBlock Origin 侧载到 `/usr/lib/firefox/distribution/extensions/`（AMO HTTP 451 绕法） |
| 硬件视频解码 | Firefox 在 Linux 只用 VA-API，**用不了 MFC（v4l2m2m）**，网页视频永远软解；1080P 走 `bili`（§6、§20） |
| 内存 | 已限进程/缓存并启用低内存卸载、zstd zram 与后台精简（§7、§20）；`MemAvailable ≈ 1.5 GB` |
| 触摸 + 虚拟键盘 | **已实测**：wvkbd Android 风格布局 + fcitx5-gtk 候选条贴键盘上沿，Phosh/Firefox 类 GTK 应用可触控打字；Qt 应用候选窗仍走 fcitx5-qt 自身窗口 |

### 1.3 B 站

| 路线 | 可行性 |
|---|---|
| Firefox 网页直看 | 软解 H.264。实测 480P 时 firefox 主进程 ~190–211% CPU、SoC 71 °C、电池净电流 -137 mA；仅适合 480P/720P 短时，弹幕/评论/推荐流只有网页有 |
| **mpv + yt-dlp + `v4l2m2m`** | **走 MFC 硬解，默认 BOOT 已固化**（§9）。`/usr/local/bin/bili` 复用 Firefox 登录态取 1080P H.264 DASH 流，`--vo=gpu --hwdec=v4l2m2m-copy`；含画质记忆、播放列表、历史、剪贴板预填弹窗、`bilibili://`/`b23.tv` 关联，播放时自动切 `wisdom-profile video`，见 §20 |
| MFC 能力边界 | H.264 / HEVC 8-bit 位精确；**HEVC 10-bit 固件不支持**（B 站 HDR/部分高码率 HEVC 是 10-bit，避开）；编码器不可用（无 IDR） |
| 音频 | 扬声器为降功率模式；外放音量偏小时走耳机/蓝牙 |

`mpv 0.42.0` 与 `yt-dlp` 都在 ALARM `extra`（mpv 的 optional 依赖就是 yt-dlp）。

### 1.4 横切（决定“日常能不能用”）

- **无 suspend**：`/sys/power/state` 只有 `disk`；P200.md 记录的实验挂起会 latch PMU，导致下次开机进 "Project Wisdom" 诊断屏、要彻底断电（initramfs 现已能从脏 journal 恢复，见 wisdom-linux-p200 `3bf9a2b`）。**待机耗电已在 §21 量化**：120 s 自动熄屏后稳定 ~110 mA，开屏 ~336 mA，剩余属常开硬件域。
- **内存**：已统一为一套 zstd zram（`wisdom-zram-up`，3/4 RAM 封顶 2048 MiB）+ `vm.swappiness=130`；MFC guard 无界循环修复后 `MemAvailable` 恢复 1.5–2.2 GB；屏蔽 localsearch、gnome-software、avahi、geoclue、calls，隐藏 XFCE 托盘 applet（§7、§8、§21）。
- **热/性能档**：76 °C 起 step_wise 节流；`power-profiles-daemon` 无 platform driver 且 Phosh 0.59 不消费其接口，已由 `wisdom-profile` 接管真实 cpufreq/devfreq 上限（默认 `notes`、Krita 自动 `draw`、bili 自动 `video`），见 §19。
- **文档漂移**：上述 README / POWER.md / apply.sh / policies.json 的历史矛盾已逐项消除；`wisdom-linux-p200/docs/POWER.md` 顶部已声明充电与 zram 段落为历史状态、`P200.md` 与 `PROGRESS.md` 已对齐当前默认 BOOT 与 initramfs 恢复策略。

---

## 2. 路线图（2026-12-30 原始计划）

> 以下各项为当时计划，实际落地与验收结论见 §0 总览及 §7–§21；已完成的条目
> 在标题后用 **[已完成]** / **[已定]** 标注，避免与现状冲突。

### P0 — 纯 rootfs / 装包，当天可验证

1. **[已完成] 笔记应用**（Xournal++ 已装为主力、rnote 卡顿作备选，见 §7）
   - `pacman -S xournalpp rnote`；先以 **Xournal++** 为主：与 Krita 同走 GTK3/XWayland 路径，笔事件已经过验证；设置里关掉"触摸绘制"即应用级掌托；PDF 批注、分页、录音齐全。
   - **Rnote** 只作备选：GTK4 在 `GSK_RENDERER=cairo` 下画布刷新性能需实测，慢则不用。
   - 验收：同一笔画在 Krita / Xournal++ / Rnote 三处落点与压感曲线一致；Xournal++ 文本工具 + squeekboard 是否弹键盘；切后台再回来不丢笔压。
2. **[已完成] B 站硬解路径**（`bili` 1080P H.264 实测，含画质记忆/历史/列表/弹窗/性能档联动，见 §6、§20）
   - `pacman -S mpv yt-dlp`。
   - 试播：`mpv --hwdec=v4l2m2m-copy --msg-level=vd=v URL`，日志出现 `Using hardware decoding (v4l2m2m-copy)` 即走 MFC；对比 `--hwdec=no` 的 CPU 占用、掉帧（`--stats`）与 SoC 温度。
   - 清晰度：未登录 720P 以内 `yt-dlp -f 'bv*[vcodec^=avc1][height<=720]+ba/b'`；带 `--cookies-from-browser firefox`（或导出 `cookies.txt`）可拿 1080P。优先 `avc1`（H.264）再考虑 `hev1`（8-bit），避开 `dvhe/10-bit`。
   - 写 `/usr/local/bin/bili` + `.desktop`：贴 URL → yt-dlp 取流 → mpv 全屏硬解；支持 `--resume`（mpv watch-later）和搜索关键词走 `yt-dlp "bilisearch:..."`。Phosh 里当"视频"应用。
   - 验证项：1080p30 / 1080p60 / HEVC 8-bit 各播 10 分钟，`dmesg | grep -i mfc` 无 error，`dynamic_used` 不涨，温度 < 76 °C，无音画不同步。
3. **[已完成] Firefox 配置重写**（软 WebRender + 低内存策略 + uBlock 侧载，见 §1.2、§20）
   - 实测两种组合：A) `gfx.webrender.all=false` + `gfx.webrender.software=true`；B) 保留硬件 WR 看四角花屏是否仍在 162 上复现；把结论写回 `target/image/overlay/etc/firefox/policies/policies.json` 与 README。
   - 降内存：`dom.ipc.processCount=2`、`dom.ipc.processCount.webIsolated=1`、关 Fission 预加载；`browser.cache.disk.capacity` 给 256 MB（eMMC 小）；策略强制装 uBlock Origin（B 站网页省一大截解码/内存）。
   - 触摸：实测滚动、双击缩放、长按菜单；Wayland 原生（默认）还是 `MOZ_ENABLE_WAYLAND=0` 走 XWayland，以实测为准。
4. **[已完成] 内存**（zstd zram 一套 + MFC guard 修复 + 后台精简，见 §7、§8）
   - 删掉 `zram-swap.service`（或删 overlay 的 zram-generator 配置），二选一；zstd、`zram-size` 约 3/4 RAM 封顶 2048 MiB、`vm.swappiness=130`、`vm.watermark_boost_factor=0`。
   - `systemctl --user mask` / disable：`localsearch-3.service`、gnome-software 后台（`gnome-software-service`）、chatty（不用 Matrix 时）；安装 `systemd-oomd` 或 `earlyoom` 并设 `ManagedOOM` 保护 phosh。
   - 验收：Krita + Firefox 两标签页 + mpv 同时在，`free -m` 与 `zramctl` 观察，不触发整机卡死。
5. **[已完成] 待机功耗量化（先测后改）**（120 s 自动熄屏 + 六阶段放电对照，见 §21；不做用户态浅休眠）
   - 满电附近，读 `battery/current_now`、`voltage_now`：a) 亮屏 idle；b) `phosh` 熄屏（Power 键）10 分钟；c) 熄屏 + `nmcli radio wifi off`；d) 飞行模式熄屏。得出 mW，再决定做"浅休眠"还是继续推内核 suspend。
   - 纯用户态"浅休眠"候选：熄屏 + 停 Wi-Fi/蓝牙 + 冻结非必要 user 单元（`systemd-run --user --scope` / `systemctl --user freeze` 或 cgroup freezer）+ `cpufreq` powersave；保留内存，唤醒即用。是否比直接 `poweroff`（冷启 ~18 s）划算，用上面的实测数据判定。
6. **[已完成] 文档去漂移**：README/POWER.md/apply.sh 注释与 P200.md 对齐（2027-01-02 全量复核）。

### P1 — 要改 phoc / 系统配置，体验质变

7. **[已完成] phoc 掌托识别（第三个补丁）**（2026-12-31 已实现为 phoc 0005，见 §17；用户 2027-01-02 确认与三星原厂一致，不加开关，始终生效）
   - 位置：`phoc/seat.c`。跟踪"有 pen 工具处于 proximity 或 tip down"（`wlr_tablet` 的 `tool->proximity` / `BTN_TOUCH`）；进入 proximity 时对已跟踪的 touch 点发 cancel 并丢弃后续 `wl_touch.down/motion/up`，直到全部笔工具离开。
   - 与 0001/0002 同一构建链（`scripts/build-phoc.sh`）；隔离测试可照 PHOSH.md 的 XWayland/XI2 方法做：uinput 笔 + uinput 触摸并发，断言触摸事件被吞。
   - 风险：笔记 app 里"笔悬停时用另一只手拖画布"会失效——**已定：按三星原厂行为，不加开关**。
8. **[已完成] 中文输入**（fcitx5 拼音 + wvkbd + fcitx5-gtk 候选条，见 §10、§12、§18）
   - 路径 A：`fcitx5` + `fcitx5-chinese-addons` + `fcitx5-gtk`/`fcitx5-qt`，看 phoc 是否支持其所需的 Wayland 输入法协议（text-input-v3 / input-method-v2），候选窗在 1.5x 缩放下的位置需实测；不行则在 phoc 补。
   - 路径 B：给 squeekboard 写中文布局（`/usr/share/squeekboard/keyboards/` 加 yaml，全拼 + 候选条靠 squeekboard 自身能力有限），适合"少打字、多手写"的定位。
   - 路径 C（手写转文字）：暂无成熟 ARM Linux 方案，不列入。
   - 验收：Xournal++ 文本工具 / Firefox 地址栏 / 设置搜索三处能打中文。
9. **[已完成] MFC 默认化**（0023 并入默认 `exynos7885-wisdom-sd.dts`，实际部署 BOOT 使用无 `iommus` 的有效 DT + guard 修复模块，默认开机 `/dev/video0=s5p-mfc-dec`；见 §9 与 wisdom-linux-p200 `P200.md`）
10. **[已完成] 按场景的功率档**（`wisdom-profile` 接管 `net.hadess.PowerProfiles`，按 §19 实测四档；Phosh 0.59 不消费 PPD 接口，改为应用自动切 + 应用网格「性能档」图标）
    - 自动亮度：**[已完成]** Phosh 0.59 自带分桶自动亮度 + `phosh` 0005 claim 稳健性补丁，见 §14、§16。
11. **横竖屏**
    - Phosh 自带自动旋转开关；检查 `iio-sensor-proxy` 只凭加速度计翻转是否足够稳，必要时加"仅笔记 app 横屏"的固定旋转策略（`wlr-randr`/phoc output transform）。

### P2 — 内核级，高风险

12. **[不做] suspend**：P200.md 的 `pm_test` 已到 `core` 失败；失败会 latch PMU 需彻底断电。要做就先把 `enter_sleep` 的 CPU0 断电序列与 `exynos-cpuidle` 解耦，并在 QEMU 上跑通再上机。
13. **[暂不做] cpuidle（Exynos CPU idle v2）**：§21 实测显示软件侧对熄屏底电流无影响、剩余 ~110 mA 属常开硬件域，做 cpuidle port 风险大于收益，暂不碰。
14. **[不做] 相机 ISP、GNSS**：与定位无关。

---

## 3. 建议顺序（历史）

已被 §0 当前状态与 §7–§21 的实际执行顺序取代，仅保留当时的决策脉络。

## 4. 现有约束备忘（2027-01-02 更新）

- 平板 Wi-Fi 地址 `192.168.9.133:22`（`alarm`/`alarm`； DHCP 会变，失联时先在 `192.168.9.0/24` 扫 22 端口）。若 SSH 不通但 USB 线连着，Windows 的 `COM23`（SPRD U2S Diag，115200）是 root 串口；注意平板连着 USB 时 fuel gauge 为 `Charging`，测真实待机放电需拔 USB 并用 `wisdom-power-idle-log` 本机记录（§21）。
- 不要在平板上读取 `/sys/kernel/debug/clk/clk_summary`、`pm_genpd_summary`、`regulator_summary` 等聚合文件，曾导致内核卡死；电流/频率采样只用 `wisdom-power-probe` 的小文件。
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

### 仍未解决 / 待办（2026-12-30 当时的状态，均已推进）

> 以下两条为当时未定位项：**1.3 GB 内存缺失已在 §8 定位并修复**（MFC guard
> 无界循环 → 8 MiB 预算上限），**待机功耗已在 §21 量化并处理**（120 s 自动
> 熄屏 + 六阶段放电对照）。保留原文仅为排查脉络。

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
- 当时未动 ibus（Phosh 输入法走 portal.IBus；后续中文输入改由 fcitx5 + wvkbd 解决，见 §10、§12、§18）。

### 仍可做（偏好改动，未默认）

- 笔记用 Xournal++，rnote 只做涂画。
- 输出缩放 1.5→1.25：`wlr-randr --output DSI-1 --scale 1.25`，像素量少 ~30%
  （界面会变小）；或 `gsettings set org.gnome.desktop.interface
  enable-animations false` 去掉 Phosh 过渡动画。
- **根本解仍缺（当时）**：§6 的 1.3 GB 内存缺失当时未定位；**已在 §8 查清并
  修复为 `s5p_mfc_guard_cma_below_base()` 无界循环**（加 8 MiB 预算上限），
  `MemAvailable` 恢复到 1.5–2.2 GB。重载 `s5p_mfc` 每次新增 22 条
  dma-coherent vmap，其它 `wisdom_*` 模块重载不涨，是当时的关键线索。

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

---

## 9. 第二轮修复与优化（2026-12-31）

### 9.1 Phosh 上划杀后台 / 卡片关闭按钮
- 排查：Phosh 0.59 的卡片上划关闭手势本身存在（居中卡片上划满格即关闭
  toplevel，实测对 Xournal++、计算器有效，但关闭的是最上层窗口）；问题是
  关闭按钮（btn_close）只在 pointer hover（enter-notify / 非触摸源 motion）
  时显示，手指和笔永远不会 hover，界面上没有任何可见的关闭入口，非居中卡片
  上划也不会命中。
- 修复：`patches/phosh/0003`（activity.c）让有缩略图的卡片始终显示关闭
  按钮。实测：概览中卡片右上角 X 可见，触摸点 X 即关闭应用；居中卡片上划
  关闭仍可用。

### 9.2 S Pen 在 Phosh / GTK / Firefox 中不能滑动
- 根因：phoc 0001 对不绑定 zwp_tablet_manager_v2 的客户端把笔映射为指针
  （鼠标按住拖动）；GTK 的滚动（应用网格、列表）和 Firefox 页面滚动只响应
  触摸拖拽，鼠标拖动只做选择。
- 修复：`patches/phoc/0003`：这类客户端上笔尖按下改为发 `wl_touch`
  down/motion/up（私有 touch id 100），悬停仍移动指针；Krita、rnote、
  XWayland 平板应用（绑定 tablet-v2）不受影响。
- 实测（修好 xpen 注入之后——arm64 上 uinput 的 struct input_event 是 24 字节
  `<qqHHi`，之前 16 字节的写法全部 EINVAL，本轮之前的“笔滑动有效”结论作废）：
  应用网格“全部应用”模式下笔上划翻页（哔哩哔哩/便签页 → 系统页）、下划
  回到原页；笔点按图标启动应用；笔在概览里点关闭按钮可用。

### 9.3 中文输入：fcitx5 拼音 + wvkbd 屏幕键盘
- 包：fcitx5、fcitx5-chinese-addons、fcitx5-gtk、fcitx5-qt、
  fcitx5-configtool（已加入 `packages/gnome.txt`）。
- fcitx5 以 `--disable wayland,waylandim` 自启动（覆盖
  `/etc/xdg/autostart/org.fcitx.Fcitx5.desktop`）：Wayland IM 前端会与
  squeekboard 抢 input-method 且绕过 GTK/Qt IM 模块，还会弹“Wayland 诊断”
  通知。
- `/etc/environment`：`GTK_IM_MODULE=fcitx`、`QT_IM_MODULE=fcitx`、
  `QT_IM_MODULES=fcitx;wayland;ibus`、`XMODIFIERS=@im=fcitx`、
  `SDL_IM_MODULE=fcitx`、`GLFW_IM_MODULE=ibus`；`files/etc/fcitx5/profile`
  安装到 alarm 家目录，pinyin 在前、keyboard-us 在后。
- 触摸输入：squeekboard 只走 text-input-v3 提交整串文本，fcitx5 收不到按键；
  改用 wvkbd（ALARM 无包，`scripts/build-wvkbd.sh` 从源码编译到
  `/usr/local/bin/wvkbd-mobintl`）——它通过 zwp_virtual_keyboard_v1 发真实
  按键事件，聚焦应用的 IM 模块把键交给 fcitx5，拼音候选窗（XWayland
  classicui 窗口，位置在光标下方）正常显示，点候选即上屏。
- `wisdom-osk`（+ 桌面图标“屏幕键盘”）：切换 wvkbd 显示/隐藏，登录时以
  `--hidden` 自启；wvkbd 运行在 `top` 层并 `--non-exclusive`，键盘显示时
  底部边缘上划手势仍能打开概览（实测）。
- 实测：新会话后 mousepad 中触摸点击 wvkbd 的 n-i-h-a-o → 候选“1.你好
  2.😀 3.你毫 …”，点候选上屏“你毫/你好”；物理键盘注入同样触发 fcitx5 拼音。
- 限制：squeekboard 不再自动弹出（GTK 应用用 IM 模块后不再创建 text-input），
  所有键盘输入由 wvkbd + fcitx5 承担；rnote/Krita/Firefox 里的候选窗位置
  未逐一截图验证（模块是全局的，Firefox 为 GTK3 原生 Wayland 走
  GTK_IM_MODULE）。

### 9.4 摄像头
- 排查：硬件与驱动正常（media0 = CSIS0 + s5k5e9 前置 2592x1944，media1 =
  CSIS1 + s5k4ha 后置 3264x2448，DMA raw 帧可抓）；但 csis 驱动默认像素格式
  是 640x480，与 sensor 的 active format 不符，`STREAMON` 返回 EPIPE
  （Broken pipe）——`v4l2-ctl` 不带 `--set-fmt-video` 和 qv4l2 都因此失败；
  且 SoC 的 ISP 无驱动，只能输出 10-bit Bayer raw；平板没有预装相机应用。
- 修复：wisdom-linux `0024`：exynos7885-csis 在 G_FMT / TRY_FMT / S_FMT /
  queue_setup 中跟随 sensor active format 并把请求尺寸夹到原生分辨率。
  模块 `exynos7885-csis.ko`（sha256 `b7877e6e…`）已部署并热重载。
- 验证：默认 G_FMT 变为 2592x1944（前置）/ 3264x2448（后置）；不带
  `--set-fmt-video` 的 `v4l2-ctl --stream-mmap --stream-count=2` 两路均成功
  （20,155,392 与 31,961,088 字节 = 2 帧）。
- 仍需：去马赛克预览/拍照应用（qv4l2 可选 Bayer 格式预览；无 ISP 时普通
  webcam 应用即使拿到格式也只能看到 Bayer 数据）。

### 9.5 MFC 固化 + 通用 v4l2m2m
- `0023` 改为在默认 `exynos7885-wisdom-sd.dts` 启用 `cmu_mfcmscl`、
  `pd_mfcmscl`、`mfc`（删除单独的 `exynos7885-wisdom-mfc.dts`）；在构建机
  临时套用并编译 `exynos7885-wisdom-sd.dtb` 通过，节点均为 okay。
- 平板现状：已是 MFC BOOT + 边界修复后的 `s5p-mfc.ko`（`3b91029d…`）；
  `/lib/firmware/s5p-mfc-v11.fw` 仍为手工放置的厂商固件（不再分发）。
- 通用 v4l2m2m：`ffmpeg -c:v h264_v4l2m2m` / `hevc_v4l2m2m` 与软解位精确
  一致（此前验证）；`mpv --hwdec=v4l2m2m-copy` 正常；`bili` 改为默认读取
  Firefox 登录 cookie（`~/.config/mozilla/firefox`，`BILI_BROWSER=none`
  可关），实测 B 站 **1920x1080 H.264** 经 `v4l2m2m-copy` 播放
  （`Using hardware decoding (v4l2m2m-copy)`，`VO: [gpu] 1920x1080`）。
- Firefox 162：`libxul.so` 里确有 `h264_v4l2m2m`/`v4l2test` 字样（ffvpx
  内含 V4L2 路径），但实测（MOZ_LOG 看 `IsHardwareAccelerated=false`、无
  `/dev/video0` fd）H.264 1080p 仍走内置 ffvpx 软件解码，即便设置
  `media.prefer-non-ffvpx`、`media.ffvpx-hw.enabled`、
  `media.ffmpeg.vaapi.enabled`、`media.hardware-video-decoding.force-enabled`
  和 `media.ffmpeg.disable-software-fallback=false`。结论：浏览器内硬解
  暂不可用，网页视频硬解继续走 `bili`/mpv。

### 9.6 rnote 卡顿结论
- GTK 4.24 在这台 Panfrost 上：`GSK_RENDERER=gl`（`ngl` 只是新 GL 渲染器
  的旧名）窗口控件与文字不渲染（整窗空白/只剩灰块），`vulkan` 报
  `VK_ERROR_INCOMPATIBLE_DRIVER` 回退，`PAN_MESA_DEBUG=noafbc` 无效 →
  rnote 只能 cairo 软件渲染，重绘靠 CPU。
- 建议笔记主用 Xournal++（GTK3 cairo 更轻），rnote 仅偶尔涂画；内存已无
  换页因素（重启后 MemAvailable ~1.8 GB，swap 0）。

---

## 10. 追加修复（2026-12-31 傍晚）：笔滑动、屏幕键盘自动弹出、Phosh 搜索中文

### 10.1 笔滑动在 Phosh 选应用（「显示全部应用」网格）仍不行 —— 根因与修复

- 上一轮 0003 只在 `!tablet_v2`（客户端不接受 zwp_tablet_manager_v2）时走
  wl_touch 回退，但 GTK3 应用（包括 Phosh 自己的主屏/应用网格）其实也绑定
  tablet-v2，于是笔事件仍按平板事件发给 GTK3；GTK3 只在触摸拖动时滚动，不认
  笔拖动。之前「已验证」的截图其实只是状态/时钟变化（注入工具 `xpen` 在设备
  创建后只等 0.5 s，libinput 还没接管设备，事件全丢；改成等 2.2 s 后输入才
  真正生效）。
- phoc 0004（`patches/phoc/0004-phoc-0.59.0-pen-touch-for-non-stylus-apps.patch`）：
  只有绘图应用的 app_id / XWayland class 在白名单里
  （krita / org.kde.krita、rnote / com.github.flxzt.rnote、xournalpp /
  com.github.xournalpp.xournalpp、gimp、inkscape、mypaint、drawpile）才发
  tablet-v2 事件；其余客户端（Phosh 主屏/网格、Firefox、文本应用等）一律
  走 0003 的触摸回退。`surface_wants_stylus()` 沿 xdg popup / subsurface
  父链取 toplevel app_id。
- 实测（注入笔）：进入「显示全部应用」后，笔上下滑动可翻页（Krita、Rnote
  等第二页可见），触摸同样正常；普通应用窗口内鼠标指针仍跟随笔悬停。

### 10.2 屏幕键盘自动弹出（尤其是 Phosh 搜索）

- `wisdom-osk-daemon`（新增，Python，调用系统 `dbus-monitor`）：监听会话总线
  上 `org.fcitx.Fcitx.InputContext1` 的 `FocusIn` / `FocusOut` / `DestroyIC`
  调用。任意 GTK/Qt 应用（用 fcitx IM 模块）的输入框获得/失去输入法焦点时
  调用 `wisdom-osk --show` / `--hide`；FocusOut 后延迟 0.25 s 再隐藏，避免
  切换焦点闪烁。自启动改为运行该守护进程（它启动隐藏的 wvkbd）。
- wvkbd 从 `top` 层改到 `overlay` 层：Phosh 主屏也是 top 层，top 层的键盘
  会被主屏/应用网格盖住，只有 overlay 才能在 Phosh 搜索框上显示。
- wvkbd 补丁（`patches/wvkbd/0001-wvkbd-add-margin-bottom.patch`）：新增
  `--margin-bottom N`，并把 wlr-layer-shell 绑定提升到 v4 以调用
  `set_margin`。`wisdom-osk` 用 `--margin-bottom 48` 把键盘抬高 48 px，
  底部留出 Phosh home bar 条：键盘在时从底边往上划仍能进入概览（在
  mousepad 中实测：弹出键盘后底部上划 → 概览显示 mousepad 卡片）。
- 实测：点 Phosh 搜索框 → 键盘自动弹出（overlay，盖在主屏之上、底部留白）；
  mousepad 点文本框 → 键盘自动弹出；失去焦点 → 自动隐藏。

### 10.3 Phosh 搜索框里中文无法输入 —— 根因与修复

- 现象：自动弹出键盘后，输入第一个拼音字母约 0.4–0.5 s 后搜索框失焦、预编辑
  被清空，fcitx 收到 `FocusOut`。Phoc 日志同时出现
  `Timeout (3000ms) expired with configures pending`，Phosh 日志出现
  `Couldn't map as window ... as popup because it doesn't have a parent`。
- 根因：Phosh 主屏/搜索是 layer-shell 表面；fcitx5-gtk 的 GTK3 输入法模块把
  候选窗做成 `GTK_WINDOW_POPUP`，GTK3 Wayland 需要 xdg_toplevel 父表面才能
  映射 xdg_popup，layer-shell 表面没有 → 候选窗永远无法 map，之后 GTK 把
  输入焦点丢掉。
- 修复两块：
  1. `patches/fcitx5-gtk/0001-fcitx5-gtk-layer-shell-candidate.patch`（基于
     fcitx5-gtk 5.1.8）：当环境变量 `FCITX_GTK_LAYER_POPUP` 存在时，GTK3
     候选窗改为 `GTK_WINDOW_TOPLEVEL` + gtk-layer-shell：overlay 层、锚定
     左上、keyboard mode none、按光标矩形放在搜索框下方并裁剪在屏幕内；
     其它应用仍走原 xdg_popup 路径。构建脚本
     `scripts/build-fcitx5-gtk.sh`（需 cmake、extra-cmake-modules、gtk3、
     gtk-layer-shell；平板上已安装前两者并完成编译安装）。
  2. `patches/phosh/0004-phosh-0.59.0-fcitx-layer-candidate.patch`：phosh
     `main.c` 在 `gtk_init` 前 `g_setenv("FCITX_GTK_LAYER_POPUP", "1")`，
     只让 phosh 进程内的候选窗走 layer-shell。
- 实测：Phosh 搜索框点入 → 键盘自动弹出；点 n-i-h-a-o → 搜索框内联预编辑
  `ni hao`、下方出现候选条（1. 你好 2. 👋 3. 你毫 …，白底候选窗显示在
  overlay 层）；点候选 → 中文提交进搜索框（依次验证过「你好」和点击第二候选
  提交 emoji），焦点保持、键盘不消失。mousepad 中候选窗路径不变，仍正常。
- 中间排查结论（已还原未入库）：禁用 Phosh `on_search_preedit_changed` 的
  去抖搜索无效；开启 fcitx waylandim 虽能收到按键，但 phoc 未实现
  `zwlr_input_method` 的 input popup surface，候选窗不显示，所以最终没有
  启用 waylandim（fcitx 仍 `--disable wayland,waylandim`，squeekboard 单元已
  取消 mask 恢复原状）。
- 平板构建机新增安装了 `cmake`、`extra-cmake-modules`（仅构建需要，未加入
  `packages/gnome.txt` 运行时清单）。

### 10.4 上机产物与校验

- phoc：`/usr/lib/wisdom/phoc/phoc` = 0004 编译版（含 0001–0004）；
  phosh：`/usr/lib/phosh/phosh` = 含 0003 + 0004；wvkbd：
  `/usr/local/bin/wvkbd-mobintl` = 含 `--margin-bottom`；fcitx5-gtk：
  `/usr/lib/gtk-3.0/3.0.0/immodules/im-fcitx5.so` = layer-shell 候选窗版
  （原件备份在 `/root/im-fcitx5.so.bak-20261231`）。
- 进入「显示全部应用」后验证：触摸滑动、笔滑动翻页正常；底部留白 48 px 时
  mousepad 键盘上滑进入概览正常；Phosh 搜索拼音+候选+提交正常。

## 11. Firefox 能否用 MFC：按 DeepSeek 链接的诊断步骤复核（2026-12-31）

分享线程的结论是「ffvpx 优先 / h264_v4l2m2m 名字硬编码」；按其给出的
诊断（`MOZ_LOG=PlatformDecoderModule:5,FFmpegVideo:5`、about:support 原始
数据、`gfxtest v4l2` 探针）在平板上实测，真正原因不是这两条：

1. **H.264 本来就走系统 FFmpeg，不是 ffvpx**。`media.prefer-non-ffvpx=true`
   时 RDD 进程加载 `/usr/lib/libavcodec.so.63`，日志为
   `Using preferred software codec h264`（FFmpeg OS library；本版 Firefox 的
   ffvpx 自身也不含 H.264 解码器）。
2. **真正的卡点是 gfxInfo 的 V4L2 探针**。`/usr/lib/firefox/gfxtest v4l2 -d
   /dev/video0` 输出 `V4L2_MPLANE TRUE`、`V4L2_CAPTURE_FMTS NM12 NM21`、
   `V4L2_OUTPUT_FMTS H264 HEVC`、`V4L2_SUPPORTED TRUE`——MFC 驱动是
   multiplanar，上报 NV12M/NV21M 的 fourcc（NM12/NM21），而 Firefox
   `GfxInfo::V4L2ProbeDevice()` 只认 `YV12`/`NV12`。于是 about:support 显示
   `HARDWARE_VIDEO_DECODING: unavailable / FEATURE_FAILURE_VIDEO_DECODING_TEST_FAILED
   / Force disabled by gfxInfo`，解码日志打印
   `Hw codec disabled by gfxVars for AV_CODEC_ID_H264`；
   `media.hardware-video-decoding.force-enabled=true` 被
   `FEATURE_BLOCKED_PLATFORM_TEST` 分支的 ForceDisable 覆盖，无效
   （与 Arch Wiki 说的可覆盖情形不同）。
3. **即使绕过探针，Firefox 的 V4L2 路径在标准 FFmpeg 上也无法初始化**。
   `FFmpegVideoDecoder::InitV4L2Decoder()` 通过
   `ChooseV4L2PixelFormat()` 只接受 `AV_PIX_FMT_DRM_PRIME`；系统 ffmpeg 的
   `v4l2_m2m` 解码器只用 MMAP 缓冲、从 capture 格式设置软件 `pix_fmt`
   （NV12/NV21，`libavcodec/v4l2_m2m_dec.c`），从不输出 DRM_PRIME
   （mpv 也只有 `v4l2m2m-copy`，没有直接 v4l2m2m 硬解输出）。
4. **硬解还依赖硬件 WebRender**。`gfx.webrender.software=true`（当前防
   四角花屏的策略）会让 Firefox 关掉 DMABUF，进而
   `CheckDmabuf(HARDWARE_VIDEO_DECODING)` 直接 ForceDisable 且不做探针。
   临时设 `gfx.webrender.all=true, gfx.webrender.software=false` 后
   about:support 显示 `windowLayerManagerType: WebRender`、`DMABUF available`，
   但第 2 条仍挡住；且该配置下 kiosk 播放测试视频停在 `t=0`（黑屏），
   不采用硬件 WebRender。

**结论**：Firefox 162 + 发行版 FFmpeg 无法走 MFC；网页视频保持软解，
1080P 继续用 `bili`（mpv `v4l2m2m-copy`）或
`ffmpeg -c:v h264_v4l2m2m`。要让 Firefox 硬解需要重编 Firefox/FFmpeg
（探针接受 NM12/NM21，且 V4L2 路径接受软件拷贝帧或 FFmpeg 增加 DRM_PRIME
输出），收益不抵成本。平板侧仅多装了一个 `wl-clipboard` 用于读取
about:support 原始数据，测试用 profile 与日志已清理。

## 12. 屏幕键盘隐藏键 + 相机应用核实（2026-12-31 17:35）

### 12.1 屏幕键盘隐藏

- 反馈“屏幕键盘没得隐藏”：wvkbd 本身没有收起键，之前只能靠应用列表里的
  “屏幕键盘”图标切换。
- 改动：
  - `patches/wvkbd/0001-wvkbd-margin-bottom-and-hide-key.patch`（合并原
    margin-bottom 补丁）：`keyboard.h` 新增 `Hide` key_type；`main.c` 在
    触摸/指针按到 Hide 键时 `hide()`、flush 后退出进程；`layout.mobintl.h`
    在三个主布局（`keys_full`、`keys_full_wide`、`keys_landscape`）的底部行把
    `Cmp` 换成 `Hide`（宽度不变）。
  - `wisdom-osk`：wvkbd 只在可见时存在。进程不存在时 `--show`/`toggle`
    启动可见实例，`--hide` 无操作；进程存在时 `show` 发 SIGUSR2，
    `hide`/`toggle` 发 SIGTERM（退出）。
  - `wisdom-osk-daemon`：规则增加 `Reset`；wvkbd 不在运行且收到 Reset 时
    重新 `--show`（隐藏后点同一个已聚焦文本框，GTK 大部分控件会调 fcitx
    `Reset`，这样键盘能回来）。FocusIn 仍负责新焦点弹出，FocusOut/DestroyIC
    延迟 0.25 s 后收起。
- 行为与限制（上机实测）：
  - mousepad 点文本框 → 键盘自动弹出，底部行第二个键是 **Hide**（原 Cmp
    位置，底行坐标约 x=240,y=1026）→ 点击后键盘消失、wvkbd 进程退出；
    再点同一个文本框 → Reset 触发，键盘重新弹出。
  - Phosh 搜索框聚焦弹键盘、点 Hide 收起正常；但再次点击已经聚焦的搜索框
    不会产生 fcitx FocusIn/Reset（dbus-monitor 实测无调用），需先点 Home
    条再点搜索框（FocusOut→FocusIn），或用“屏幕键盘”图标。
  - `wisdom-osk toggle` 命令行实测可收起/重新显示。

### 12.2 相机应用核实（Flatpak GNOME Camera / Webcamoid）

- 平板已通过 Flatpak 安装 `org.gnome.Snapshot` 51.0（GNOME Camera）和
  `io.github.webcamoid.Webcamoid` 10.0.0。
- GNOME Camera：启动后显示 “No Camera Found / Connect a camera device”；
  日志显示它经 portal 成功调用 `org.freedesktop.portal.Camera:OpenPipeWireRemote`，
  但随后找不到可用流。Flatpak 权限只有 `devices=dri;`（沙盒内看不到
  `/dev/video*`）。PipeWire 里只有 `v4l2_input.platform-*.csis` 的
  `Video/Source` 原始节点。
- Webcamoid：权限 `devices=all` 能看到 `/dev/video0`（s5p-mfc-dec，不是
  相机）、`/dev/video1`（CSIS0）、`/dev/video2`（CSIS1），但日志对两个
  sensor 的所有格式都报 `Unknown pixel format BA10 / RG10 / BG10 / GB10`，
  不支持 10-bit Bayer。
- 原因：两个 sensor 只出 10-bit Bayer raw，SoC 的 ISP 无驱动（0024 只修了
  CSIS 格式跟随 sensor），没有 YUV/JPEG 流，标准相机应用无法消费。要用相机
  需要专门的采集 + 软件去马赛克应用（V4L2 抓 BA10 raw → demosaic →
  预览/保存）。当前驱动已验证：前置 `/dev/video1` 2592x1944 BA10 GRGR/BGBG
  默认格式可流，后置 `/dev/video2` 3264x2448。

## 13. 轻量相机应用 wisdom-camera（2026-12-31 18:05）

- 源码：`src/wisdom-camera/wisdom-camera.c`（GTK3 + C，约 700 行），
  `scripts/build-camera.sh` 在平板编译安装到 `/usr/local/bin/wisdom-camera`；
  桌面入口 `files/usr/share/applications/wisdom-camera.desktop`
  （“相机 (Wisdom)”，由 `apply.sh` 安装）。
- 设备与格式：
  - 默认后置 `/dev/video2`（CSIS1 3264x2448，s5k4ha），切换前置
    `/dev/video1`（CSIS0 2592x1944，s5k5e9），两者都是 `BA10`（10-bit
    Bayer GRBG，每像素 16-bit 小端低 10 位，黑电平约 64，bytesperline=2×宽）。
  - 预览：在 G 站点每 8 px（后置→408×306）/ 6 px（前置→432×324）采样，
    R=左右平均、B=上下平均做双线性去马赛克；每 3 帧处理 1 帧 → 约 10 fps；
    主线程用 `CAIRO_FILTER_NEAREST` 放大到窗口（bilinear 版 CPU 122%，
    nearest 版 69%：主线程 ~26% + 采集线程 ~44%）。
  - 拍照：整帧 `memcpy` 到缓存后做全分辨率双线性去马赛克（8 MP），经
    GdkPixbuf 存 JPEG（quality 90，失败回退 PNG）到
    `~/Pictures/Camera/IMG_YYYYMMDD_HHMMSS.jpg`。
  - 性能关键：CSIS 的 mmap 缓冲在 DMA coherent（uncached）内存，直接按像素
    读极慢（采集线程单核 96%）；预览改为每输出行只 `memcpy` 需要的 3 行到
    缓存 buffer 再算；整帧也先拷到缓存再去马赛克；CSIS 驱动不支持
    USERPTR（`VIDIOC_REQBUFS` EINVAL）。
  - 自动曝光/白平衡：
    - 子设备控制：`/dev/v4l-subdev1`（后置）、`/dev/v4l-subdev0`（前置）
      有 `exposure`（后置 1..2534 默认 1267，前置 2..2025 默认 1012）与
      `analogue_gain`（32..512 默认 32）；`/dev/v4l-subdev2` 是 VCM 的
      `focus_absolute`（暂未使用）。启动时曝光×1.5、增益×3，之后按预览
      统计（归一化均值目标 0.16，每 4 帧调整，倍率限 0.85..1.18）调整
      `analogue_gain`，到边界再调 `exposure`。
    - 软件侧仍保留 0.5..16 的指数增益与灰度世界 AWB（R/B 增益 0.5..3.0），
      黑电平 64、白 1023、gamma 2.2 LUT（预生成 gamma 表，避免每帧 3×1024
      次 pow）。
    - 实测暗室内曝光/增益会顶到 2534/512，噪点明显（无 ISP 降噪/去噪）；
      正常光照下画面正常。前置预览左右镜像，保存不镜像。
- 上机验证（重启会话后的干净 Phosh 状态）：
  - 从 SSH 启动 `wisdom-camera`：窗口显示预览，状态“后置 · 3264x2448”；
    触摸“拍照”保存
    `/home/alarm/Pictures/Camera/IMG_20261231_180257.jpg`
    （3264×2448，3.96 MB，JPEG 可打开），日志 `saved ...`；
    触摸“切换”后子设备改为 `/dev/v4l-subdev0`（exposure 1518、gain 306），
    状态变“前置 · 2592x1944”，预览镜像且正常。
  - 注意：若在 Phosh 概览仍打开时通过 SSH 启动窗口，测试中发现窗口收不到
    触摸/笔/键盘事件（phoc 输入仍在概览层），重启 LightDM 后正常；从应用
    网格正常启动不受影响。
- 局限：10 fps 取景；最近邻放大略糊；低光噪点大；暂无对焦/闪光灯/录像。
  GNOME Camera（Flatpak）和 Webcamoid 仍无法使用这两个 raw sensor。

## 14. 自动亮度：光感 VEML3328 → Phosh（2026-12-31 23:40）

结论：**传感器、驱动、代理、Phosh 原生自动亮度全都在，不用写新代码就能用**；本轮只做了核实、排障恢复和记录。

### 链路

- 传感器：VEML3328（overlay `light.dtbo` 里挂在 bit-banged `i2c-light` 0x10，驱动
  `wisdom-light.c`），IIO 设备 `/sys/bus/iio/devices/iio:device1`（`name=veml3328`），
  只有 `in_illuminance_input` 一个属性，已是 lux（驱动自动切增益换算，读一次约 0.22 s）。
  桌面台灯下实测 72–82 lux（文档旧记的 40–45 lux 是更暗环境）；读数与屏幕亮度无关，无自反馈。
- `iio-sensor-proxy 3.9`（运行中）：udev 规则 `TEST=="in_illuminance_input"` 标成 `iio-poll-als`，
  每 0.8 s 读一次；DBus `net.hadess.SensorProxy`：`HasAmbientLight=true`、`LightLevelUnit=lux`、
  `LightLevel` 跟随（78→80→82）。SSH 里跑 `monitor-sensor --light` 会被 polkit 拒
  `Sensor claim not allowed`（不是本地活动会话），看数值用
  `busctl --system get-property net.hadess.SensorProxy /net/hadess/SensorProxy net.hadess.SensorProxy LightLevel`。
- Phosh 0.59 原生实现：`ambient.c` 在 `org.gnome.settings-daemon.plugins.power ambient-enabled`
  （默认 **true**）为真时 `ClaimLight`；收到 `light-level` 后由 `brightness-manager.c` 的
  `auto-brightness-bucket.c` 按 9 档分桶（Microsoft 式）：0–10 lux→10%，5–50→25%，15–100→40%，
  60–300→55%，150–400→70%，250–650→85%，350–2000→100%，1000–7000→115%，5000–10000→130%；
  桶边界重叠（60–100 lux 既可能是 40% 也可能是 55%，看从哪边进）。过渡每步 150/400 ms、最长 4 s。
  自动亮度开启时快捷设置亮度滑块变成偏移 `mobi.phosh.shell.brightness auto-brightness-offset`
  （double，−0.5..+0.5，默认 0）；亮度页在 `has-ambient-light` 为真时显示自动亮度开关，绑定的也是 `ambient-enabled`。
- 背光：`/sys/class/backlight/14870000.dsi.0`（max 255，`scale=non-linear`），Phosh 在该模式下
  直接把相对亮度线性映射到原始档位（min≈2）：40%→103，55%→141。闲置变暗
  （`idle-dim=true`、`idle-brightness=30`）会临时压到 78，触屏后回到自动亮度目标 141（实测）。

### 上机验证

- 排查前状态：`ambient-enabled=true`、`HasAmbientLight=true`，但 `LightLevel` 一直 0、自动亮度不生效
  （应该是当天 18:02 重启 LightDM 会话后遗留的状态：phosh 没报 claim 失败 warning，却也没开始轮询）。
  把 `ambient-enabled` 关再开一次立刻恢复：`LightLevel=78`，背光 78→103（40% 桶）。
- 随后依次重启 `iio-sensor-proxy`、重启 LightDM、整机 reboot，三次都自动 `ClaimLight` 并每 0.8 s
  持续读数，开机后背光 141（55% 桶）；点一下屏幕（退出 idle dim）也回到 141。说明冷启动链路正常，
  之前卡住是偶态，恢复办法就是开关一次自动亮度。
- 排查时临时加过 `/etc/systemd/system/iio-sensor-proxy.service.d/debug.conf`（`G_MESSAGES_DEBUG=all`），
  日志确认了 `Handling driver refcounting method 'ClaimLight'`、`Light read from iio:device1: ...`、
  `Emitted light changed: ...`；**验证完已删除**并重启代理，phosh 自动重新 claim，`LightLevel` 71–72、
  背光 141 正常。
- 物理遮光测试通过（23:46 用户配合）：手遮住顶部边框（前置摄像头附近）后
  `in_illuminance_input` 79→0、`LightLevel` 72→0，背光 **141→27**（10% 桶：`2+253*0.10≈27`）；
  拿开后照度回升到 128–131 lux（比遮之前亮，手移开带来的光/角度变化），`LightLevel` 131–132，
  背光 **27→141**（55% 桶），全程约 1 s 内完成过渡。

### 使用与可改进

- `ambient-enabled` 默认 true，rootfs 无需改动；不想要就快捷设置亮度页关掉，或
  `gsettings set org.gnome.settings-daemon.plugins.power ambient-enabled false`。
- 80 lux 桌面照度在重叠桶里：上电第一次 `on_ambient_claimed` 可能先读到缓存 0 落 10% 桶再升，
  或按初始 55% 桶直接 141；觉得偏亮/偏暗用 offset 调（`gsettings set mobi.phosh.shell.brightness auto-brightness-offset 0.05`）。
- 想更稳已给 phosh 的 `ambient.c` 打了 0005 补丁（claim 失败重试、读到 0 时等待并重新 claim），
  详见 §16。
- 同一个 `iio-sensor-proxy` 的加速度计（`lis2ds12`，`iio:device0`）也正常：`HasAccelerometer=true`、
  `AccelerometerOrientation` 随姿态更新，Phosh 自带自动旋转开关可用（无陀螺，仅四方向，切换有延迟）。

## 15. 加速度计自动旋转验证（2026-12-31 23:55）

结论：**自动旋转已在工作，不需要改任何东西**；本轮做了实测和记录。

### 链路

- 硬件：ST **LIS2DS12** 三轴加速度计（`st_accel_i2c` + `st_sensors`，overlay `accelerometer.dtbo`
  挂在 `i2c-8 0x1d`），IIO `/sys/bus/iio/devices/iio:device0`（`name=lis2ds12`），
  `in_accel_{x,y,z}_raw` + `scale=0.000598`；平放桌面实测 (1104, 252, 16152) ≈ (0.66, 0.15, 9.66) m/s²。
- `iio-sensor-proxy 3.9` 标成 `iio-poll-accel`，DBus `HasAccelerometer=true`、
  `AccelerometerOrientation`（`normal`/`left-up`/`right-up`/`bottom-up`/`undefined`）随姿态更新。
  算法（`orientation.c`）用 atan2 求倾角：|角度| > **35°** 才换方向，同轴换向有 **5°** 回差；
  平板平放（倾角 <35°）保持上一个方向不抖动。无陀螺，只有四方向，没有拿起到竖屏的自动判断。
- Phosh 0.59 `rotation-manager.c`：有加速计时 claim（截图时 `ClaimAccelerometer`），映射
  `normal→transform 0`（竖屏正向，1200x1920）、`right-up→270`、`bottom-up→180`、`left-up→90`
  （90/270 为横屏 1920x1200，逻辑宽高互换）；锁屏时若被判定为 phone 模式不转；屏幕熄灭时释放
  加速计、亮屏后重新 claim。锁定键是 `org.gnome.settings-daemon.peripherals.touchscreen orientation-lock`
  （当前 `false`）；快捷设置里的旋转按钮：自动模式下点按切换锁定/解锁，长按切换“自动/固定手动”
  （固定模式点按在 0° 与 270° 间切换），对应 `quick-settings.c` 的 `on_rotate_clicked/long_pressed`。

### 上机实测（用户手持转动时观测）

- 23:48–23:49 用户摆弄平板期间依次观测到三组对应关系，全部与源码映射一致：
  `right-up` ↔ `wlr-randr Transform: 270`；`bottom-up` ↔ `180`；`left-up` ↔ `90`。
- phoc 日志（`-t phoc`）在 23:48:53、23:48:54、23:49:03 出现多次
  `connector DSI-1: Modesetting with 1200x1920 @ 59.955 Hz`，即每次方向变化都实际重新
  modeset 了输出；当前状态 `AccelerometerOrientation="left-up"`、`Transform: 90`、
  `wlr-randr` 模式 1200x1920、`grim` 截图 1920x1200 横屏，画面里“移动设备设置”窗口与
  屏幕键盘均正向铺满（不是歪的/倒的），说明应用跟着转。
- 23:49:15 日志 `Power key pressed short` → phoc `connector DSI-1: Turning off`，`wlr-randr`
  显示 `Enabled: no`；用 `gdbus call --session --dest org.gnome.ScreenSaver --object-path
  /org/gnome/ScreenSaver --method org.gnome.ScreenSaver.SetActive false` 可唤醒（xtouch 注入
  触摸不唤醒）。熄屏期间不旋转。
- 局限：无陀螺，只有四方向；切换有约 0.5–1 s 延迟；平放时倾角 <35° 保持上一方向不转；平板斜靠在
  支架上如果倾角超过阈值仍会按重力方向判定。
- 四方向均已实测（23:57 重启会话后平板竖放：`normal` ↔ `Transform: normal`，模式 1200x1920 竖屏）。

## 16. Phosh 自动亮度稳健性补丁 0005（2026-12-31 23:58）

- 文件：`patches/phosh/0005-phosh-0.59.0-ambient-claim-robustness.patch`（改 `src/ambient.c`），
  `scripts/build-phosh.sh` 增加 `.wisdom-patched-0005` 检测自动套用；平板已编译安装
  （备份旧二进制 `/home/alarm/phosh-before-0005`；构建目录 `/home/alarm/phosh-build`）。
- 解决两个问题：
  1. `ClaimLight` 失败（polkit / 会话刚起 / 服务未就绪）之前只 warning 一次就永远不再试 →
     改为 2 s 后重试、最多 5 次（仍要求 `ambient-enabled` 或自动高对比开启、传感器在、屏幕未熄）。
     设置变化/传感器重新出现会重置重试计数；熄屏/销毁时取消定时器。
  2. claim 成功但代理还没读数（`LightLevel` 缓存还是 0）或代理根本没开始轮询（18:02 那次会话遗留
     的状态）→ 之前会把 0 lux 直接喂给分桶（误落到 10%）或永远卡 0。现在 claim 返回后若缓存
     `light-level` 为 0 不立即应用，改为 2 s 后检查（`ambient_claim_verify`）：仍是 0 就
     ReleaseLight 再 ClaimLight（最多 2 次，`reclaim_pending` 在 release 完成回调里重新 claim）；
     真在暗室（读数确实 0）时 2 次重试后接受 0 lux 走 10% 桶。收到非 0 读数会清掉 verify 定时器。
  3. `maybe_claim` 里“已 claim 时刷新”的分支也做同样的 >0 检查，避免喂 0。
- 新增调试消息（`G_MESSAGES_DEBUG=phosh-ambient` 可见）：`Retrying ambient sensor claim`、
  `Ambient sensor claimed but still no reading, re-claiming`、`Ambient sensor keeps reporting 0 lux`。
- 上机验证（23:57–23:58）：
  - 安装新 phosh（md5 `3791351416e3115b5e5bf4e3fd8260c4`）并 `systemctl restart lightdm`：
    `lux=67–70`、`LightLevel=70`、背光 141（55% 桶），自动亮度随即生效，无 claim 失败告警；
    同时捕获 `AccelerometerOrientation="normal"` ↔ `Transform: normal`（竖屏 1200x1920），四方向补齐。
  - `systemctl stop iio-sensor-proxy; start`（服务消失 2 s 再回来）：phosh 日志有
    `Failed to release accelerometer cleanly: ServiceUnknown`（旧有、无害），重启后自动重新 claim，
    `lux=68 / LightLevel=68 / 背光 141` 恢复；加速计方向短暂 `undefined` 后恢复。
  - 未强制构造“claim 一直失败”与“真暗室 0 lux claim”路径，逻辑经代码走查与编译验证。

## 17. phoc 掌托抑制 0005（2026-12-31 00:20）

- 文件：`patches/phoc/0005-phoc-0.59.0-palm-rejection.patch`，改 `src/seat.c`、`src/seat.h`、
  `src/cursor.c`、`src/cursor.h`；`scripts/build-phoc.sh` 加 `.wisdom-patched-0005` 自动套用。
  平板已编译安装（新二进制 md5 `3d8ee18b54cc8eb4bb49b9d3ffde5139`，备份
  `/root/phoc-backup-20261231-palm`；源码在 `~/phoc-src`，构建目录 `~/phoc-build`）。
- 行为：
  - `PhocSeat` 新增 `pen_in_proximity` / `pen_out_us`。`handle_tool_proximity` 里对非鼠标类笔工具
    （pen/eraser/…）进入 proximity 时置位并调用 `phoc_cursor_cancel_touch_points()`，把当时还按在屏上的
    真实触摸点逐一走正常取消路径（`handle_touch_cancel` → 客户端收 `wl_touch.cancel`、手势收
    `PHOC_EVENT_TOUCH_CANCEL`，最后补发 touch frame）；离开 proximity 时记下 `g_get_monotonic_time()`。
  - `handle_touch_down` 开头：若 `pen_in_proximity` 或离开后未满 **400 ms**（`PHOC_PALM_REJECT_GRACE_US`），
    直接丢弃该触摸 down（`g_debug "Palm rejection: ignoring touch down"`）。被丢掉的 down 不进入
    `phoc_cursor` 的 touch point 表，后续 motion/up/cancel 会因 `phoc_cursor_is_active_touch_id()` 为假被自然忽略。
  - 笔在非手写 app 里的触摸回退（0003/0004 的虚拟 touch id 100，走 `phoc_cursor_handle_tool_tip`）不经过
    `handle_touch_down`，所以不被掌托抑制影响。手写 app 的 tablet-v2 事件也照旧。
  - 暂无一键开关（始终生效）；笔靠近屏幕或离开后 400 ms 内的手指触摸会被当掌托吞掉。
- 上机验证（2026-12-31 00:20，Phosh 竖屏主屏，home 图标“计算器”作为触摸目标）：
  - 用 `xtouch`（uinput 触摸屏，坐标按竖屏映射 `px=1920-Y, py=X`：计算器图标屏幕 (412,382) →
    `xtouch 1538 412 80`）点计算器图标：`gnome-calculator` 启动（基线触摸正常）。
  - 用 `xhover`（uinput 平板笔，`BTN_TOOL_PEN=1` 悬停 9 s，无 tip）悬停期间用 `xtouch` 点同一图标：
    进程未启动（`pgrep` 为空），`grim` 截图仍是主屏 1.74 MB（基线图标启动后是计算器界面 72 KB）。
  - 悬停结束、等笔进程退出再等 1 s（超过 400 ms 宽限）后再次 `xtouch` 点击：`gnome-calculator`
    启动（pid 36928）、截图变计算器界面 —— 触摸恢复。
  - 调试时曾临时在 `seat.c` 加 `g_message("DBG ...")` 并开 `G_MESSAGES_DEBUG="phoc-seat phoc-wlroots"`，
    已全部还原（/etc/environment 恢复 `/root/environment.bak-palm`，最终二进制 `strings` 无 DBG）。
- 测试踩坑（libinput 1.33 的 proximity timer quirk）：`libinput-plugin-tablet-proximity-timer.c`
  对所有平板笔设备在 `BTN_TOOL_PEN=1` 后若 **50 ms 内没有新事件**，会注入 `BTN_TOOL_PEN=0`
  强制 proximity-out（它假设真实笔悬停时会每 ~2 ms 连续发包）。所以 uinput 笔测试程序必须在悬停期间
  持续发事件（`xhover` 每 10 ms 重发一次 `ABS_DISTANCE`），只发一帧的话 50 ms 后就被 libinput 判离屏，
  表现为“掌托抑制没生效”。真实 Wacom 笔不受影响。
  - 另：libinput 会忽略缺 `resolution` 的平板设备（`missing tablet capabilities: resolution`），
    uinput 设备要用 `UI_ABS_SETUP` 给 ABS_X/ABS_Y 设非 0 resolution（`xhover.c` 设 100）。

## 18. Android 风格屏幕键盘：布局 + 候选条贴在键盘上方（2027-01-01）

反馈“仿照 Android 的输入法”后重做了 wvkbd 布局和 fcitx5-gtk 候选窗。

### 18.1 wvkbd：`patches/wvkbd/0002-wvkbd-android-ime-layout.patch`

- **布局**（`layout.mobintl.h`，`keys_full` 与 `keys_landscape` 共用；平板的
  `[Landscape]` 改为指向 `keys_full`）：4 行大键，去掉 Esc/Ctrl/方向键行和
  数字行：
  - 行 1 `q w e r t y u i o p`；行 2 两侧半格留白 + `a s d f g h j k l`；
  - 行 3 `⇧ z x c v b n m ⌫`；
  - 行 4 `?123`、`中/英`、`,`、空格（宽 3.2）、`.`、`Hide`、`⏎`。
  - 键间隙 `KBD_KEY_BORDER` 2→3，圆角 `DEFAULT_ROUNDING` 5→9，字号
    `DEFAULT_FONT` `Sans 14`→`Sans 18`（暗色主题沿用原配色：字符键亮灰、
    功能键深灰）。
  - 高度由 `wisdom-osk` 传：竖屏 `-H 400`（4×100 px）、横屏 `-L 320`
    （4×80 px）；`--margin-bottom 48` 的含义在 0003 改为键盘窗口底部的
    home-bar 条带（见 §18.4）。
- **`?123` 页**（`keys_special`）：行 1 数字 `1`–`0`；行 2
  `- / : ; ( ) ¥ & @ "`；行 3 `#+= * ' ! ? ， 。 ⌫`；行 4 `ABC`、`中/英`、
  `,`、空格、`.`、`Hide`、`⏎`。
- **`#+=` 页**（`keys_specialpad`，复用原 SpecialPad 槽位）：行 1
  `~ \ | < > [ ] { } =`；行 2 `+ - _ * / % ^ $ # €`；行 3
  `?123 ° 《 》 “ ” ‘ ’ ⌫`；行 4 同 `?123` 页。
- 符号键用 wvkbd 的 `Copy` 键类型（临时 keymap 把 COMP 键映射成该 unicode
  keysym），标签与实际输出完全一致；`?123`/`#+=`/`ABC` 用 `Layout`/
  `BackLayer` 直接切页，不依赖层循环。
- **`中/英`** 键：`Code KEY_SPACE` + `.code_mod = Ctrl`，即发 Ctrl+Space 触发
  fcitx5 的 `TriggerInputMethod`（在拼音与 keyboard-us 间切换）。
  顺手修了 `keyboard.c` `kbd_unpress_key` 的旧 bug：带 `.code_mod` 的键
  按下时用 `key_mods` 按住了修饰键，松开时只在 `kb->mods` 里找、从不释放
  （`<`/`>` 的 AltGr 键也受此影响），现在按完会释放修饰键并重发 modifiers。
- **Shift**（`main.c` `handle_shift_press`）：单击=一次性 Shift（下一键后
  自动抬起，原有行为）；400 ms 内双击=Caps Lock（字母键与符号页标签保持大写，
  Shift 键不高亮）；Caps Lock 开着时再按 Shift=关闭 Caps 并重新挂起一次性
  Shift。
- **长按退格连删**（`main.c`）：按住 `⌫` 450 ms 后每 55 ms 发一次
  release+press 的 KEY_BACKSPACE，松开/滑出该键/取消触摸即停；主循环
  `poll` 按重复定时器设超时。
- **切换离开字母页清 Shift**（`keyboard.c` `kbd_clear_shift_latch`）：
  `?123`/`ABC` 等 Layout/BackLayer 键会丢掉已锁存的 Shift，避免符号页的
  Copy 键在 Shift 下走到未设置的 shift_code。
- 编译：`scripts/build-wvkbd.sh` 在 0001 之后套用 0002（以 `key_is_backspace`
  判重）。平板二进制 `/usr/local/bin/wvkbd-mobintl` md5
  `d5a4c887086e4664bddd3ec057549066`。

### 18.2 候选条贴在键盘上方（fcitx5-gtk 0002 + 状态文件）

- `patches/fcitx5-gtk/0002-fcitx5-gtk-candidate-strip-above-osk.patch`：
  仍只在 `FCITX_GTK_LAYER_POPUP` 存在时启用 layer-shell 候选窗；若
  `$WISDOM_OSK_STATE`（默认 `$XDG_RUNTIME_DIR/wisdom-osk.state`）存在，则
  候选窗改为**底部锚定、左右锚定铺满整宽**，`margin-bottom = 键盘高度 +
  keyboard margin`（按屏幕宽高比选竖屏/横屏高度），`draw()` 用实际分配宽度
  绘制整条背景并让候选从左侧排起、翻页箭头贴右端（Android 候选栏样式）；
  状态文件不存在（键盘收起）时退回 0001 的光标跟随定位。窗口仍为 overlay 层
  全宽条，完整盖住键盘上沿，触摸命中区域由 paint 计算的候选矩形决定。
- 状态文件由 wvkbd 0002 写：`show()` 写 `"%u %u %d"`（竖屏高、横屏高、
  margin），`hide()` 删除；`wisdom-osk --hide` 杀掉进程后也会删除（Hide 键
  路径在 wvkbd 内走 `hide()` 删除）。`wisdom-osk` 启动 wvkbd 时传
  `WISDOM_OSK_STATE` 环境变量（同一路径，GTK 应用默认用 XDG_RUNTIME_DIR）。
- `FCITX_GTK_LAYER_POPUP=1` 从只对 phosh 进程（phosh 0004）改为写入
  `/etc/environment`（`apply.sh` 与 `files/etc/environment`），所有 GTK 应用
  的候选窗统一走 layer-shell（Qt 应用仍走 fcitx5-qt 自己的候选窗）。
- 候选窗外观：新增 `files/etc/fcitx5/classicui.conf`（安装到
  `~/.config/fcitx5/conf/classicui.conf`）：`Font=Sans 16`（原默认 Sans 10
  太小）、`Theme=default-dark`（原默认白底，和深色键盘不搭）、
  `Vertical Candidate List=False`。
- 编译：`scripts/build-fcitx5-gtk.sh` 在 0001 后套用 0002（以 `readOskState`
  判重），需要 5.1.8 原始 tarball（`fcitx5-gtk.tar.gz`）。平板
  `/usr/lib/gtk-3.0/3.0.0/immodules/im-fcitx5.so` md5
  `4a39e61c19b2d9d55293784381e4cb19`。

### 18.3 上机实测（2027-01-01 02:03–02:11，竖屏 Phosh 搜索框与 mousepad）

- 新装并重启 LightDM 后点 Phosh 搜索框：自动弹出 4 行 Android 布局；键位
  像素测量：四行 y 带 1207–1348 / 1357–1498 / 1507–1648 / 1657–1798
  （物理 1200×1920，行距 150 px=100 逻辑 px×1.5），行 1 十个字母键等宽
  （中心 59,179,…,1139），行 4 `?123`(88) `中/英`(240) `,`(360) 空格(619)
  `.`(878) `Hide`(992) `⏎`(1123)。（注意：`xtouch` 传 `1920-Y X` 即等于
  物理截图的 `(X,Y)`；`xdtap` 同参数，`xtouch` 单次含 300ms 设备创建延迟，
  测双击要用 `xdtap`。）
- 点 `n i h a o`：搜索框内联预编辑 `ni hao`，键盘正上方出现整宽深色候选
  条 `1. 你好 2. 👋 3. 你毫 4. 你号 5. 你 6. 你耗 7. 拟好` + 右侧翻页箭头；
  点第 1 候选上屏“你好”，候选条消失、键盘保留（下层应用内显示原光标位置
  不变）。
- `?123` 页 / `#+=` 页切换与截图正常；按 `¥`、`(`、`1` 分别正确输出（中文
  模式下 fcitx5 对部分 ASCII 标点做全角转换）；`ABC` 返回字母页。
- `中/英` 切换：点一次后键入 `a b c` 直接上屏 `abc`（无候选）；再点一次回到
  拼音，`Z` 候选条显示 `1. Z`、`W` 显示 `1. W`（大写字母仍走 fcitx 预编辑）。
- Shift 单击：字母与 `,`/`.` 标签变大写/`'`/`?`、Shift 高亮，按 `z` 后
  自动回落小写；双击（`xdtap 343 89 120 40`）：全部字母大写且 Shift 不高亮
  （Caps Lock），再点一次 Shift 退出 Caps 并挂起一次性 Shift、输入一个字母后
  回落。
- 长按 `⌫`（`xtouch 343 1111 800`）：`abcZxWE`（连同符号约 10 字符）在
  800 ms 内被连续删到只剩 `你好`，说明 450 ms 后 55 ms 间隔的重复生效。
- `Hide` 键：点击后 wvkbd 退出、状态文件被删；再点 mousepad 文档区 →
  fcitx Reset 触发键盘重新弹出、状态文件写回 `400 320 48`。
- mousepad（普通 GTK 应用）：点文档获得焦点自动弹键盘；打 `nihao` 时页面
  顶部内联 `ni hao` 预编辑，同时键盘上方整宽候选条与 Phosh 搜索框完全一致；
  点 `?123` 前先锁存 Shift 再切页，符号页未受 Shift 影响（修复生效）。
- 未做物理横屏实测（平板竖放）：横屏沿用同一套 `keys_full` 布局与 `-L 320`，
  候选条按 `mon.width > mon.height` 取 320，代码路径与竖屏一致。
- 安装产物：`/usr/local/bin/wvkbd-mobintl`、`/usr/local/bin/wisdom-osk`、
  `~/.config/fcitx5/conf/classicui.conf`、`/etc/environment` 追加
  `FCITX_GTK_LAYER_POPUP=1`、`im-fcitx5.so`。

### 18.4 键盘底部空白修复：贴底 + home indicator（2027-01-01 02:20）

- 反馈“键盘底部会有空出来的”：实测 1200×1920 竖屏下键盘表面只到物理
  y=1804，下面 **116 px（≈77 逻辑 px）** 是壁纸/应用画面：其中 48 逻辑 px
  是 `--margin-bottom 48`，另外约 30 逻辑 px 是 Phoc 把非独占 layer 表面
  抬到 Phosh home bar 的 exclusive zone（`PHOSH_HOME_BAR_HEIGHT=30`）之上
  （`exclusive_zone` 默认 0 表示避让）。候选条也因此被同样抬高，之前只是
  恰好贴着键盘顶。
- `patches/wvkbd/0003-wvkbd-full-bleed-bottom-bar.patch`：
  - `--margin-bottom` 不再用 layer-shell margin 留缝，而是键盘表面本身多出
    底部条带（`keyboard.h = 键盘高 + margin_bottom`，`struct kbd` 新增
    `pad_bottom`）；按键仍按 `h - pad_bottom` 排 4 行，`kbd_draw_layout`
    的背景铺满整个表面直到屏幕底边。
  - 非独占时 `zwlr_layer_surface_v1_set_exclusive_zone(-1)`（Phoc 的
    `arrange_layer` 对 -1 用 full_area），表面可以真正贴到屏幕底边。
  - 输入区域用 `wl_surface_set_input_region` 只覆盖按键区
    （`0,0,w,height`），底部条带对触摸透明：从底边上划仍会落到下面
    Phosh home bar 表面，上划进概览的手势不受影响。
  - 在底部条带里画了和 Phosh 一样的白色圆角 home 指示条（145×4 逻辑 px、
    圆角 2、中心距底边 15 px，实测物理 x 492–706 / y 1894–1900，与 Phosh
    自己的指示条一致），键盘弹出/收起时指示条位置不跳。
- `patches/fcitx5-gtk/0003-fcitx5-gtk-ignore-exclusive-zones.patch`：候选窗
  `gtk_layer_set_exclusive_zone(-1)`，不再被 home bar exclusive zone 抬
  30 逻辑 px，底锚候选条正好落在键盘顶（物理 y 1248）。
- `scripts/build-wvkbd.sh` / `scripts/build-fcitx5-gtk.sh` 在 0002 之后套用
  各自 0003（判重标记 `pad_bottom` / `gtk_layer_set_exclusive_zone`）。
- 上机实测（2027-01-01 02:19–02:23，竖屏，重启 LightDM 加载新 im 模块）：
  - 键盘背景从物理 y=1248 连续到 1919（无壁纸缝）；四行按键带
    1252–1393 / 1402–1543 / 1552–1693 / 1702–1843，底部条带 1844–1920；
    白色指示条 x 492–706、y 1894–1900，居中 (599) 与 Phosh 原指示条重合。
  - Phosh 搜索框打 `nihao`：候选条背景 y 1180–1247、键盘顶 y 1248，两者
    紧贴无空隙也无遮挡；点击候选条第 1 项仍正常上屏。
  - mousepad 里打 `ma` → 候选条 `1. 吗 2. ma 3. 马 4. 🐎 5. 🐴 6. 嘛
    7. 妈`，点第 1 候选上屏“吗”。
  - 键盘弹出时从底部白条处上划（`xtouch swipe 40 600 1320 600 400`）→
    Phosh 概览打开并显示 mousepad 卡片及关闭按钮；点卡片回到 mousepad，
    键盘自动重新弹出。
  - 产物 md5：`/usr/local/bin/wvkbd-mobintl`
    `94c29e3b4c5eb03363c8da17593e2566`、`im-fcitx5.so`
    `300b5de8a92e3cf04159ed603028d21b`。

---

## 19. 场景性能档 wisdom-profile（2027-01-02，已上机实测）

用户定稿：键盘维持 0003 现状、笔记暂不动，优先 1（待机功耗）、4（场景性能档）、6（B站/浏览器闭环）。

`strings /usr/lib/phosh/phosh` 确认 Phosh 0.59 **只**用 libupower-glib 与
`net.hadess.SensorProxy`，并不消费 `net.hadess.PowerProfiles`；因此快捷设置
无法复用，改为「开机默认省电档 + 应用自动切档 + 应用网格手动档」。

新增 `files/usr/local/bin/wisdom-profile` +
`files/etc/systemd/system/wisdom-profile.service` +
`files/etc/dbus-1/system.d/org.wisdom.Profile.conf`：
以 `Type=dbus` 接管 `net.hadess.PowerProfiles`（`apply.sh` 先 mask 原
`power-profiles-daemon.service`），并暴露 `org.wisdom.Profile` 给 CLI/应用；
把 PPD 三档映射到真实 sysfs 上限：

| 入口 | GPU | A73 | A53 | 用途 |
|---|---|---|---|---|
| `power-saver` → `lite` | ≤428 MHz | ≤1352 MHz | ≤1014 MHz | 极省电手写 |
| `balanced` → `notes`（开机默认） | ≤500 MHz | ≤1400 MHz | ≤1200 MHz | 笔记/浏览 |
| `performance` → `draw` | 原始上限 845 | 原始 1768 | 原始 1586 | Krita/绘画全速 |
| `video`（仅 `org.wisdom.Profile`） | 原始 845 | ≤1400 MHz | ≤1200 MHz | MFC 硬解 B站，保 GPU 合成、不给 A73 boost |

- 首次启动把 cpufreq/devfreq 原始上限记入 `/var/lib/wisdom-profile/orig.json`
  （含 `available_frequencies`），`restore` 恢复原始；当前档记入 `last`。
- CPU 大/小核分组用 `scaling_available_frequencies` 的最大值（>1600 MHz 为
  A73），避免被限频后重新分组错乱。频率选择取不超过目标档的最近支持值。
- 单位统一为 kHz：cpufreq sysfs 是 kHz，devfreq sysfs 是 Hz，读写时按路径
  归一化（`to_khz()`），否则 GPU 的 343000000 Hz 会误判为大于 500000 kHz。
- CLI：`wisdom-profile` 查看、`wisdom-profile notes|draw|video|lite|restore`、
  `wisdom-profile ppd balanced`；普通用户 alarm 经 D-Bus 策略可直接切档。
- 场景联动：`krita` wrapper 打开时自动 `draw`、退出恢复；`bili` 播放时自动
  `video`、退出恢复。应用网格增加"性能档"图标
  （`wisdom-profile-cycle`：notes → draw → video → lite）。
- 上机实测（2027-01-02 21:31–21:34，root 与 alarm 均通过）：

  | 档 | A73 (cpu6/7) | A53 (cpu0–5) | GPU (11500000.gpu) |
  |---|---|---|---|
  | `notes` | 1352 MHz | 1144 MHz | 450 MHz |
  | `draw` | 1768 MHz | 1586 MHz | 845 MHz |
  | `video` | 1352 MHz | 1144 MHz | 845 MHz |
  | `lite` | 1352 MHz | 1014 MHz | 343 MHz |

  `busctl --system get-property net.hadess.PowerProfiles ... ActiveProfile`
  返回 `s "balanced"`；alarm 用户 `wisdom-profile draw` 成功。
- 依赖：python3-gi（Gio/GLib，系统已有）。

## 20. B站与浏览器闭环（2027-01-02，已上机实测）

`files/usr/local/bin/bili` 增强：

- 画质记忆：`--quality 720` 或 `--quality 1080 hev1` 写入
  `~/.config/bili/quality`，下次直接沿用；`BILI_MAX_HEIGHT`/`BILI_QUALITY` 仍可临时覆盖。
- 播放列表：`-p URL` 用 `yt-dlp --flat-playlist` 列出条目后逐条播放（按 q 跳下一条）。
- 历史与桌面入口：`~/.local/state/bili/history` 保留最近 30 条去重记录；
  `bili --prompt`（桌面图标无参启动即调用）提供链接输入 + 剪贴板 B站链接预填 +
  历史列表点选；`bili --history` 命令行查看。`bili.desktop` 改为 `Exec=bili %u`
  并声明 `x-scheme-handler/bilibili`、`x-scheme-handler/b23.tv`，`apply.sh`
  以 alarm 用户 `xdg-mime default` 关联。
- 场景联动：播放前切 `wisdom-profile video`，退出（含 INT/TERM）恢复进入前的档。

`wisdom-linux-p200/target/image/overlay/etc/firefox/policies/policies.json`
补 4 项低内存/省电策略（均 `Status: default`，允许用户在 about:config 改）：
`browser.cache.memory.capacity=98304`（96 MiB）、
`browser.tabs.min_inactive_duration_before_unload=300`（5 min）、
`browser.sessionstore.interval=30000`、`media.autoplay.default=1`（阻止有声自动播放）。

上机实测（21:38–21:42）：`bili --version`、`--quality 720/1080 avc1` 写入
`~/.config/bili/quality`；`bili -s "猫"` 实际解析并播放 B站 H.264 流，
播放中 `wisdom-profile` 为 `video`（GPU 845 MHz / CPU notes 级），退出后自动
恢复 `notes`（GPU 450 MHz）；`xdg-mime query default x-scheme-handler/bilibili`
返回 `bili.desktop`；`bili --prompt` 所需 GTK3/Gdk 模块可用。搜索词/短链
播放时额外解析真实 URL 与标题写入 `~/.local/state/bili/history`（最多 30 条）。

## 21. 待机功耗排查（2027-01-02，进行中）

新增 `files/usr/local/bin/wisdom-power-probe`：
`wisdom-power-probe [LABEL] [SECONDS]` 每 2 s 采样电池 `current_now` 并输出
n/中位数/最小/最大；`--snapshot` 输出运行中服务、CPU/devfreq 当前频率、温度、Top CPU/RSS。
**只读小文件，绝不读 `clk_summary`/`pm_genpd_summary`/`regulator_summary`**
（此前读这些聚合文件导致平板内核卡死）。

**关键发现 1：`idle-delay=0`（永不自动熄屏）**。GSettings 默认从不被 Phosh
熄屏，屏幕与 DECON/GPU 常亮是日常耗电大头（开屏 ~336 mA vs 熄屏低得多）。
新增 `files/usr/share/glib-2.0/schemas/90-wisdom.gschema.override`
把 `org.gnome.desktop.session idle-delay` 设为 120 s（`lock-enabled` 保持
false，拿笔即回会话），`apply.sh` 安装并 `glib-compile-schemas`，上机已验证
`gsettings get` 返回 `uint32 120`。

**关键发现 2：USB 供电时无法直接读待机电流**。插着 USB 串口时 fuel gauge
状态为 `Charging`：亮屏充电电流 ~193 mA，熄屏后 ~452 mA（升幅 ~260 mA 即
屏幕/合成省下的功耗）。要测真实放电电流必须拔掉 USB 供电。

新增 `files/usr/local/bin/wisdom-power-idle-log`：无人值守六阶段对照
（baseline 45 s → nowifi → nobt → nosensor → lite → restore），每 3 s 写
`/var/log/wisdom-power-idle.log` 一行 `elapsed,phase,current_uA,voltage_uV,status,capacity`，
结束时自动恢复 Wi-Fi/BT/iio-sensor-proxy/notes；由 `systemd-run` 启动，
拔 USB 后仍在本机记录，插回 USB 后经串口读取并分析。

**上机实测（21:47:34 拔线，276 s，每阶段 15 个样本，median 放电电流）：**

| 阶段 | 中位 | 最小–最大 | 结论 |
|---|---|---|---|
| baseline（熄屏，Wi-Fi/BT 开，notes） | 131.8 mA | 109.4–441.4 | 拔线瞬间唤醒造成高尖峰 |
| nowifi（关 Wi-Fi） | 111.3 mA | 106.7–179.2 | Wi-Fi 约省 20 mA |
| nobt（再关 BT） | 111.8 mA | 104.2–165.8 | 蓝牙无显著差异 |
| nosensor（停 iio-sensor-proxy） | 111.3 mA | 106.9–159.4 | 传感器代理无显著差异 |
| lite（切 lite 档） | 112.1 mA | 104.7–203.1 | DVFS 上限对熄屏底电流无影响 |
| restore（恢复 Wi-Fi/BT/notes） | 169.4 mA | 110.8–355.0 | 恢复联网瞬间尖峰 |

稳定熄屏底电流 **~110–112 mA**（3.8 V ≈ 0.42 W，4200 mAh 理论约 38 h）；
屏幕常亮约 336 mA（约 12.5 h），所以 `idle-delay` 0→120 s 是最大单点收益
（熄屏省去 ~220 mA 的显示/合成开销）。熄屏时 `bl_power=4` 背光已断电，
`brightness=103` 只是保存值，不是亮着。

软件侧（蓝牙、传感器代理、DVFS 档位）对熄屏底电流基本无贡献（±1 mA），
剩余 ~110 mA 来自常开硬件域：DECON/显示面板、PMIC rails、以及无 suspend /
无 Exynos CPU idle v2 的 CPU 空闲态（见 `wisdom-linux-p200/docs/POWER.md`
§7–§8）；要继续降只能做内核级 cpuidle port，风险比收益高，暂不动。
Wi-Fi 的 ~20 mA 是联网必要成本，暂不牺牲连接稳定性去开 aggressive powersave。

顺手屏蔽两个无定位/无打印场景的常驻服务：`avahi-daemon.service` 与
`geoclue.service`（`apply.sh` 同步固化），`systemctl --failed` 为空，
`MemAvailable ≈ 1.54 GB`。

---

## 22. 充电、mpv 触控与 Firefox 触控偏好（2027-01-02 23:00–23:40）

**22.1 Type-C 充电 / PD 协商**
- 实测（COM23 串口，`/sys/class/power_supply/`）：`s2mu004-charger` 报
  `POWER_SUPPLY_INPUT_CURRENT_LIMIT=500000`、`CONSTANT_CHARGE_CURRENT_MAX=450000`、
  `usb_type=[C]`，fuel gauge 充电电流 446–459 mA @ 3.897 V，电量 46%。
  说明当前接的是**非 PD 的 500 mA Type-C 源**，慢充来自供电端而非驱动故障。
- 此前每次插拔都有 3 次 `PD sink attached without contract, sent Hard Reset`，
  会把 VBUS 反复拉低，是 USB 口"插拔才恢复"的直接原因。`wisdom-charger.c`
  在 Hard Reset 条件增加 `!c->rp_level`：当 Rp 探测已确认是 500 mA 非 PD 源时
  跳过无意义的 Hard Reset（PD 源仍照常握手）。构建机重编模块
  （md5 `0bbfe464501bf5945c77fa8cd3761e4b`），平板备份旧模块后重载并永久安装到
  `/lib/modules/6.18.65-wisdom+/extra/wisdom-charger.ko`；重载后日志只剩一次
  `PD status`，不再有 Hard Reset，限流仍 500000 µA、充电 459 mA。
- 真正的快充需换 **PD 或 5 V/1.5 A 以上的充电头与完整 C-to-C 线**，验收看
  `input_current_limit` 变为 1500000/2500000 或 dmesg 出现 `PD PS_RDY, input limit`。

**22.2 mpv / bili 触控绑定**
- 新增 `files/etc/mpv/input.conf`（`apply.sh` 安装到
  `/home/alarm/.config/mpv/input.conf`）：`MBTN_LEFT cycle pause`、
  `MBTN_LEFT_DBL cycle fullscreen`、`MBTN_RIGHT quit`、滚轮音量与 ±10 s 快进。
  `bili` 增加 `--input-builtin-dragging=no`，避免按住拖动反复触发暂停。
- IPC `keypress MBTN_LEFT` / `MBTN_LEFT_DBL` 实测分别切换 `pause` 与
  `fullscreen`，证明绑定生效。
- 自动化触摸注入（`xtouch`）在当前横屏下未送达 mpv 窗口：`WAYLAND_DEBUG=1`
  显示 mpv 已绑定 `wl_touch#41` 但收不到 `wl_touch.down`，且 `mouse-pos` 不动；
  `penstate.py` 确认 Wacom `PEN=0`（掌托抑制未介入），虚拟 uinput 设备在当前
  内核/udev 下未在 `/proc/bus/input/devices` 出现。故**真机手指轻点暂停/双击
  全屏仍待用户验收**，不从注入失败反推真机失效。

**22.3 Firefox 触摸偏好**
- `policies.json` 显式固化 `dom.w3c_touch_events.enabled=1`、
  `apz.allow_zooming=true`、`apz.allow_double_tap_zooming=true`（与默认值一致，
  防止后续配置漂移），保证 Phosh/Wayland 下触摸滚动、双击缩放与长按菜单可用；
  真机手势体验待用户验收。

---

## 23. 终端触摸滚动与 Hide 后键盘回弹（2027-01-02 23:45）

用户反馈：在当前界面（GNOME Console / `kgx` 终端）**无法上滑**，按键盘 Hide
隐藏后也不行，系统又"检测到终端"把键盘弹了回来。

- **根因（上游 bug）**：GNOME Console 用 VTE4。VTE 的
  `Widget::gesture_click_pressed` 在 bubble 阶段抢占每次按下的手势序列，父级
  `GtkScrolledWindow` 的 capture-phase 拖动/平移手势被拒绝，所以触摸屏上
  手指上滑**不会滚动终端内容**（GNOME GitLab `vte#2964`，被引用的
  `console#451`、`ptyxis#567` 同源）。触摸因此被当成一次点击 →
  fcitx 收到 `Reset` → `wisdom-osk-daemon` 把刚被 Hide 的键盘重新弹回，
  正好解释"上滑无效 + Hide 后又弹键盘"。
- **修复 1：终端入口**：系统已装 `xfce4-terminal 1.2.0`（GTK3 + VTE3）。新增
  `files/usr/share/applications/wisdom-terminal.desktop`（应用网格「终端（触摸滚动）」），
  `apply.sh` 安装；`kgx` 保留不动。
  *用户复核（23:59）：终端滚动其实没卡住，只是当时终端内可视高度/内容不足以滚动，
  上滑没有可滚动的内容，并非 VTE 缺陷导致；`xfce4-terminal` 入口保留作为替代终端。*
- **修复 2：`wisdom-osk-daemon` 的 Hide 冷却**：检测到 wvkbd 在仍有焦点上下文的
  情况下自行退出（即用户按了 Hide）后，`DISMISS_GRACE=0.8 s` 内忽略残余的
  `Reset`/`FocusIn`，不再立刻把键盘弹回；冷却期过后主动点击文本区仍正常弹回。
  修复版 daemon 已部署并重启（`systemd-run --user --unit=wisdom-osk-daemon`）。
- **顺带**：`/usr/local/bin/bilibili` 符号链接到 `bili`（终端里输
  `bilibili` 也能用；之前用户输入 `bilibili` 得到"未找到命令"）。从应用网格
  直接点「哔哩哔哩」仍是最省事的入口（剪贴板预填 + 历史）。
- 实测：新版 daemon 运行中；`xfce4-terminal` 能从会话启动并全屏显示。
  xfce4-terminal 的触摸上滑滚动与 Hide 冷却行为待用户手指验收。

---

## 24. B站触屏前端 wisdom-bili 与键盘终端页（2027-01-03 00:00）

用户反馈："日常用 bilibili 不会很舒服"、"键盘在终端下缺少很多东西"。

**24.1 `wisdom-bili` 触屏前端**（`files/usr/local/bin/wisdom-bili`）
- 替换纯输入框弹窗：`bili.desktop` 改为 `Exec=wisdom-bili %u`（带 URL 时直接播），
  `bili --prompt` 在图形会话中也转给 `wisdom-bili`，无图形环境仍退回 GTK 输入框。
- 界面：顶部搜索框（搜词走 B站公开搜索接口，粘贴/输入 BV 号或链接直接播）、
  热门 / 最近播放 两个标签、列表每行 160×90 封面（带 Referer 异步下载并缓存到
  `~/.cache/wisdom-bili/`）+ 标题（两行截断）+ UP主/时长/播放量；底部状态行。
- 数据源（平板实测 code 0，无需登录）：热门 `api.bilibili.com/x/web-interface/popular?ps=20&pn=1`；
  搜索 `api.bilibili.com/x/web-interface/search/type?search_type=video&keyword=...&page=1`
  （标题中的 `<em class="keyword">` 会清理）。1080P 仍复用 `bili` 的 Firefox cookie。
- 交互：点行 → 列表窗口保留并显示\"正在解析并启动播放…\" → `subprocess.run([bili, url])`
  全屏硬解播放（mpv 窗口覆盖列表）→ 播完直接回落列表并刷新「最近播放」；
  失败时状态栏显示错误；启动时焦点给列表而不是搜索框，**不会自动弹键盘**。
- 上机实测（23:56–23:57）：热门 20 条、封面全部加载、标题/UP主/时长/播放量正常，
  底部「共 20 条」，无键盘自动弹出。
- `bili` 仍保留 `--quality`、`-p`、`--history` 与 URL 命令行用法；`/usr/local/bin/bilibili`
  别名不变。

**24.2 键盘终端页（wvkbd 0004）**
- `patches/wvkbd/0004-wvkbd-terminal-page.patch`：新增 `Term` 布局，从 `#+=` 页的
  `Term` 键进入（替换原 `°` 键），4 行：
  - 第 1 行：`Esc`、`Tab`、`Ctrl`（latch 修饰键）、`←` `↑` `↓` `→`、`⌦`
  - 第 2 行：`~` `\` `|` `/` `-` `_` `$` `;` `:` `=`
  - 第 3 行：`` ` `` `<` `>` `&` `*` `?` `[` `]` `{` `}`
  - 第 4 行：`ABC`、`?123`、空格、`Hide`、`⏎`
  - Ctrl 作为修饰键可跨布局锁定，回到 ABC 页按 C/D/Z 可发 Ctrl+C 等。
- `scripts/build-wvkbd.sh` 自动套用 0004（判重 `keys_term`）；在平板上用
  `wvkbd.tar.gz` 重新构建并安装到 `/usr/local/bin/wvkbd-mobintl`。重启键盘后新布局生效
  （Term 页的手感待用户验收）。

**24.3 用户反馈修复（2027-01-03 00:02）**
- 反馈：\"bilibili点了之后闪退好像\"；终端上滑并无卡住，只是当前终端高度/内容不支持滚动。
- 根因 1：`wisdom-bili` 的 Wayland app_id 默认取 `prgname`（`wisdom-bili`），与桌面
  文件 ID `bili` 不匹配，phosh 反复报 `Could not find application for app-id 'wisdom-bili'`，
  应用网格无法把窗口关联到 app（打开反馈异常、窗口切换失效）。修复：`main()` 里
  `GLib.set_prgname(\"bili\")`，`bili.desktop` 补 `StartupWMClass=bili`。上机验证启动后
  phosh 不再报 app-id 错误。
- 根因 2：点视频时 `bili` 解析失败（当时日志 `bili: yt-dlp could not resolve: ...`，
  疑似 Firefox 占用 cookie DB 时 `--cookies-from-browser firefox` 失败），窗口隐藏后
  无提示直接回列表，观感像闪退。修复：
  * `bili` 新增 `ytdlp_stream()`：浏览器 cookie 方式失败时打印提示并匿名重试一次
    （画质可能降级但能播）；无效 BV 实测输出回退提示与错误后退出码 1。
  * `wisdom-bili` 播放时捕获 stderr，失败时在状态栏显示 `播放失败: <最后一行错误>`，不再静默；
    空参数（如桌面入口 `%u` 展开为空串）也打开列表而不是把空 URL 交给 `bili`。
- 重新部署 `wisdom-bili`、`bili`、`bili.desktop` 并用 `gtk-launch bili` 验证进程存活、
  无 app-id 告警；错误路径 `BV0000000000` 验证回退与报错正常。

**24.4 点视频闪一下与搜索 412（2027-01-03 00:20）**
- 用户反馈：点视频会"闪退一下然后才进视频"。根因：`wisdom-bili` 的 `play()` 先
  `self.hide()` 再跑 `bili`（yt-dlp 解析约 2–4 s），期间露出 Phosh 桌面/黑屏。
  修复：不再隐藏列表窗口，改为状态栏显示\"正在解析并启动播放…\"并刷新一次事件循环，
  mpv 窗口起来后自然盖住；mpv 退出后列表原样在下面。已部署，重启前端生效。
- 截图复核时发现搜索栏报 `搜索失败: HTTP Error 412: Precondition Failed`：
  B站搜索 API 现在要求 `buvid3`/`buvid4` 设备 cookie。修复：`wisdom-bili` 先请求
  `api.bilibili.com/x/frontend/finger/spi` 取 b_3/b_4，缓存到
  `~/.cache/wisdom-bili/cookies.json`，之后 `api()` 与封面请求统一带
  `Cookie: buvid3=...; buvid4=...`；热门/搜索也会检查 JSON `code` 并显示错误。
  实测 `porter robinson` 搜索返回 code 0、20 条。

---

## 25. 开源 Linux B站客户端调研与实测（2027-01-03 00:20）

用户问\"这是不是重复造轮子，有没有开源的 Linux 客户端\"。调研 + 本机实测：

| 项目 | 技术栈 / 许可 | Linux ARM64 | 本机实测 | 结论 |
|---|---|---|---|---|
| `wisdom-bili` + `bili`（自研） | Python/GTK3 列表 + yt-dlp + mpv | 本机 | 热门/搜索/历史/播放全通，MFC `v4l2m2m-copy` 硬解 | 目前唯一可靠触屏 + 硬解方案，薄壳（~380 行） |
| **GiliGili** (mengdehong) | Rust GPUI + libmpv，MIT，v0.2.0 | 有 arm64 AppImage（38.6 MB） | `APPIMAGE_EXTRACT_AND_RUN=1` **能运行**：推荐页封面/标题正常加载，RSS ≈ 187 MB，仅一条 Mesa panfrost AFBC warning；但桌面 4 列小触点布局、打开即触发 OSK 遮半屏 | 最轻的现成候选；触屏手感与播放硬解（二进制含 `hardware-decode`/`hwdecoptions`）待实测；AppImage 留在 `/home/alarm/Downloads/giligili/` |
| **wiliwili** (xfangfang) | C++/SDL2 + libmpv，GPL-3.0，触屏/手柄优先，AUR 含 aarch64，低画质解码 | v1.6.0 有 aarch64 flatpak（gl/gles2）与 switchroot-ubuntu AppImage | 该 AppImage 在本机**直接退出**（日志 `NvRm init failed`/`nvbuf_utils`，是 Tegra/switchroot 专用包） | 功能/触屏最对口，但需装 flatpak 或从源码编译（GLES2/3）；未验证 |
| **bilibili-linux** (msojocs) | 官方客户端 Electron 移植，MIT，arm64 deb/AppImage | 有 | 未装 | 功能最全但 Electron 重；硬解仅 VA-API，本机没有 → 软解，不适合 3 GB 日常 |
| BiliSail 哔帆 | Flutter + media_kit | 仅 Linux x64 | — | 架构不符 |
| bbhouse-qt / Bili-Space / bilimini | Qt+mpv / WebKitGTK / PySide6 | 无 ARM64 包或无内置播放器 | — | 不适合 |

结论：自研部分只是触屏壳 + MFC 硬解封装，不算重复造完整客户端；若要换现成客户端，
先实测 **GiliGili**（能跑、最轻），不行再考虑 **wiliwili** 源码编译（触屏设计最好，mpv 后端可配 `hwdec=v4l2m2m-copy`）。


