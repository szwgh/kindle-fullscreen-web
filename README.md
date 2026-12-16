# Kindle Fullscreen Web (Kindle 全屏网页启动器)

利用 Kindle 系统自带的 Chromium 内核（`kindle_browser`），在越狱后的 Kindle 上**真正全屏**运行网页应用（隐藏状态栏、顶部工具条与底部栏）。

适合用于：
- **微信读书网页版**（合规官方网页入口，不走第三方逆向接口）
- **自定义全屏浏览器**（支持任意网页输入跳转，双指/三指长按唤出菜单）
- **墨水屏仪表盘 / 报表**（Home Assistant、天气、日历、股票、监控看板等）
- **离线小工具**（内置极简黑白高对比度**离线番茄钟**与**离线万年历**，飞行模式可用）

---

## 前置要求

1. **已越狱的 Kindle**，并已安装 **KUAL**。
2. **固件版本**：需要自带 Chromium 浏览器内核的固件（如 **5.16.4 及以上**，已在 KPW4 `5.18.1.1.1` 上实测通过）。
3. **KOReader**：脚本通过 `/mnt/us/koreader/luajit` 调用系统 `libX11.so.6` 隐藏系统顶部/底部栏位，并运行 CDP 桥接守护以注入多指长按自定义菜单（未安装 KOReader 时网页仍可打开，但栏位隐藏与手势菜单不可用）。

---

## 安装步骤

1. 用数据线将 Kindle 连接到电脑。
2. 下载本仓库，将 `extensions/FullscreenWeb` 整个文件夹复制到 Kindle 根目录的 `extensions/` 下（即 `/mnt/us/extensions/FullscreenWeb/`）。
3. 安全弹出 Kindle 并拔掉数据线。
4. 在 Kindle 上打开 **KUAL** → **全屏网页 (FullscreenWeb)**，选择 **启动全屏浏览器（默认页）**（或直接选 **微信读书**、**番茄钟**、**万年历**）。

---

## 浏览器内自定义菜单（双指/三指长按）

在全屏浏览任意页面时，**用 2 指或 3 指按住屏幕约 0.6 秒**（或长按屏幕右上角隐形区域 0.9 秒），即可弹出黑白高对比度自定义菜单：

1. **输入网址**：弹出网址输入框，自动调起 Kindle 键盘，直接访问任意网页。
2. **微信读书 ✓**：官方网页版（默认首页带勾选标记，支持点击右侧按钮切换默认首页）。
3. **番茄钟**：内置离线墨水屏专注计时器（自动开启防熄屏）。
4. **万年历**：内置离线墨水屏万年历（含公历月历、农历、星期、节气与时钟，自动开启防熄屏）。
5. **退出浏览器**：位于菜单最底部，点击后恢复系统栏位并返回 Kindle 主页。

---

## 电源键退出方式

除了通过菜单底部的「退出浏览器」按钮退出外，依然支持电源键快捷退出：

- **第 1 次按电源键**：退出全屏网页、自动恢复系统栏位并返回 Kindle 主页（保持亮屏）。
- **第 2 次按电源键**：正常进入屏保。

---

## 自定义你自己的全屏网页 / 报表

编辑 Kindle 上的 `extensions/FullscreenWeb/menu.json`，照格式增加菜单项即可：

```json
{
  "name": "我的数据看板",
  "priority": 2,
  "action": "/bin/sh /mnt/us/extensions/FullscreenWeb/bin/launch.sh https://your-dashboard.example.com/",
  "exitmenu": true
}
```

如果用于**番茄钟 / 桌面时钟 / 常亮看板**，可以在网址后加上 `--keep-awake` 参数防止自动熄屏：

```json
"action": "/bin/sh /mnt/us/extensions/FullscreenWeb/bin/launch.sh file:///mnt/us/extensions/FullscreenWeb/apps/pomodoro.html --keep-awake"
```

---

## 原理说明

整体实现原理非常简单，核心只有不到百行的 Shell 与 Lua 脚本：

1. 使用 Chromium 自带动态加载器直接运行 `/usr/bin/chromium/bin/kindle_browser`，传入 `--content-shell-hide-toolbar`、`--content-shell-host-window-cord=0,0` 以及通过 `xrandr` 自动识别的屏幕分辨率。
2. 通过 `lipc-set-prop com.lab126.pillow disableEnablePillow disable` 与 `xwin.lua`（LuaJIT FFI 调用 `XUnmapWindow`）隐藏 `JunoStatusBarDriver`、`kppTopChrome` 与 `kppBottomChrome` 窗口。
3. 后台通过 `lipc-wait-event com.lab126.powerd` 监听电源键事件，退出时自动 `XMapWindow` 恢复系统界面并回到主页。

> **其他机型适配提示**：如果你的 Kindle 不是 KPW4（或固件版本不同导致窗口名、浏览器路径有差异），可以让豆包、DeepSeek 等 AI 参考本仓库的 `launch.sh` 和 `xwin.lua` 代码，帮你适配对应机型的实现。

---

## 免责声明

本项目仅调用 Kindle 设备自身已有的系统组件，不修改系统分区。请自行评估越狱设备的使用风险。
