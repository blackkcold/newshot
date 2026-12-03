(function () {
  "use strict";

  var ZH = document.documentElement.lang.indexOf("zh") === 0;
  var STR = ZH ? {
    click: "点一下执行",
    run: "执行 · ",
    demo: "（演示）",
    hold: "按住拖动",
    second: "拖到第二位",
    dragOut: "拖出即文件",
    draggedOut: "已拖出为文件（演示）",
    openEditor: "打开编辑器（演示）"
  } : {
    click: "Click to run",
    run: "Run · ",
    demo: " (demo)",
    hold: "Drag to reorder",
    second: "Drop second",
    dragOut: "Drag out to save",
    draggedOut: "Dragged out as a file (demo)",
    openEditor: "Opening the editor (demo)"
  };

  function moved(n) {
    return ZH ? "已移到第 " + n + " 位" : "Moved to position " + n;
  }

  /* quick menu */
  var holder = document.getElementById("menuHolder");
  var center = document.getElementById("menuCenter");
  var hits = Array.prototype.slice.call(holder.querySelectorAll(".menu-hit"));
  var menuToast = document.getElementById("menuToast");
  var menuStage = document.getElementById("menuTile");
  var fxEls = Array.prototype.slice.call(menuStage.querySelectorAll(".fx"));
  var toastTimer = null;
  var autoTimer = null;
  var menuStopped = false;

  function stopAuto() {
    menuStopped = true;
    if (autoTimer) { clearInterval(autoTimer); autoTimer = null; }
  }

  function startAuto() {
    if (menuStopped || autoTimer) return;
    autoTimer = setInterval(function () {
      autoIndex = (autoIndex + 1) % hits.length;
      setActive(autoIndex);
    }, 2600);
  }

  function setActive(i) {
    hits.forEach(function (b, n) {
      b.classList.toggle("active", n === i);
      b.setAttribute("aria-current", n === i ? "true" : "false");
    });
    if (i >= 0) {
      var name = hits[i].getAttribute("data-name");
      var fx = hits[i].getAttribute("data-fx");
      center.innerHTML = '<span class="mc-name">' + name + "</span><small>" + STR.click + "</small>";
      menuStage.setAttribute("data-fx", fx);
      fxEls.forEach(function (el) {
        el.classList.toggle("on", el.getAttribute("data-fx").split(" ").indexOf(fx) >= 0);
      });
    } else {
      center.innerHTML = "";
      menuStage.setAttribute("data-fx", "");
      fxEls.forEach(function (el) { el.classList.remove("on"); });
    }
  }

  hits.forEach(function (b, i) {
    b.addEventListener("mouseenter", function () { stopAuto(); setActive(i); });
    b.addEventListener("focus", function () { stopAuto(); setActive(i); });
    b.addEventListener("click", function (ev) {
      ev.preventDefault();
      stopAuto();
      setActive(i);
      menuToast.textContent = STR.run + b.getAttribute("data-name") + STR.demo;
      menuToast.classList.add("show");
      clearTimeout(toastTimer);
      toastTimer = setTimeout(function () { menuToast.classList.remove("show"); }, 1500);
    });
    b.addEventListener("keydown", function (ev) {
      var next = null;
      if (ev.key === "ArrowRight" || ev.key === "ArrowDown") next = (i + 1) % hits.length;
      if (ev.key === "ArrowLeft" || ev.key === "ArrowUp") next = (i - 1 + hits.length) % hits.length;
      if (ev.key === "Escape") { setActive(-1); b.blur(); return; }
      if (next !== null) { ev.preventDefault(); hits[next].focus(); }
    });
  });
  var autoIndex = 0;
  setActive(0);

  if ("IntersectionObserver" in window) {
    var menuObserver = new IntersectionObserver(function (entries) {
      entries.forEach(function (entry) {
        if (entry.isIntersecting) {
          startAuto();
        } else if (autoTimer) {
          clearInterval(autoTimer);
          autoTimer = null;
        }
      });
    }, { threshold: 0.3 });
    menuObserver.observe(menuStage);
  } else {
    startAuto();
  }

  /* shelf */
  var stage = document.getElementById("shelfStage");
  var row = document.getElementById("shelfCards");
  var toast = document.getElementById("shelfToast");
  var cards = Array.prototype.slice.call(row.children);
  var drag = null;
  var gap = 12;

  function showToast(text) {
    toast.textContent = text;
    toast.classList.add("show");
    clearTimeout(showToast.timer);
    showToast.timer = setTimeout(function () { toast.classList.remove("show"); }, 1700);
  }

  /* drag guide: loops while the shelf is in view and the visitor has not taken over */
  var guide = document.getElementById("shelfGuide");
  var guideLabel = document.getElementById("shelfGuideLabel");
  var guideTimers = [];
  var guideLoopTimer = null;
  var guideRunning = false;
  var guideInView = false;
  var reduce = window.matchMedia("(prefers-reduced-motion: reduce)").matches;

  function later(fn, ms) {
    guideTimers.push(setTimeout(fn, ms));
  }

  function resetCards() {
    cards.forEach(function (c) {
      c.style.transition = "none";
      c.style.transform = "";
      c.style.opacity = "";
      c.classList.remove("demo-lift");
      requestAnimationFrame(function () { c.style.transition = ""; });
    });
  }

  function clearCycle() {
    guideTimers.forEach(clearTimeout);
    guideTimers = [];
    if (guideLoopTimer) { clearTimeout(guideLoopTimer); guideLoopTimer = null; }
    guideRunning = false;
  }

  function guidePause() {
    clearCycle();
    resetCards();
    guide.classList.remove("show");
    guideLabel.classList.remove("show");
  }

  function scheduleCycle(delay) {
    if (guideLoopTimer) clearTimeout(guideLoopTimer);
    guideLoopTimer = setTimeout(function () {
      guideLoopTimer = null;
      if (reduce || !guideInView || guideRunning) return;
      if (drag) { scheduleCycle(900); return; }
      playCycle();
    }, delay);
  }

  function playCycle() {
    if (reduce || !guideInView) return;
    guideRunning = true;
    guideTimers = [];

    var tile = stage.getBoundingClientRect();
    var r0 = cards[0].getBoundingClientRect();
    var r1 = cards[1].getBoundingClientRect();
    /* offsetWidth ignores any hover tilt, so the card lands exactly in the slot */
    var gapPx = parseFloat(getComputedStyle(row).columnGap) || 12;
    var step = cards[0].offsetWidth + gapPx;
    var at = function (x, y) {
      return "translate(" + (x - tile.left) + "px," + (y - tile.top) + "px)";
    };

    guide.style.transition = "none";
    guide.style.transform = at(r0.left + r0.width * 0.5 + 12, r0.top - 8);
    guide.classList.remove("show");
    void guide.offsetWidth;
    guide.style.transition = "";

    later(function () {
      guide.classList.add("show");
      guideLabel.textContent = STR.hold;
      if (window.innerWidth > 640) guideLabel.classList.add("show");
      guide.style.transform = at(r0.left + r0.width * 0.5, r0.top + r0.height * 0.5);
    }, 40);
    later(function () {
      cards[0].classList.add("demo-lift");
      cards[0].style.transform = "translate(0,-4px) scale(1.02)";
      guideLabel.textContent = STR.second;
    }, 520);
    later(function () {
      guide.style.transform = at(r1.left + r1.width * 0.5, r1.top + r1.height * 0.5);
      cards[0].style.transform = "translate(" + step + "px,-4px) scale(1.02) rotate(1.5deg)";
      cards[1].style.transform = "translate(" + (-step) + "px,0)";
    }, 900);
    later(function () {
      cards[0].style.transform = "";
      cards[0].classList.remove("demo-lift");
      cards[1].style.transform = "";
      showToast(moved(2));
      guideLabel.classList.remove("show");
    }, 1750);
    later(function () {
      guideLabel.textContent = STR.dragOut;
      guide.style.transform = at(r1.left + r1.width * 0.5 + 24, r1.top - 6);
      if (window.innerWidth > 640) guideLabel.classList.add("show");
      cards[1].classList.add("demo-lift");
      cards[1].style.transform = "translate(0,-6px) scale(1.03) rotate(2deg)";
    }, 2450);
    later(function () {
      cards[1].style.opacity = "0";
      guide.style.transform = at(r1.left + r1.width * 0.5 + 36, r1.top - 24);
      guideLabel.classList.remove("show");
      var chip = document.createElement("div");
      chip.className = "file-chip";
      chip.textContent = "\u25a3 NewShot_2026-12-03_09-32-43.png";
      chip.style.left = Math.max(8, Math.min(tile.width - 230, r1.left - tile.left + 20)) + "px";
      chip.style.top = "26px";
      stage.appendChild(chip);
      setTimeout(function () { chip.remove(); }, 1500);
      showToast(STR.dragOut);
    }, 2980);
    later(function () {
      resetCards();
      guide.classList.remove("show");
      guideLabel.classList.remove("show");
      guideRunning = false;
      guideTimers = [];
      if (guideInView) scheduleCycle(2000);
    }, 4200);
  }

  cards.forEach(function (card) {
    card.addEventListener("pointerdown", guidePause);
    card.addEventListener("focus", guidePause);
    card.addEventListener("blur", function () { scheduleCycle(2000); });
  });

  if ("IntersectionObserver" in window) {
    var guideObserver = new IntersectionObserver(function (entries) {
      entries.forEach(function (entry) {
        guideInView = entry.isIntersecting;
        if (guideInView) {
          if (!guideRunning && !guideLoopTimer) scheduleCycle(500);
        } else {
          clearCycle();
          resetCards();
          guide.classList.remove("show");
          guideLabel.classList.remove("show");
        }
      });
    }, { threshold: 0.5 });
    guideObserver.observe(stage);
  } else {
    guideInView = true;
    setTimeout(playCycle, 1000);
  }

  function begin(card, ev) {
    var rects = cards.map(function (c) { return c.getBoundingClientRect(); });
    drag = {
      card: card,
      index: cards.indexOf(card),
      startX: ev.clientX,
      startY: ev.clientY,
      rects: rects,
      target: cards.indexOf(card)
    };
    card.setPointerCapture(ev.pointerId);
    card.classList.add("dragging");
    row.classList.add("shifting");
    ev.preventDefault();
  }

  function move(ev) {
    if (!drag) return;
    var dx = ev.clientX - drag.startX;
    var dy = ev.clientY - drag.startY;
    var rot = Math.max(-4, Math.min(4, dx * 0.03));
    drag.card.style.transform = "translate(" + dx + "px," + dy + "px) rotate(" + rot + "deg)";

    var target = 0;
    drag.rects.forEach(function (r, i) {
      if (i !== drag.index && ev.clientX > r.left + r.width / 2) target++;
    });
    drag.target = Math.min(cards.length - 1, Math.max(0, target));

    var step = drag.rects[drag.index].width + gap;
    cards.forEach(function (c, i) {
      if (c === drag.card) return;
      var shift = 0;
      if (drag.index < drag.target && i > drag.index && i <= drag.target) shift = -step;
      if (drag.index > drag.target && i >= drag.target && i < drag.index) shift = step;
      c.style.transform = shift ? "translateX(" + shift + "px)" : "";
    });
  }

  function end(ev) {
    if (!drag) return;
    var stageRect = stage.getBoundingClientRect();
    var start = drag.rects[drag.index];
    var out = (ev.clientY - drag.startY) < -60 ||
              ev.clientY > start.bottom + 70 ||
              ev.clientX < stageRect.left - 24 ||
              ev.clientX > stageRect.right + 24;

    var card = drag.card;
    card.style.transform = "";
    card.classList.remove("dragging");
    row.classList.remove("shifting");

    if (out) {
      var chip = document.createElement("div");
      chip.className = "file-chip";
      chip.textContent = "\u25a3 " + card.getAttribute("data-name") + ".png";
      chip.style.left = Math.max(8, Math.min(stageRect.width - 190, ev.clientX - stageRect.left)) + "px";
      chip.style.top = Math.max(8, Math.min(stageRect.height - 34, ev.clientY - stageRect.top)) + "px";
      stage.appendChild(chip);
      setTimeout(function () { chip.remove(); }, 1500);
      showToast(STR.draggedOut);
    } else if (drag.target !== drag.index) {
      cards.splice(drag.index, 1);
      cards.splice(drag.target, 0, card);
      cards.forEach(function (c) { row.appendChild(c); });
      showToast(moved(drag.target + 1));
    }

    cards.forEach(function (c) { c.style.transform = ""; });
    drag = null;
    scheduleCycle(2000);
  }

  cards.forEach(function (card, i) {
    card.addEventListener("pointerdown", function (ev) {
      if (ev.button !== 0) return;
      begin(card, ev);
    });
    card.addEventListener("pointermove", move);
    card.addEventListener("pointerup", end);
    card.addEventListener("pointercancel", end);
    card.addEventListener("keydown", function (ev) {
      var next = null;
      if (ev.key === "ArrowLeft") next = Math.max(0, i - 1);
      if (ev.key === "ArrowRight") next = Math.min(cards.length - 1, i + 1);
      if (ev.key === "Enter" || ev.key === " ") {
        ev.preventDefault();
        showToast(STR.openEditor);
        return;
      }
      if (next !== null && next !== i) { ev.preventDefault(); cards[next].focus(); }
    });
  });
})();
