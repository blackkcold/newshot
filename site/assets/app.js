(function () {
  "use strict";

  var root = document.documentElement;
  var toggle = document.getElementById("theme-toggle");
  var nav = document.getElementById("nav");
  var storageKey = "snapglass-theme";

  function storedTheme() {
    try {
      return localStorage.getItem(storageKey);
    } catch (error) {
      return null;
    }
  }

  function syncThemeUI() {
    var dark = root.dataset.theme === "dark";

    if (toggle) {
      var label = dark ? toggle.dataset.labelDark : toggle.dataset.labelLight;
      if (label) {
        toggle.setAttribute("aria-label", label);
      }
      toggle.setAttribute("aria-pressed", dark ? "true" : "false");
    }

    document.querySelectorAll('meta[name="theme-color"]').forEach(function (meta) {
      meta.removeAttribute("media");
      meta.setAttribute("content", dark ? "#08080a" : "#f5f5f7");
    });
  }

  if (toggle) {
    toggle.addEventListener("click", function () {
      var next = root.dataset.theme === "dark" ? "light" : "dark";
      root.dataset.theme = next;
      try {
        localStorage.setItem(storageKey, next);
      } catch (error) {}
      syncThemeUI();
    });
  }

  var media = window.matchMedia("(prefers-color-scheme: dark)");
  if (media.addEventListener) {
    media.addEventListener("change", function (event) {
      if (storedTheme()) {
        return;
      }
      root.dataset.theme = event.matches ? "dark" : "light";
      syncThemeUI();
    });
  }

  function syncNav() {
    if (nav) {
      nav.classList.toggle("is-scrolled", window.scrollY > 8);
    }
  }

  window.addEventListener("scroll", syncNav, { passive: true });
  syncNav();
  syncThemeUI();

  // Horizontal showcase rail: arrows, dots, and arrow keys.
  document.querySelectorAll("[data-showcase]").forEach(function (rail) {
    var track = rail.querySelector("[data-showcase-track]");
    var cards = track ? Array.prototype.slice.call(track.children) : [];
    var prev = rail.querySelector("[data-showcase-prev]");
    var next = rail.querySelector("[data-showcase-next]");
    var dots = rail.querySelector("[data-showcase-dots]");
    if (!track || cards.length === 0) return;

    var buttons = cards.map(function (card, index) {
      var button = document.createElement("button");
      button.type = "button";
      button.className = "showcase-dot";
      button.setAttribute("aria-label", "Slide " + (index + 1));
      button.addEventListener("click", function () {
        scrollTo(index);
      });
      if (dots) dots.appendChild(button);
      return button;
    });

    function currentIndex() {
      var center = track.scrollLeft + track.clientWidth / 2;
      var best = 0;
      var bestDistance = Infinity;
      cards.forEach(function (card, index) {
        var cardCenter = card.offsetLeft + card.offsetWidth / 2;
        var distance = Math.abs(cardCenter - center);
        if (distance < bestDistance) {
          bestDistance = distance;
          best = index;
        }
      });
      return best;
    }

    function scrollTo(index) {
      var card = cards[Math.max(0, Math.min(cards.length - 1, index))];
      if (!card) return;
      track.scrollTo({
        left: card.offsetLeft - (track.clientWidth - card.offsetWidth) / 2,
        behavior: "smooth"
      });
    }

    function sync() {
      var index = currentIndex();
      buttons.forEach(function (button, buttonIndex) {
        button.setAttribute("aria-current", buttonIndex === index ? "true" : "false");
      });
      if (prev) prev.disabled = track.scrollLeft <= 2;
      if (next) next.disabled = track.scrollLeft + track.clientWidth >= track.scrollWidth - 2;
    }

    if (prev) {
      prev.addEventListener("click", function () {
        scrollTo(currentIndex() - 1);
      });
    }

    if (next) {
      next.addEventListener("click", function () {
        scrollTo(currentIndex() + 1);
      });
    }

    rail.addEventListener("keydown", function (event) {
      if (event.key === "ArrowRight") {
        event.preventDefault();
        scrollTo(currentIndex() + 1);
      } else if (event.key === "ArrowLeft") {
        event.preventDefault();
        scrollTo(currentIndex() - 1);
      }
    });

    track.addEventListener("scroll", sync, { passive: true });
    window.addEventListener("resize", sync);
    sync();
  });
}());
