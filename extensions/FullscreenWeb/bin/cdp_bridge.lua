-- CDP 桥接守护脚本：通过 KOReader 自带 LuaJIT 连接 127.0.0.1:9222
-- 1) 向每个页面注入 menu_inject.js
-- 2) 监听触摸屏硬件节点 (/dev/input/eventN)，实现真正的 2指/3指长按 0.55 秒唤出菜单
-- 3) 接收菜单指令：切换网址 / 增删自定义菜单 / 切换防熄屏 / 保存默认页 / 退出浏览器

local DIR = "/mnt/us/extensions/FullscreenWeb"
package.path = "/mnt/us/koreader/common/?.lua;" .. package.path
package.cpath = "/mnt/us/koreader/common/?.so;/mnt/us/koreader/libs/?.so;" .. package.cpath

local socket = require("socket")
local json = require("dkjson")
local bit = require("bit")
local ffi = require("ffi")

ffi.cdef[[
int open(const char *pathname, int flags);
int read(int fd, void *buf, size_t count);
int close(int fd);
]]

local function read_file(path)
  local f = io.open(path, "rb")
  if not f then return nil end
  local s = f:read("*a")
  f:close()
  return s
end

local function write_file(path, content)
  local f = io.open(path, "wb")
  if not f then return false end
  f:write(content)
  f:close()
  return true
end

local function trim(s)
  return (s or ""):gsub("^%s+", ""):gsub("%s+$", "")
end

local function get_default_id()
  local s = trim(read_file(DIR .. "/default.conf"))
  if s == "" then return "weread" end
  return s
end

local function get_custom_items()
  local raw = read_file(DIR .. "/custom_items.json")
  if not raw or trim(raw) == "" then return {} end
  local arr = json.decode(raw)
  if type(arr) == "table" then return arr end
  return {}
end

local function save_custom_items(items)
  write_file(DIR .. "/custom_items.json", json.encode(items) .. "\n")
end

local function set_keep_awake(on)
  if on then
    os.execute("lipc-set-prop -i com.lab126.powerd touchScreenSaverTimeout 1 >/dev/null 2>&1")
    os.execute("touch /tmp/fsw-keep-awake")
  else
    os.execute("rm -f /tmp/fsw-keep-awake")
  end
end

-- 自动从 /proc/bus/input/devices 查找触摸屏设备 (/dev/input/eventN)
local function find_touch_device()
  local raw = read_file("/proc/bus/input/devices")
  if not raw then return "/dev/input/event2" end
  for block in (raw .. "\n\n"):gmatch("(.-)\n\n") do
    if block:match("B: ABS=") then
      local ev = block:match("H: Handlers=.-(event%d+)")
      if ev then return "/dev/input/" .. ev end
    end
  end
  return "/dev/input/event2"
end

local function http_get_local(port, path)
  local c = socket.tcp()
  c:settimeout(2)
  local ok, err = c:connect("127.0.0.1", port)
  if not ok then return nil, err end
  c:send("GET " .. path .. " HTTP/1.1\r\nHost: 127.0.0.1:" .. port .. "\r\nConnection: close\r\n\r\n")
  local clen = nil
  while true do
    local line = c:receive("*l")
    if not line or line == "" or line == "\r" then break end
    local n = line:match("^[Cc]ontent%-[Ll]ength:%s*(%d+)")
    if n then clen = tonumber(n) end
  end
  local body
  if clen and clen > 0 then
    body = c:receive(clen)
  else
    local d, _, p = c:receive("*a")
    body = d or p
  end
  c:close()
  return body
end

local function ws_connect(host, port, path)
  local c = socket.tcp()
  c:settimeout(5)
  local ok, err = c:connect(host, port)
  if not ok then return nil, err end
  local req = "GET " .. path .. " HTTP/1.1\r\n" ..
    "Host: " .. host .. ":" .. port .. "\r\n" ..
    "Upgrade: websocket\r\n" ..
    "Connection: Upgrade\r\n" ..
    "Sec-WebSocket-Key: dGhlIHNhbXBsZSBub25jZQ==\r\n" ..
    "Sec-WebSocket-Version: 13\r\n\r\n"
  c:send(req)
  local line
  repeat
    line = c:receive("*l")
    if not line then c:close(); return nil, "handshake_eof" end
  until line == "\r" or line == ""
  c:settimeout(0.05)
  return c
end

local function ws_send(c, text)
  local len = #text
  local hdr = { 0x81 }
  if len < 126 then
    hdr[#hdr + 1] = bit.bor(0x80, len)
  elseif len < 65536 then
    hdr[#hdr + 1] = bit.bor(0x80, 126)
    hdr[#hdr + 1] = bit.band(bit.rshift(len, 8), 0xff)
    hdr[#hdr + 1] = bit.band(len, 0xff)
  else
    hdr[#hdr + 1] = bit.bor(0x80, 127)
    for shift = 56, 0, -8 do
      hdr[#hdr + 1] = bit.band(bit.rshift(len, shift), 0xff)
    end
  end
  local mask = { 0x12, 0x34, 0x56, 0x78 }
  for i = 1, 4 do hdr[#hdr + 1] = mask[i] end
  local out = { string.char(unpack(hdr)) }
  local chunks = {}
  for i = 1, len do
    local b = string.byte(text, i)
    local m = mask[((i - 1) % 4) + 1]
    chunks[i] = string.char(bit.bxor(b, m))
  end
  out[#out + 1] = table.concat(chunks)
  return c:send(table.concat(out))
end

local function recv_exact(c, n)
  local buf = {}
  local got = 0
  while got < n do
    local chunk, err, partial = c:receive(n - got)
    local d = chunk or partial
    if d and #d > 0 then
      buf[#buf + 1] = d
      got = got + #d
    end
    if err == "closed" then return nil, "closed" end
    if err == "timeout" and got == 0 then return nil, "timeout" end
  end
  return table.concat(buf)
end

local function ws_recv(c)
  local h, err = recv_exact(c, 2)
  if not h then return nil, err end
  local b1, b2 = string.byte(h, 1, 2)
  local opcode = bit.band(b1, 0x0f)
  local masked = bit.band(b2, 0x80) ~= 0
  local len = bit.band(b2, 0x7f)
  if len == 126 then
    local ext = recv_exact(c, 2)
    if not ext then return nil, "eof" end
    local e1, e2 = string.byte(ext, 1, 2)
    len = e1 * 256 + e2
  elseif len == 127 then
    local ext = recv_exact(c, 8)
    if not ext then return nil, "eof" end
    len = 0
    for i = 1, 8 do len = len * 256 + string.byte(ext, i) end
  end
  local mask
  if masked then
    mask = recv_exact(c, 4)
    if not mask then return nil, "eof" end
  end
  local payload = ""
  if len > 0 then
    payload = recv_exact(c, len)
    if not payload then return nil, "eof" end
  end
  if opcode == 8 then return nil, "closed" end
  if opcode == 9 then return "", "ping" end
  return payload
end

local ws_path
for _ = 1, 30 do
  local body = http_get_local(9222, "/json")
  if body then
    local targets = json.decode(body)
    if type(targets) == "table" then
      for _, t in ipairs(targets) do
        if t.type == "page" and type(t.webSocketDebuggerUrl) == "string" then
          ws_path = t.webSocketDebuggerUrl:match("^ws://[^/]+(/.*)$")
          if ws_path then break end
        end
      end
    end
  end
  if ws_path then break end
  socket.sleep(1)
end

if not ws_path then os.exit(1) end
local ws = ws_connect("127.0.0.1", 9222, ws_path)
if not ws then os.exit(1) end

local menu_js = read_file(DIR .. "/bin/menu_inject.js") or ""

local function build_inject_script()
  return "window.__fswDefault=" .. json.encode(get_default_id()) .. ";\n" ..
    "window.__fswCustomItems=" .. json.encode(get_custom_items()) .. ";\n" ..
    menu_js
end

local msg_id = 0
local script_id = nil
local function cdp_call(method, params)
  msg_id = msg_id + 1
  ws_send(ws, json.encode({ id = msg_id, method = method, params = params or {} }))
  return msg_id
end

local function refresh_new_doc_script()
  if script_id then
    cdp_call("Page.removeScriptToEvaluateOnNewDocument", { identifier = script_id })
    script_id = nil
  end
  return cdp_call("Page.addScriptToEvaluateOnNewDocument", { source = build_inject_script() })
end

cdp_call("Page.enable")
cdp_call("Page.setBypassCSP", { enabled = true })
cdp_call("Runtime.enable")
cdp_call("Runtime.addBinding", { name = "__fswBridge" })
local add_doc_req_id = refresh_new_doc_script()
cdp_call("Runtime.evaluate", { expression = build_inject_script() })

-- 打开触摸屏硬件节点监听多指长按 (ARMv7l: struct input_event 为 16 字节)
local touch_dev = find_touch_device()
local touch_fd = ffi.C.open(touch_dev, 2048) -- O_RDONLY | O_NONBLOCK (0x800)
local ev_buf = ffi.new("uint8_t[16]")
local cur_slot = 0
local slots = {}
local double_tap = false
local triple_tap = false
local hold_start = nil
local hold_triggered = false

local function u16(b, off) return b[off] + b[off + 1] * 256 end
local function i32(b, off)
  local v = b[off] + b[off + 1] * 256 + b[off + 2] * 65536 + b[off + 3] * 16777216
  if v >= 2147483648 then v = v - 4294967296 end
  return v
end

local function active_fingers()
  if double_tap or triple_tap then return 2 end
  local cnt = 0
  for _, active in pairs(slots) do
    if active then cnt = cnt + 1 end
  end
  return cnt
end

local function poll_touch()
  if touch_fd < 0 then return end
  while ffi.C.read(touch_fd, ev_buf, 16) == 16 do
    local etype = u16(ev_buf, 8)
    local ecode = u16(ev_buf, 10)
    local eval = i32(ev_buf, 12)
    if etype == 3 then -- EV_ABS
      if ecode == 0x2f then -- ABS_MT_SLOT
        cur_slot = eval
      elseif ecode == 0x39 then -- ABS_MT_TRACKING_ID
        slots[cur_slot] = (eval >= 0)
      end
    elseif etype == 1 then -- EV_KEY
      if ecode == 0x14d then -- BTN_TOOL_DOUBLETAP
        double_tap = (eval ~= 0)
      elseif ecode == 0x14e then -- BTN_TOOL_TRIPLETAP
        triple_tap = (eval ~= 0)
      elseif ecode == 0x14a and eval == 0 then -- BTN_TOUCH up
        slots = {}
        double_tap = false
        triple_tap = false
      end
    end
  end

  if active_fingers() >= 2 then
    local now = socket.gettime()
    if not hold_start then
      hold_start = now
    elseif not hold_triggered and (now - hold_start) >= 0.55 then
      hold_triggered = true
      cdp_call("Runtime.evaluate", {
        expression = "if(!window.__fswInstalled){" .. build_inject_script() .. "} window.__fswOpenMenu();"
      })
    end
  else
    hold_start = nil
    hold_triggered = false
  end
end

while true do
  poll_touch()
  local msg, err = ws_recv(ws)
  if not msg then
    if err == "closed" then break end
  elseif msg ~= "" then
    local obj = json.decode(msg)
    if type(obj) == "table" then
      if obj.id == add_doc_req_id and type(obj.result) == "table" and obj.result.identifier then
        script_id = obj.result.identifier
      elseif obj.method == "Runtime.bindingCalled" and type(obj.params) == "table" then
        if obj.params.name == "__fswBridge" and type(obj.params.payload) == "string" then
          local req = json.decode(obj.params.payload)
          if type(req) == "table" then
            if req.action == "exit" then
              if touch_fd >= 0 then ffi.C.close(touch_fd) end
              ws:close()
              os.execute("/bin/sh " .. DIR .. "/bin/launch.sh stop >/dev/null 2>&1 &")
              os.exit(0)
            elseif req.action == "set_default" and type(req.id) == "string" then
              write_file(DIR .. "/default.conf", req.id .. "\n")
              add_doc_req_id = refresh_new_doc_script()
            elseif req.action == "add_item" and type(req.item) == "table" then
              local items = get_custom_items()
              items[#items + 1] = req.item
              save_custom_items(items)
              add_doc_req_id = refresh_new_doc_script()
            elseif req.action == "remove_item" and type(req.id) == "string" then
              local items = get_custom_items()
              local next_items = {}
              for _, it in ipairs(items) do
                if it.id ~= req.id then next_items[#next_items + 1] = it end
              end
              save_custom_items(next_items)
              if get_default_id() == req.id then
                write_file(DIR .. "/default.conf", "weread\n")
              end
              add_doc_req_id = refresh_new_doc_script()
            elseif req.action == "keep_awake" then
              set_keep_awake(req.value == true)
            elseif req.action == "navigate" and type(req.url) == "string" then
              set_keep_awake(req.awake == true)
              cdp_call("Page.navigate", { url = req.url })
            end
          end
        end
      end
    end
  end
end

if touch_fd >= 0 then ffi.C.close(touch_fd) end
ws:close()
