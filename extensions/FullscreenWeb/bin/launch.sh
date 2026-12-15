#!/bin/sh
# Kindle 原生 Chromium 全屏网页启动器
# 用法:
#   launch.sh <URL> [--keep-awake]
#   launch.sh stop
#
# 退出方式:
#   第 1 次按电源键 = 退出全屏网页并恢复系统栏、返回主页（保持亮屏）
#   第 2 次按电源键 = 正常进入屏保

URL="$1"
OPT="$2"
DIR=/mnt/us/extensions/FullscreenWeb
LOG=/dev/null
PIDFILE=/tmp/fsw-browser.pid
GUARDPID=/tmp/fsw-guard.pid
HIDDEN=/tmp/fsw-hidden
AWAKEFLAG=/tmp/fsw-keep-awake

XLUA="/mnt/us/koreader/luajit $DIR/bin/xwin.lua"
KLIBS=/mnt/us/koreader/libs

bar_ids() {
  xwininfo -root -tree 2>/dev/null \
    | grep -E 'titleBar_PAIRID|searchBar_A:kppTopChrome|bottomBar_KIWI' \
    | grep IsViewable \
    | awk '{print $1}'
}

hide_bars() {
  [ -x /mnt/us/koreader/luajit ] || return 0
  IDS="$(bar_ids)"
  echo "$IDS" > "$HIDDEN"
  [ -n "$IDS" ] && DISPLAY=:0 LD_LIBRARY_PATH="$KLIBS" $XLUA unmap $IDS
}

show_bars() {
  [ -x /mnt/us/koreader/luajit ] || return 0
  if [ -s "$HIDDEN" ]; then
    DISPLAY=:0 LD_LIBRARY_PATH="$KLIBS" $XLUA map $(cat "$HIDDEN")
    rm -f "$HIDDEN"
  fi
}

restore_ui() {
  if [ -e "$AWAKEFLAG" ]; then
    lipc-set-prop -i com.lab126.powerd preventScreenSaver 0 2>/dev/null
    rm -f "$AWAKEFLAG"
  fi
  show_bars
  lipc-set-prop com.lab126.pillow disableEnablePillow enable
  lipc-set-prop com.lab126.appmgrd start app://com.lab126.booklet.home
}

stop_browser() {
  if [ -f "$GUARDPID" ]; then
    kill "$(cat "$GUARDPID")" 2>/dev/null
    rm -f "$GUARDPID"
  fi
  if [ -f "$PIDFILE" ]; then
    kill "$(cat "$PIDFILE")" 2>/dev/null
    rm -f "$PIDFILE"
  fi
  killall kindle_browser 2>/dev/null
  sleep 1
  killall -9 kindle_browser 2>/dev/null
}

case "$1" in
  stop)
    stop_browser
    restore_ui
    exit 0
    ;;
  guard)
    BPID="$(cat "$PIDFILE" 2>/dev/null)"
    (
      lipc-wait-event com.lab126.powerd goingToScreenSaver,readyToSuspend >/dev/null 2>&1
      touch /tmp/fsw-powerpress
      touch /tmp/fsw-exit
    ) &
    EVPID=$!
    while [ ! -e /tmp/fsw-exit ] && kill -0 "$BPID" 2>/dev/null; do
      sleep 2
    done
    kill "$EVPID" 2>/dev/null
    rm -f /tmp/fsw-exit "$GUARDPID"
    sh "$DIR/bin/launch.sh" stop
    if [ -e /tmp/fsw-powerpress ]; then
      rm -f /tmp/fsw-powerpress
      sleep 2
      lipc-set-prop -i com.lab126.powerd powerButton 1
    fi
    exit 0
    ;;
esac

[ -n "$URL" ] || exit 1

{
  lipc-set-prop com.lab126.appmgrd stop app://com.lab126.browser
  stop_browser
  rm -f /tmp/fsw-exit /tmp/fsw-powerpress

  export DISPLAY=:0
  export XDG_CONFIG_HOME="/mnt/us/system/browser/"

  # 自动读取屏幕分辨率，读取失败则回退到 1072x1448
  SCREEN_SIZE="$(xrandr 2>/dev/null | awk '/\*/{print $1; exit}')"
  [ -n "$SCREEN_SIZE" ] || SCREEN_SIZE="1072x1448"

  B=/usr/bin/chromium/bin
  W=/tmp/fsw-chromium
  rm -rf "$W"
  mkdir -p "$W"
  cp /usr/bin/chromium/lib/ld-linux-armhf.so.3 "$W/ld.so"
  for f in icudtl.dat kindle_browser.pak natives_blob.bin v8_context_snapshot.bin libchromium.so libkindle_common.so; do
    ln -s "$B/$f" "$W/$f"
  done

  lipc-set-prop com.lab126.pillow disableEnablePillow disable

  if [ "$OPT" = "--keep-awake" ]; then
    lipc-set-prop -i com.lab126.powerd preventScreenSaver 1 2>/dev/null
    touch "$AWAKEFLAG"
  fi

  "$W/ld.so" \
    --library-path /usr/bin/chromium/bin:/usr/bin/chromium/lib:/usr/bin/chromium/usr/lib:/usr/lib/ \
    "$B/kindle_browser" \
    --no-zygote --no-sandbox --single-process --skia-resource-cache-limit-mb=64 \
    --disable-gpu --in-process-gpu --disable-gpu-sandbox --disable-gpu-compositing \
    --force-device-scale-factor=2 --js-flags="jitless" \
    --content-shell-hide-toolbar --content-shell-host-window-cord=0,0 \
    --force-gpu-mem-available-mb=40 --enable-low-end-device-mode --enable-low-res-tiling \
    --disable-site-isolation-trials --enable-proxy-on-wan \
    --user-agent="Mozilla/5.0 (X11; U; Linux armv7l like Android; en-us) AppleWebKit/531.2+ (KHTML, like Gecko) Version/5.0 Safari/533.2+ Kindle/3.0+" \
    --enable-grayscale-mode --content-shell-host-window-size="$SCREEN_SIZE" \
    "$URL" >> "$LOG" 2>&1 &
  echo $! > "$PIDFILE"

  sh "$DIR/bin/launch.sh" guard >> "$LOG" 2>&1 &
  echo $! > "$GUARDPID"

  # 等待系统栏窗口就绪后隐藏（最多约 15 秒）
  i=0
  while [ "$i" -lt 15 ]; do
    sleep 1
    if [ -n "$(bar_ids)" ]; then
      hide_bars
      break
    fi
    i=$((i + 1))
  done
} >> "$LOG" 2>&1
