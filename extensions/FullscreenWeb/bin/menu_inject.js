(function () {
  if (window.__fswInstalled) return;
  window.__fswInstalled = true;

  var BUILTIN_ITEMS = [
    { id: "weread", label: "微信读书", url: "https://weread.qq.com/", awake: false, builtin: true },
    { id: "pomodoro", label: "番茄钟", url: "file:///mnt/us/extensions/FullscreenWeb/apps/pomodoro.html", awake: true, builtin: true },
    { id: "calendar", label: "万年历", url: "file:///mnt/us/extensions/FullscreenWeb/apps/calendar.html", awake: true, builtin: true }
  ];

  function getCustomItems() {
    return Array.isArray(window.__fswCustomItems) ? window.__fswCustomItems : [];
  }

  function getDefaultId() {
    return window.__fswDefault || "weread";
  }

  function sendBridge(payload) {
    if (typeof window.__fswBridge === "function") {
      window.__fswBridge(JSON.stringify(payload));
    }
  }

  function closeMenu() {
    var el = document.getElementById("__fswOverlay");
    if (el) el.remove();
  }

  function openMenu() {
    if (document.getElementById("__fswOverlay")) return;

    var overlay = document.createElement("div");
    overlay.id = "__fswOverlay";
    overlay.setAttribute(
      "style",
      "position:fixed;inset:0;z-index:2147483647;background:rgba(255,255,255,0.88);" +
      "display:flex;align-items:center;justify-content:center;font-family:sans-serif;"
    );

    var card = document.createElement("div");
    card.setAttribute(
      "style",
      "width:86%;max-width:480px;max-height:86vh;overflow-y:auto;background:#ffffff;color:#000000;" +
      "border:3px solid #000000;padding:18px;box-sizing:border-box;"
    );

    var header = document.createElement("div");
    header.setAttribute(
      "style",
      "display:flex;justify-content:space-between;align-items:center;" +
      "border-bottom:2px solid #000000;padding-bottom:10px;margin-bottom:14px;"
    );
    var title = document.createElement("div");
    title.textContent = "全屏浏览器菜单";
    title.setAttribute("style", "font-size:20px;font-weight:700;");
    var closeBtn = document.createElement("button");
    closeBtn.textContent = "×";
    closeBtn.setAttribute(
      "style",
      "background:#ffffff;color:#000000;border:2px solid #000000;font-size:20px;" +
      "width:36px;height:36px;font-weight:700;cursor:pointer;"
    );
    closeBtn.onclick = closeMenu;
    header.appendChild(title);
    header.appendChild(closeBtn);
    card.appendChild(header);

    // 1. 输入网址区域
    var urlBox = document.createElement("div");
    urlBox.setAttribute("style", "margin-bottom:10px;");
    var urlToggle = document.createElement("button");
    urlToggle.textContent = "输入网址";
    urlToggle.setAttribute(
      "style",
      "width:100%;background:#ffffff;color:#000000;border:2px solid #000000;" +
      "font-size:19px;font-weight:600;padding:12px;text-align:left;cursor:pointer;"
    );

    var urlForm = document.createElement("div");
    urlForm.setAttribute("style", "display:none;margin-top:8px;gap:8px;");
    var urlInput = document.createElement("input");
    urlInput.type = "url";
    urlInput.placeholder = "例如 weread.qq.com";
    urlInput.setAttribute(
      "style",
      "flex:1;font-size:17px;padding:10px;border:2px solid #000000;background:#ffffff;color:#000000;"
    );
    var goBtn = document.createElement("button");
    goBtn.textContent = "前往";
    goBtn.setAttribute(
      "style",
      "background:#000000;color:#ffffff;border:2px solid #000000;font-size:17px;padding:10px 16px;font-weight:600;"
    );
    goBtn.onclick = function () {
      var val = (urlInput.value || "").trim();
      if (!val) return;
      if (!/^[a-zA-Z]+:\/\//.test(val)) val = "https://" + val;
      closeMenu();
      sendBridge({ action: "navigate", url: val, awake: false });
    };
    urlForm.appendChild(urlInput);
    urlForm.appendChild(goBtn);

    urlToggle.onclick = function () {
      var show = urlForm.style.display === "none";
      urlForm.style.display = show ? "flex" : "none";
      if (show) urlInput.focus();
    };
    urlBox.appendChild(urlToggle);
    urlBox.appendChild(urlForm);
    card.appendChild(urlBox);

    // 2. 内置菜单 + 自定义菜单列表
    var defId = getDefaultId();
    var allItems = BUILTIN_ITEMS.concat(getCustomItems());
    for (var i = 0; i < allItems.length; i++) {
      (function (item) {
        var row = document.createElement("div");
        row.setAttribute("style", "display:flex;gap:6px;margin-bottom:10px;");

        var btn = document.createElement("button");
        var isDef = item.id === defId;
        btn.textContent = item.label + (isDef ? "  ✓" : "");
        btn.setAttribute(
          "style",
          "flex:1;background:#ffffff;color:#000000;border:2px solid #000000;" +
          "font-size:19px;font-weight:600;padding:12px;text-align:left;cursor:pointer;overflow:hidden;text-overflow:ellipsis;white-space:nowrap;"
        );
        btn.onclick = function () {
          closeMenu();
          sendBridge({ action: "navigate", url: item.url, awake: !!item.awake });
        };

        var defBtn = document.createElement("button");
        defBtn.textContent = isDef ? "默认" : "设为默认";
        defBtn.setAttribute(
          "style",
          "background:" + (isDef ? "#000000" : "#ffffff") + ";color:" + (isDef ? "#ffffff" : "#000000") + ";" +
          "border:2px solid #000000;font-size:14px;padding:0 10px;font-weight:600;cursor:pointer;"
        );
        defBtn.onclick = function () {
          window.__fswDefault = item.id;
          sendBridge({ action: "set_default", id: item.id });
          closeMenu();
          openMenu();
        };

        row.appendChild(btn);
        row.appendChild(defBtn);

        if (!item.builtin) {
          var delBtn = document.createElement("button");
          delBtn.textContent = "删";
          delBtn.setAttribute(
            "style",
            "background:#ffffff;color:#000000;border:2px solid #000000;font-size:14px;padding:0 10px;font-weight:600;cursor:pointer;"
          );
          delBtn.onclick = function () {
            var next = getCustomItems().filter(function (x) { return x.id !== item.id; });
            window.__fswCustomItems = next;
            if (window.__fswDefault === item.id) window.__fswDefault = "weread";
            sendBridge({ action: "remove_item", id: item.id });
            closeMenu();
            openMenu();
          };
          row.appendChild(delBtn);
        }

        card.appendChild(row);
      })(allItems[i]);
    }

    // 3. 添加自定义菜单
    var addBox = document.createElement("div");
    addBox.setAttribute("style", "margin-bottom:10px;");
    var addToggle = document.createElement("button");
    addToggle.textContent = "+ 添加菜单";
    addToggle.setAttribute(
      "style",
      "width:100%;background:#ffffff;color:#000000;border:2px dashed #000000;" +
      "font-size:18px;font-weight:600;padding:10px;text-align:center;cursor:pointer;"
    );

    var addForm = document.createElement("div");
    addForm.setAttribute("style", "display:none;flex-direction:column;gap:8px;margin-top:8px;padding:10px;border:2px solid #000000;");

    var nameInput = document.createElement("input");
    nameInput.type = "text";
    nameInput.placeholder = "菜单名称，例如：天气看板";
    nameInput.setAttribute("style", "font-size:17px;padding:9px;border:2px solid #000000;background:#ffffff;color:#000000;");

    var newUrlInput = document.createElement("input");
    newUrlInput.type = "url";
    newUrlInput.placeholder = "网址，例如：https://wttr.in";
    newUrlInput.setAttribute("style", "font-size:17px;padding:9px;border:2px solid #000000;background:#ffffff;color:#000000;");

    var awakeRow = document.createElement("label");
    awakeRow.setAttribute("style", "display:flex;align-items:center;gap:8px;font-size:16px;");
    var awakeChk = document.createElement("input");
    awakeChk.type = "checkbox";
    awakeChk.setAttribute("style", "width:20px;height:20px;");
    awakeRow.appendChild(awakeChk);
    awakeRow.appendChild(document.createTextNode("打开时保持屏幕常亮"));

    var saveBtn = document.createElement("button");
    saveBtn.textContent = "保存菜单";
    saveBtn.setAttribute(
      "style",
      "background:#000000;color:#ffffff;border:2px solid #000000;font-size:17px;padding:10px;font-weight:600;cursor:pointer;"
    );
    saveBtn.onclick = function () {
      var label = (nameInput.value || "").trim();
      var url = (newUrlInput.value || "").trim();
      if (!label || !url) return;
      if (!/^[a-zA-Z]+:\/\//.test(url)) url = "https://" + url;
      var id = "c_" + Date.now();
      var newItem = { id: id, label: label, url: url, awake: !!awakeChk.checked };
      window.__fswCustomItems = getCustomItems().concat([newItem]);
      sendBridge({ action: "add_item", item: newItem });
      closeMenu();
      openMenu();
    };

    addForm.appendChild(nameInput);
    addForm.appendChild(newUrlInput);
    addForm.appendChild(awakeRow);
    addForm.appendChild(saveBtn);
    addToggle.onclick = function () {
      var show = addForm.style.display === "none";
      addForm.style.display = show ? "flex" : "none";
      if (show) nameInput.focus();
    };
    addBox.appendChild(addToggle);
    addBox.appendChild(addForm);
    card.appendChild(addBox);

    // 4. 最底部：退出浏览器
    var exitBtn = document.createElement("button");
    exitBtn.textContent = "退出浏览器";
    exitBtn.setAttribute(
      "style",
      "width:100%;margin-top:4px;background:#000000;color:#ffffff;border:2px solid #000000;" +
      "font-size:19px;font-weight:700;padding:13px;text-align:center;cursor:pointer;"
    );
    exitBtn.onclick = function () {
      closeMenu();
      sendBridge({ action: "exit" });
    };
    card.appendChild(exitBtn);

    overlay.appendChild(card);
    overlay.addEventListener("click", function (e) {
      if (e.target === overlay) closeMenu();
    });
    document.documentElement.appendChild(overlay);
  }

  // 多指长按检测（2指或3指按住 >= 600ms）
  var holdTimer = null;
  var startPts = [];

  function clearHold() {
    if (holdTimer) {
      clearTimeout(holdTimer);
      holdTimer = null;
    }
  }

  document.addEventListener("touchstart", function (e) {
    if (e.touches && e.touches.length >= 2) {
      clearHold();
      startPts = [];
      for (var i = 0; i < e.touches.length; i++) {
        startPts.push({ x: e.touches[i].clientX, y: e.touches[i].clientY });
      }
      holdTimer = setTimeout(function () {
        holdTimer = null;
        openMenu();
      }, 600);
    }
  }, { passive: true, capture: true });

  document.addEventListener("touchmove", function (e) {
    if (!holdTimer || !e.touches || !startPts.length) return;
    for (var i = 0; i < Math.min(e.touches.length, startPts.length); i++) {
      var dx = e.touches[i].clientX - startPts[i].x;
      var dy = e.touches[i].clientY - startPts[i].y;
      if (dx * dx + dy * dy > 1600) {
        clearHold();
        break;
      }
    }
  }, { passive: true, capture: true });

  document.addEventListener("touchend", function (e) {
    if (!e.touches || e.touches.length < 2) clearHold();
  }, { passive: true, capture: true });

  document.addEventListener("touchcancel", clearHold, { passive: true, capture: true });

  // 兜底热区：右上角 48x48 隐形区域长按 900ms 也可唤出菜单
  function mountCornerHotspot() {
    if (document.getElementById("__fswHotspot")) return;
    var hs = document.createElement("div");
    hs.id = "__fswHotspot";
    hs.setAttribute("style", "position:fixed;top:0;right:0;width:48px;height:48px;z-index:2147483646;opacity:0;");
    var t = null;
    hs.addEventListener("touchstart", function () {
      t = setTimeout(function () { t = null; openMenu(); }, 900);
    }, { passive: true });
    hs.addEventListener("touchend", function () { if (t) { clearTimeout(t); t = null; } }, { passive: true });
    hs.addEventListener("touchcancel", function () { if (t) { clearTimeout(t); t = null; } }, { passive: true });
    document.documentElement.appendChild(hs);
  }

  if (document.readyState === "loading") {
    document.addEventListener("DOMContentLoaded", mountCornerHotspot);
  } else {
    mountCornerHotspot();
  }
})();
