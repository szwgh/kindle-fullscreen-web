#!/bin/sh
# Kindle 原生 Chromium 全屏网页启动器
# 用法:
#   launch.sh [URL|default] [--keep-awake]
#   launch.sh stop
#
# 退出方式:
#   1) 双指或三指长按屏幕 0.6 秒打开自定义菜单，点最底部「退出浏览器」
#   2) 第 1 次按电源键 = 退出全屏网页并恢复系统栏、返回主页（保持亮屏）
#   3) 第 2 次按电源键 = 正常进入屏保

ARG1="$1"
OPT="$2"
DIR=/mnt/us/extensions/FullscreenWeb
LOG=/dev/null
PIDFILE=/tmp/fsw-browser.pid
GUARDPID=/tmp/fsw-guard.pid
CDPPID=/tmp/fsw-cdp.pid
HIDDEN=/tmp/fsw-hidden
AWAKEFLAG=/tmp/fsw-keep-awake
DEFAULT_CONF="$DIR/default.conf"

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
  for pf in "$CDPPID" "$GUARDPID" "$PIDFILE"; do
    if [ -f "$pf" ]; then
      kill "$(cat "$pf")" 2>/dev/null
      rm -f "$pf"
    fi
  done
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
    tick=0
    while [ ! -e /tmp/fsw-exit ] && kill -0 "$BPID" 2>/dev/null; do
      sleep 2
      if [ -e "$AWAKEFLAG" ]; then
        tick=$((tick + 1))
        if [ $((tick % 30)) -eq 0 ]; then
          lipc-set-prop -i com.lab126.powerd touchScreenSaverTimeout 1 2>/dev/null
        fi
      fi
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

# 解析默认页或指定 URL
if [ -z "$ARG1" ] || [ "$ARG1" = "default" ]; then
  DEF_ID="$(cat "$DEFAULT_CONF" 2>/dev/null | tr -d ' \r\n')"
  case "$DEF_ID" in
    pomodoro)
      URL="file://$DIR/apps/pomodoro.html"
      OPT="--keep-awake"
      ;;
    calendar)
      URL="file://$DIR/apps/calendar.html"
      OPT="--keep-awake"
      ;;
    *)
      URL="https://weread.qq.com/"
      if [ -n "$DEF_ID" ] && [ "$DEF_ID" != "weread" ] && [ -f "$DIR/custom_items.json" ] && [ -x /mnt/us/koreader/luajit ]; then
        CUSTOM_LINE="$(LD_LIBRARY_PATH="$KLIBS" /mnt/us/koreader/luajit -e '
          package.path="/mnt/us/koreader/common/?.lua;"..package.path
          local json=require("dkjson")
          local f=io.open("'"$DIR"'/custom_items.json","rb"); if not f then return end
          local arr=json.decode(f:read("*a")); f:close()
          if type(arr)~="table" then return end
          for _,it in ipairs(arr) do
            if it.id=="'"$DEF_ID"'" then print((it.awake and "1" or "0").." "..(it.url or "")) break end
          end
        ' 2>/dev/null)"
        if [ -n "$CUSTOM_LINE" ]; then
          [ "${CUSTOM_LINE%% *}" = "1" ] && OPT="--keep-awake"
          URL="${CUSTOM_LINE#* }"
        fi
      fi
      ;;
  esac
else
  URL="$ARG1"
fi

{
  lipc-set-prop com.lab126.appmgrd stop app://com.lab126.browser
  stop_browser
  rm -f /tmp/fsw-exit /tmp/fsw-powerpress

  export DISPLAY=:0
  export XDG_CONFIG_HOME="/mnt/us/system/browser/"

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
    lipc-set-prop -i com.lab126.powerd touchScreenSaverTimeout 1 2>/dev/null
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
    --enable-grayscale-mode --remote-debugging-port=9222 \
    --content-shell-host-window-size="$SCREEN_SIZE" \
    "$URL" >> "$LOG" 2>&1 &
  echo $! > "$PIDFILE"

  sh "$DIR/bin/launch.sh" guard >> "$LOG" 2>&1 &
  echo $! > "$GUARDPID"

  if [ -x /mnt/us/koreader/luajit ]; then
    LD_LIBRARY_PATH="$KLIBS" /mnt/us/koreader/luajit "$DIR/bin/cdp_bridge.lua" >> "$LOG" 2>&1 &
    echo $! > "$CDPPID"
  fi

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
