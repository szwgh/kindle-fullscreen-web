-- 用法: luajit xwin.lua unmap|map 0x窗口id ...
-- 通过 LuaJIT FFI 直接调用系统 libX11，隐藏或恢复指定 X11 窗口
local ffi = require("ffi")

ffi.cdef[[
typedef struct _XDisplay Display;
Display *XOpenDisplay(const char *name);
int XUnmapWindow(Display *d, unsigned long w);
int XMapWindow(Display *d, unsigned long w);
int XSync(Display *d, int discard);
int XCloseDisplay(Display *d);
]]

local X = ffi.load("libX11.so.6")
local d = X.XOpenDisplay(nil)
if d == nil then
  io.stderr:write("XOpenDisplay failed\n")
  os.exit(1)
end

local mode = arg[1]
for i = 2, #arg do
  local id = tonumber(arg[i])
  if id then
    if mode == "unmap" then
      X.XUnmapWindow(d, id)
    elseif mode == "map" then
      X.XMapWindow(d, id)
    end
  end
end

X.XSync(d, 0)
X.XCloseDisplay(d)
