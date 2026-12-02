(function () {
  "use strict";

  var reduce = window.matchMedia("(prefers-reduced-motion: reduce)");
  var nav = document.getElementById("nav");
  var english = document.documentElement.lang === "en";
  var copy = english
    ? {
        slide: function (n) { return "Slide " + n; },
        pause: "Pause autoplay",
        play: "Start autoplay"
      }
    : {
        slide: function (n) { return "第 " + n + " 张"; },
        pause: "暂停自动切换",
        play: "开始自动切换"
      };

  function syncNav() {
    if (nav) {
      nav.classList.toggle("is-scrolled", window.scrollY > 12);
    }
  }

  window.addEventListener("scroll", syncNav, { passive: true });
  syncNav();

  // Mobile navigation.
  var menuBtn = document.getElementById("menuBtn");
  var drawer = document.getElementById("navDrawer");

  function setMenu(open) {
    if (!menuBtn || !drawer) return;
    menuBtn.setAttribute("aria-expanded", String(open));
    drawer.hidden = !open;
  }

  if (menuBtn && drawer) {
    menuBtn.addEventListener("click", function () {
      setMenu(drawer.hidden);
    });

    drawer.addEventListener("click", function (event) {
      if (event.target.closest("a")) setMenu(false);
    });

    document.addEventListener("keydown", function (event) {
      if (event.key === "Escape" && !drawer.hidden) {
        setMenu(false);
        menuBtn.focus();
      }
    });

    document.addEventListener("pointerdown", function (event) {
      if (drawer.hidden) return;
      if (drawer.contains(event.target) || menuBtn.contains(event.target)) return;
      setMenu(false);
    });

    window.addEventListener("resize", function () {
      if (window.innerWidth > 820 && !drawer.hidden) setMenu(false);
    });
  }

  // Hero pointer light and a gentle tilt.
  var stage = document.getElementById("stage");
  var panel = document.getElementById("panel");
  if (stage && panel && !reduce.matches) {
    stage.addEventListener("pointermove", function (event) {
      var rect = stage.getBoundingClientRect();
      var x = (event.clientX - rect.left) / rect.width;
      var y = (event.clientY - rect.top) / rect.height;
      stage.style.setProperty("--mx", (x * 100).toFixed(1) + "%");
      stage.style.setProperty("--my", (y * 100).toFixed(1) + "%");
      stage.style.setProperty("--ry", ((x - 0.5) * 4).toFixed(2) + "deg");
      stage.style.setProperty("--rx", ((0.5 - y) * 3).toFixed(2) + "deg");
    });

    stage.addEventListener("pointerleave", function () {
      stage.style.setProperty("--ry", "0deg");
      stage.style.setProperty("--rx", "0deg");
      stage.style.setProperty("--mx", "50%");
      stage.style.setProperty("--my", "30%");
    });
  }

  // Reveal on first entry.
  var revealItems = document.querySelectorAll("[data-reveal]");
  if (reduce.matches || !("IntersectionObserver" in window)) {
    revealItems.forEach(function (el) {
      el.classList.add("is-in");
    });
  } else {
    var revealObserver = new IntersectionObserver(
      function (entries) {
        entries.forEach(function (entry) {
          if (!entry.isIntersecting) return;
          entry.target.classList.add("is-in");
          revealObserver.unobserve(entry.target);
        });
      },
      { rootMargin: "0px 0px -6% 0px", threshold: 0.05 }
    );
    revealItems.forEach(function (el) {
      revealObserver.observe(el);
    });
  }

  // Interface carousel: arrows, dots, drag, and autoplay that yields to the reader.
  var rail = document.getElementById("rail");
  var viewport = document.getElementById("viewport");
  var dots = document.getElementById("dots");

  if (rail && viewport && dots) {
    var slides = Array.prototype.slice.call(rail.children);
    var prevBtn = document.getElementById("prev");
    var nextBtn = document.getElementById("next");
    var pauseBtn = document.getElementById("pause");
    var index = 0;
    var paused = reduce.matches;
    var timer = null;
    var inView = false;

    var dotEls = slides.map(function (_, i) {
      var button = document.createElement("button");
      button.type = "button";
      button.className = "dot";
      button.setAttribute("aria-label", copy.slide(i + 1));
      button.addEventListener("click", function () {
        go(i);
        restart();
      });
      dots.appendChild(button);
      return button;
    });

    function step() {
      if (!slides.length) return 0;
      var gap = parseFloat(getComputedStyle(rail).columnGap || "24") || 24;
      return slides[0].getBoundingClientRect().width + gap;
    }

    function go(i) {
      var count = slides.length;
      if (!count) return;
      index = ((i % count) + count) % count;
      rail.style.transform = "translate3d(" + -index * step() + "px,0,0)";
      dotEls.forEach(function (dot, n) {
        if (n === index) {
          dot.setAttribute("aria-current", "true");
        } else {
          dot.removeAttribute("aria-current");
        }
      });
    }

    function restart() {
      if (timer) {
        clearInterval(timer);
        timer = null;
      }
      if (paused || !inView) return;
      timer = setInterval(function () {
        go(index + 1);
      }, 6000);
    }

    function setPaused(value) {
      if (!pauseBtn) return;
      paused = value;
      pauseBtn.setAttribute("aria-pressed", String(value));
      pauseBtn.setAttribute("aria-label", value ? copy.play : copy.pause);
      pauseBtn.textContent = value ? "▶" : "Ⅱ";
      restart();
    }

    if (prevBtn) {
      prevBtn.addEventListener("click", function () {
        go(index - 1);
        restart();
      });
    }

    if (nextBtn) {
      nextBtn.addEventListener("click", function () {
        go(index + 1);
        restart();
      });
    }

    if (pauseBtn) {
      pauseBtn.addEventListener("click", function () {
        setPaused(!paused);
      });
    }

    viewport.addEventListener("pointerenter", function () {
      if (timer) {
        clearInterval(timer);
        timer = null;
      }
    });
    viewport.addEventListener("pointerleave", restart);
    viewport.addEventListener("focusin", function () {
      if (timer) {
        clearInterval(timer);
        timer = null;
      }
    });
    viewport.addEventListener("focusout", restart);

    if ("IntersectionObserver" in window) {
      var viewObserver = new IntersectionObserver(
        function (entries) {
          entries.forEach(function (entry) {
            inView = entry.isIntersecting;
            if (inView) {
              restart();
            } else if (timer) {
              clearInterval(timer);
              timer = null;
            }
          });
        },
        { threshold: 0.25 }
      );
      viewObserver.observe(viewport);
    } else {
      inView = true;
    }

    var dragStartX = 0;
    var dragDelta = 0;
    var dragging = false;

    viewport.addEventListener("pointerdown", function (event) {
      if (event.pointerType === "mouse" && event.button !== 0) return;
      dragging = true;
      dragStartX = event.clientX;
      dragDelta = 0;
      rail.classList.add("is-dragging");
      if (viewport.setPointerCapture) viewport.setPointerCapture(event.pointerId);
    });

    viewport.addEventListener("pointermove", function (event) {
      if (!dragging) return;
      dragDelta = event.clientX - dragStartX;
      rail.style.transform = "translate3d(" + (-index * step() + dragDelta) + "px,0,0)";
    });

    function endDrag() {
      if (!dragging) return;
      dragging = false;
      rail.classList.remove("is-dragging");
      var threshold = Math.min(120, step() * 0.3);
      if (dragDelta < -threshold) {
        go(index + 1);
      } else if (dragDelta > threshold) {
        go(index - 1);
      } else {
        go(index);
      }
      restart();
    }

    viewport.addEventListener("pointerup", endDrag);
    viewport.addEventListener("pointercancel", endDrag);
    window.addEventListener("resize", function () {
      go(index);
    });

    go(0);
    if (pauseBtn) {
      setPaused(paused);
    } else {
      restart();
    }
  }

  // OCR smart-action demo.
  var kinds = english
    ? {
        code: "Verification code · Copy code",
        link: "Link · Open link",
        mail: "Email · Compose email"
      }
    : {
        code: "验证码 · 复制验证码",
        link: "链接 · 打开链接",
        mail: "邮箱 · 发邮件"
      };
  var resultText = document.getElementById("resultText");
  var samples = Array.prototype.slice.call(document.querySelectorAll(".sample"));

  samples.forEach(function (button) {
    button.addEventListener("click", function () {
      samples.forEach(function (other) {
        other.setAttribute("aria-pressed", String(other === button));
      });
      if (resultText) resultText.textContent = kinds[button.dataset.kind] || "";
    });
  });
})();
