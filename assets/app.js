/* Jumper 1.3.0 — Optimized Homepage Script
   Viewport-aware & tab-visibility-aware animations, event delegation,
   lazy video loading, zero idle CPU offscreen, reduced-motion support. */
(() => {
  "use strict";

  const isKo = document.documentElement.lang.toLowerCase().startsWith("ko");
  const reducedMotionQuery = window.matchMedia("(prefers-reduced-motion: reduce)");

  const T = isKo
    ? {
        placeholderSearch: "앱, 액션, 루틴 검색",
        placeholderMake: "만들 액션을 설명하세요…",
        placeholderOpt: "입력 (선택)…",
        appLabel: "앱",
        actionLabel: "액션",
        webPrefix: "웹에서 “",
        webSuffix: "” 검색",
        defaultBrowser: "기본 브라우저",
        makeDesc: "Claude Code로 새 액션 만들기",
        ytDesc: "YouTube 홈 열기 또는 검색",
        stageMaking: "액션 만드는 중…",
        stageChecking: "코드 확인 중…",
        hintOpen: "열기",
        hintRun: "실행",
        hintSearch: "검색",
        hintAction: "액션",
        hintWeb: "웹 검색",
        hintMake: "만들기",
        hintBack: "뒤로",
        hintSettings: "설정",
        hintCopy: "복사",
        hintCopyAll: "모두 복사",
        pauseDemo: "일시정지",
        playDemo: "재생",
        pauseVideo: "일시정지",
        playVideo: "재생",
        videoPausedBadge: "일시정지됨 — 재생을 눌러 데모를 보세요",
        liveMode: "직접 입력 중 · Esc로 초기화",
        autoMode: "자동 시연 중 · 입력창을 눌러 직접 써보세요",
        pausedMode: "시연 일시정지 · 입력창을 눌러 직접 써보세요",
        openedApp: "열림: ",
        openedWeb: "기본 브라우저에서 검색: ",
        ranYt: "YouTube 검색 실행: ",
        ranYtHome: "YouTube 홈 열기",
        makeOutputNote: "public-ip 액션을 등록하고 한 번 실행했습니다.",
        makeOutputLine: "203.0.113.42",
        tierExact: "정확히 일치",
        tierPrefix: "앞부분 / 자모 일치",
        tierInitials: "머리글자 일치",
        tierScattered: "흩어진 글자 일치",
        tierWeb: "웹 검색",
      }
    : {
        placeholderSearch: "Search apps, actions, and routines",
        placeholderMake: "Describe the action to make…",
        placeholderOpt: "Input (optional)…",
        appLabel: "Application",
        actionLabel: "Action",
        webPrefix: "Search the web for “",
        webSuffix: "”",
        defaultBrowser: "Default browser",
        makeDesc: "Make a new action with Claude Code",
        ytDesc: "Open YouTube, or search it",
        stageMaking: "Making the action…",
        stageChecking: "Checking the code…",
        hintOpen: "open",
        hintRun: "run",
        hintSearch: "search",
        hintAction: "action",
        hintWeb: "web",
        hintMake: "make",
        hintBack: "back",
        hintSettings: "settings",
        hintCopy: "copy",
        hintCopyAll: "copy all",
        pauseDemo: "Pause",
        playDemo: "Play",
        pauseVideo: "Pause",
        playVideo: "Play",
        videoPausedBadge: "Paused — press Play to watch",
        liveMode: "Interactive mode · Press Esc to reset",
        autoMode: "Auto demo · Click the bar to type yourself",
        pausedMode: "Paused · Click the bar to type yourself",
        openedApp: "Launched ",
        openedWeb: "Opened web search: ",
        ranYt: "Searched YouTube for: ",
        ranYtHome: "Opened YouTube home",
        makeOutputNote: "Registered the public-ip action and ran it once.",
        makeOutputLine: "203.0.113.42",
        tierExact: "Exact match",
        tierPrefix: "Prefix / Jamo match",
        tierInitials: "Initials match",
        tierScattered: "Scattered match",
        tierWeb: "Web search",
      };

  // Hangul jamo decomposition (mirrors Jumper/Core/Hangul.swift)
  const CHOSEONG = [
    "ㄱ","ㄲ","ㄴ","ㄷ","ㄸ","ㄹ","ㅁ","ㅂ","ㅃ","ㅅ",
    "ㅆ","ㅇ","ㅈ","ㅉ","ㅊ","ㅋ","ㅌ","ㅍ","ㅎ"
  ];
  const JUNGSEONG = [
    "ㅏ","ㅐ","ㅑ","ㅒ","ㅓ","ㅔ","ㅕ","ㅖ","ㅗ","ㅗㅏ",
    "ㅗㅐ","ㅗㅣ","ㅛ","ㅜ","ㅜㅓ","ㅜㅔ","ㅜㅣ","ㅠ","ㅡ","ㅡㅣ","ㅣ"
  ];
  const JONGSEONG = [
    "","ㄱ","ㄲ","ㄱㅅ","ㄴ","ㄴㅈ","ㄴㅎ","ㄷ","ㄹ","ㄹㄱ",
    "ㄹㅁ","ㄹㅂ","ㄹㅅ","ㄹㅌ","ㄹㅍ","ㄹㅎ","ㅁ","ㅂ","ㅂㅅ","ㅅ",
    "ㅆ","ㅇ","ㅈ","ㅊ","ㅋ","ㅌ","ㅍ","ㅎ"
  ];
  const COMPOUND_JAMO = {
    "ㄳ":"ㄱㅅ","ㄵ":"ㄴㅈ","ㄶ":"ㄴㅎ","ㄺ":"ㄹㄱ","ㄻ":"ㄹㅁ",
    "ㄼ":"ㄹㅂ","ㄽ":"ㄹㅅ","ㄾ":"ㄹㅌ","ㄿ":"ㄹㅍ","ㅀ":"ㄹㅎ","ㅄ":"ㅂㅅ",
    "ㅘ":"ㅗㅏ","ㅙ":"ㅗㅐ","ㅚ":"ㅗㅣ","ㅝ":"ㅜㅓ","ㅞ":"ㅜㅔ","ㅟ":"ㅜㅣ","ㅢ":"ㅡㅣ"
  };

  function toJamo(text) {
    const composed = text.normalize("NFC").toLowerCase();
    let out = "";
    for (const ch of composed) {
      const cp = ch.codePointAt(0);
      if (cp >= 0xac00 && cp <= 0xd7a3) {
        const idx = cp - 0xac00;
        out += CHOSEONG[Math.floor(idx / 588)];
        out += JUNGSEONG[Math.floor((idx % 588) / 28)];
        out += JONGSEONG[idx % 28];
      } else if (COMPOUND_JAMO[ch]) {
        out += COMPOUND_JAMO[ch];
      } else {
        out += ch;
      }
    }
    return out;
  }

  function hasHangul(text) {
    return /[\uAC00-\uD7A3\u1100-\u11FF\u3130-\u318F]/.test(text);
  }

  function initialsOf(name) {
    const tokens = name.split(/[\s\-_.]+/).filter(Boolean);
    const ini = tokens.map((t) => t[0]).join("").toLowerCase();
    const caps = (name.match(/[A-Z]/g) || []).join("").toLowerCase();
    return [ini, caps];
  }

  function scatteredMatch(q, target) {
    let qi = 0;
    for (let i = 0; i < target.length && qi < q.length; i++) {
      if (target[i] === q[qi]) qi++;
    }
    return qi === q.length;
  }

  function matchItem(rawQuery, item) {
    const q = rawQuery.trim().toLowerCase();
    if (!q) return null;
    const qJamo = toJamo(q);
    let best = null;
    for (const name of item.names) {
      const lower = name.toLowerCase();
      const nJamo = toJamo(name);
      let rank = null;
      if (lower === q || nJamo === qJamo) {
        rank = { tier: 0, label: T.tierExact };
      } else if (lower.startsWith(q) || nJamo.startsWith(qJamo)) {
        rank = { tier: 1, label: T.tierPrefix };
      } else if (initialsOf(name).some((ini) => ini.startsWith(q))) {
        rank = { tier: 1, label: T.tierInitials };
      } else if (lower.includes(q) || (hasHangul(q) && nJamo.includes(qJamo))) {
        rank = { tier: 1, label: T.tierPrefix };
      } else if (scatteredMatch(q, lower)) {
        rank = { tier: 2, label: T.tierScattered };
      }
      if (rank && (!best || rank.tier < best.tier)) best = rank;
    }
    return best;
  }

  const BUILTIN_GRID_APPS = isKo
    ? [
        { display: "계산기", bg: "#ea580c", glyph: "÷" },
        { display: "메모", bg: "#ca8a04", glyph: "≡" },
        { display: "메시지", bg: "#16a34a", glyph: "●" },
        { display: "미리보기", bg: "#0284c7", glyph: "◐" },
        { display: "미리알림", bg: "#2563eb", glyph: "✓" },
        { display: "사전", bg: "#475569", glyph: "Aa" },
        { display: "시계", bg: "#1f2937", glyph: "◷" },
        { display: "시스템 설정", bg: "#64748b", glyph: "⚙" },
        { display: "캘린더", bg: "#dc2626", glyph: "25" },
        { display: "터미널", bg: "#18181b", glyph: ">_" },
        { display: "Finder", bg: "#1d63ed", glyph: "☺" },
        { display: "Safari", bg: "#0ea5e9", glyph: "◎" },
      ]
    : [
        { display: "App Store", bg: "#1d63ed", glyph: "A" },
        { display: "Calculator", bg: "#ea580c", glyph: "÷" },
        { display: "Calendar", bg: "#dc2626", glyph: "25" },
        { display: "Clock", bg: "#1f2937", glyph: "◷" },
        { display: "Finder", bg: "#2563eb", glyph: "☺" },
        { display: "Mail", bg: "#0284c7", glyph: "✉" },
        { display: "Maps", bg: "#16a34a", glyph: "◈" },
        { display: "Messages", bg: "#15803d", glyph: "●" },
        { display: "Notes", bg: "#ca8a04", glyph: "≡" },
        { display: "Preview", bg: "#0369a1", glyph: "◐" },
        { display: "Safari", bg: "#0ea5e9", glyph: "◎" },
        { display: "Terminal", bg: "#18181b", glyph: ">_" },
      ];

  const CATALOG = [
    { id: "calc", kind: "app", display: isKo ? "계산기" : "Calculator", names: ["Calculator", "계산기"], bg: "#ea580c", glyph: "÷", days: 38 },
    { id: "calendar", kind: "app", display: isKo ? "캘린더" : "Calendar", names: ["Calendar", "캘린더"], bg: "#dc2626", glyph: "25", days: 54 },
    { id: "vscode", kind: "app", display: "Visual Studio Code", names: ["Visual Studio Code", "VS Code", "vscode"], bg: "#0284c7", glyph: "</>", days: 72 },
    { id: "chatgpt", kind: "app", display: "ChatGPT", names: ["ChatGPT"], bg: "#10a37f", glyph: "✦", days: 49 },
    { id: "safari", kind: "app", display: "Safari", names: ["Safari", "사파리"], bg: "#0ea5e9", glyph: "◎", days: 65 },
    { id: "terminal", kind: "app", display: isKo ? "터미널" : "Terminal", names: ["Terminal", "터미널"], bg: "#18181b", glyph: ">_", days: 60 },
    { id: "youtube", kind: "action", display: "youtube", names: ["youtube"], desc: T.ytDesc, bg: "rgba(220,38,38,0.12)", fg: "#dc2626", glyph: "▶", days: 22 },
    { id: "make", kind: "action", display: "make", names: ["make"], desc: T.makeDesc, bg: "rgba(29,99,237,0.12)", fg: "#1d63ed", glyph: "✦", days: 18 },
  ];

  // Shared tab visibility listeners
  const visibilityCallbacks = [];
  document.addEventListener("visibilitychange", () => {
    const visible = !document.hidden;
    for (const fn of visibilityCallbacks) fn(visible);
  });

  // Pre-build static grid HTML once (no repeated string rebuilding)
  const GRID_HTML = `<div class="jp-grid" role="list" aria-label="${
    isKo ? "macOS 기본 앱 6열 격자 미리보기 (이름순)" : "Alphabetical 6-column grid of built-in macOS apps"
  }">${BUILTIN_GRID_APPS.map(
    (app, idx) =>
      `<button type="button" class="jp-grid-tile" data-grid-index="${idx}" role="listitem"><span class="jp-grid-icon" style="background:${app.bg}" aria-hidden="true">${app.glyph}</span><span class="jp-grid-name">${app.display}</span></button>`
  ).join("")}</div>`;

  // =========================================================================
  // 1. HERO INTERACTIVE LAUNCHER (Viewport & Visibility Gated + Event Delegated)
  // =========================================================================
  const launcherEl = document.getElementById("hero-launcher");
  if (launcherEl) {
    const inputEl = launcherEl.querySelector("#jp-input");
    const searchIconEl = launcherEl.querySelector("#jp-search-icon");
    const chipEl = launcherEl.querySelector("#jp-chip");
    const chipLabelEl = launcherEl.querySelector("#jp-chip-label");
    const jamoBadgeEl = launcherEl.querySelector("#jp-jamo-badge");
    const bodyEl = launcherEl.querySelector("#jp-body");
    const hintsEl = launcherEl.querySelector("#jp-hints");
    const statusEl = launcherEl.querySelector("#jp-status");
    const scenarioBtns = Array.from(document.querySelectorAll(".scenario-btn"));
    const toggleBtn = document.getElementById("hero-play-toggle");

    const state = {
      query: "",
      pinned: null,
      selected: 0,
      phase: "search",
      makingText: "",
      toastText: "",
      mode: reducedMotionQuery.matches ? "paused" : "auto",
      scenarioIndex: 0,
      stepIndex: 0,
      timer: null,
      inView: true,
      lastBodyKey: "",
      lastHintsKey: "",
    };

    function getResults(query) {
      if (state.pinned) return [];
      const q = query.trim();
      if (!q) return [];
      const matched = [];
      for (const item of CATALOG) {
        const m = matchItem(q, item);
        if (m) matched.push({ item, match: m });
      }
      matched.sort((a, b) => (a.match.tier !== b.match.tier ? a.match.tier - b.match.tier : b.item.days - a.item.days));
      if (matched.length === 0) {
        return [{
          item: { id: "web", kind: "web", display: T.webPrefix + q + T.webSuffix, desc: T.defaultBrowser, bg: "rgba(20,21,23,0.06)", fg: "#4c515c", glyph: "🌐" },
          match: { tier: 3, label: T.tierWeb },
        }];
      }
      return matched.slice(0, 3);
    }

    function renderHints(results) {
      const sel = results[state.selected];
      const key = `${state.phase}|${state.pinned || ""}|${sel ? sel.item.kind : "none"}`;
      if (key === state.lastHintsKey) return;
      state.lastHintsKey = key;

      const parts = [];
      const add = (keys, label) => {
        parts.push(`<span class="jp-hint"><span class="kbd-group">${keys.map((k) => `<span class="kbd">${k}</span>`).join("")}</span> ${label}</span>`);
      };
      if (state.phase === "making") {
        add(["esc"], isKo ? "취소" : "cancel");
      } else if (state.phase === "output") {
        add(["↵"], T.hintCopy);
        add(["⌘", "⇧", "C"], T.hintCopyAll);
      } else if (state.pinned) {
        add(["↵"], state.pinned === "make" ? T.hintMake : T.hintRun);
        add(["esc"], T.hintBack);
      } else {
        if (sel) add(["↵"], sel.item.kind === "app" ? T.hintOpen : sel.item.kind === "action" ? T.hintRun : T.hintSearch);
        add(["Tab"], T.hintAction);
        if (sel && sel.item.kind !== "web") add(["⌘", "↵"], T.hintWeb);
        add(["F3"], T.hintSettings);
      }
      hintsEl.innerHTML = parts.join("");
    }

    function render() {
      if (state.pinned) {
        searchIconEl.hidden = true;
        chipEl.hidden = false;
        chipEl.dataset.theme = state.pinned === "youtube" ? "red" : "blue";
        chipLabelEl.textContent = state.pinned;
        inputEl.placeholder = state.pinned === "make" ? T.placeholderMake : T.placeholderOpt;
      } else {
        searchIconEl.hidden = false;
        chipEl.hidden = true;
        inputEl.placeholder = T.placeholderSearch;
      }

      if (document.activeElement !== inputEl && inputEl.value !== state.query) {
        inputEl.value = state.query;
      }

      if (!state.pinned && hasHangul(state.query)) {
        jamoBadgeEl.textContent = toJamo(state.query).split("").join(" ");
        jamoBadgeEl.classList.add("visible");
      } else {
        jamoBadgeEl.classList.remove("visible");
      }

      const nextStatus = state.mode === "live" ? T.liveMode : state.mode === "auto" ? T.autoMode : T.pausedMode;
      if (statusEl.textContent !== nextStatus) statusEl.textContent = nextStatus;

      const results = getResults(state.query);
      if (state.selected >= results.length) state.selected = 0;

      let bodyKey = "";
      let nextBodyHtml = null;

      if (state.phase === "making") {
        bodyKey = `making|${state.makingText}`;
        if (bodyKey !== state.lastBodyKey) {
          nextBodyHtml = `<div class="jp-progress" role="status"><span class="jp-spinner" aria-hidden="true"></span><span>${state.makingText}</span></div>`;
        }
      } else if (state.phase === "output") {
        bodyKey = "output";
        if (bodyKey !== state.lastBodyKey) {
          nextBodyHtml = `<div class="jp-output"><div class="jp-output-note"><span aria-hidden="true">✦</span><span>${T.makeOutputNote}</span></div><div class="jp-output-line"><span>${T.makeOutputLine}</span><span class="jp-row-tag">${isKo ? "클릭해 복사" : "Enter to copy"}</span></div></div>`;
        }
      } else if (state.phase === "toast") {
        bodyKey = `toast|${state.toastText}`;
        if (bodyKey !== state.lastBodyKey) {
          nextBodyHtml = `<div class="jp-output"><div class="jp-output-note"><span aria-hidden="true">✓</span><span>${state.toastText}</span></div></div>`;
        }
      } else if (state.pinned) {
        bodyKey = `pinned|${state.pinned}`;
        if (bodyKey !== state.lastBodyKey) {
          const a = CATALOG.find((x) => x.id === state.pinned);
          nextBodyHtml = `<div class="jp-row" data-selected="true" style="cursor:default"><span class="jp-row-icon" style="background:${a.bg};color:${a.fg}">${a.glyph}</span><div class="jp-row-text"><div class="jp-row-title">${a.display}</div><div class="jp-row-sub">${T.actionLabel} · ${a.desc}</div></div><span class="jp-row-tag">${state.pinned === "make" ? "CLI" : "Python"}</span></div>`;
        }
      } else if (state.query.trim() === "") {
        bodyKey = "grid";
        if (bodyKey !== state.lastBodyKey) nextBodyHtml = GRID_HTML;
      } else {
        bodyKey = `res|${state.selected}|${results.map((r) => `${r.item.id}:${r.item.display}:${r.match.label}`).join(",")}`;
        if (bodyKey !== state.lastBodyKey) {
          nextBodyHtml = results
            .map((r, i) => {
              const sub = r.item.kind === "app" ? T.appLabel : r.item.kind === "web" ? r.item.desc : `${T.actionLabel} · ${r.item.desc}`;
              const iconStyle = r.item.kind === "app" ? `background:${r.item.bg};color:#ffffff` : `background:${r.item.bg};color:${r.item.fg || "#141517"}`;
              return `<button type="button" class="jp-row" data-index="${i}" data-selected="${i === state.selected}"><span class="jp-row-icon" style="${iconStyle}" aria-hidden="true">${r.item.glyph}</span><span class="jp-row-text"><span class="jp-row-title">${r.item.display}</span><span class="jp-row-sub">${sub}</span></span><span class="jp-row-tag">${r.match.label}</span></button>`;
            })
            .join("");
        }
      }

      if (nextBodyHtml !== null) {
        bodyEl.innerHTML = nextBodyHtml;
        state.lastBodyKey = bodyKey;
      }

      renderHints(results);

      scenarioBtns.forEach((btn, idx) => {
        btn.setAttribute("aria-current", state.mode !== "live" && idx === state.scenarioIndex ? "true" : "false");
      });
      if (toggleBtn) toggleBtn.textContent = state.mode === "auto" ? T.pauseDemo : T.playDemo;
    }

    // Single delegated click listener on #jp-body (zero listener churn)
    bodyEl.addEventListener("click", (e) => {
      const gridBtn = e.target.closest(".jp-grid-tile");
      if (gridBtn) {
        stopAuto("live");
        const app = BUILTIN_GRID_APPS[Number(gridBtn.dataset.gridIndex)];
        if (app) {
          state.phase = "toast";
          state.toastText = T.openedApp + app.display;
          render();
        }
        return;
      }
      const rowBtn = e.target.closest(".jp-row[data-index]");
      if (rowBtn) {
        stopAuto("live");
        state.selected = Number(rowBtn.dataset.index);
        activateSelected();
      }
    });

    function activateSelected() {
      if (state.pinned === "make") {
        state.phase = "output";
        render();
        return;
      }
      if (state.pinned === "youtube") {
        state.phase = "toast";
        state.toastText = state.query.trim() ? T.ranYt + state.query.trim() : T.ranYtHome;
        render();
        return;
      }
      const results = getResults(state.query);
      const sel = results[state.selected];
      if (!sel) return;
      if (sel.item.kind === "action") {
        state.pinned = sel.item.id;
        state.query = "";
        inputEl.value = "";
        state.phase = "pinned";
      } else if (sel.item.kind === "web") {
        state.phase = "toast";
        state.toastText = T.openedWeb + state.query.trim();
      } else {
        state.phase = "toast";
        state.toastText = T.openedApp + sel.item.display;
      }
      render();
    }

    const SCENARIOS = [
      [{ delay: 2400, fn: () => { state.pinned = null; state.phase = "search"; state.query = ""; state.selected = 0; } }],
      [
        { delay: 500, fn: () => { state.pinned = null; state.phase = "search"; state.query = "ㄱ"; state.selected = 0; } },
        { delay: 650, fn: () => { state.query = "계"; } },
        { delay: 650, fn: () => { state.query = "곗"; } },
        { delay: 650, fn: () => { state.query = "계사"; } },
        { delay: 1450, fn: () => { state.query = "계산기"; } },
      ],
      [
        { delay: 400, fn: () => { state.pinned = null; state.phase = "search"; state.query = "y"; state.selected = 0; } },
        { delay: 480, fn: () => { state.query = "you"; } },
        { delay: 720, fn: () => { state.pinned = "youtube"; state.phase = "pinned"; state.query = ""; } },
        { delay: 520, fn: () => { state.query = "swift"; } },
        { delay: 620, fn: () => { state.query = "swift concurrency"; } },
        { delay: 1350, fn: () => { state.phase = "toast"; state.toastText = T.ranYt + "swift concurrency"; } },
      ],
      [
        { delay: 400, fn: () => { state.pinned = null; state.phase = "search"; state.query = "make"; state.selected = 0; } },
        { delay: 680, fn: () => { state.pinned = "make"; state.phase = "pinned"; state.query = ""; } },
        { delay: 620, fn: () => { state.query = isKo ? "내 공인 IP 보여줘" : "show my public IP"; } },
        { delay: 820, fn: () => { state.phase = "making"; state.makingText = T.stageMaking + " 1s"; } },
        { delay: 820, fn: () => { state.phase = "making"; state.makingText = T.stageChecking; } },
        { delay: 1550, fn: () => { state.phase = "output"; } },
      ],
    ];

    function clearTimer() {
      if (state.timer) {
        clearTimeout(state.timer);
        state.timer = null;
      }
    }

    function stopAuto(nextMode) {
      clearTimer();
      state.mode = nextMode;
    }

    function applyStaticSnapshot(idx) {
      state.scenarioIndex = idx;
      state.stepIndex = 0;
      for (const s of SCENARIOS[idx]) s.fn();
      render();
    }

    function canTick() {
      return state.mode === "auto" && state.inView && !document.hidden;
    }

    function runScenario(idx, stepIdx = 0) {
      clearTimer();
      state.scenarioIndex = idx;
      state.stepIndex = stepIdx;
      const steps = SCENARIOS[idx];
      const step = steps[stepIdx];
      step.fn();
      render();

      if (!canTick()) return;
      state.timer = setTimeout(() => {
        if (!canTick()) return;
        if (stepIdx + 1 < steps.length) runScenario(idx, stepIdx + 1);
        else runScenario((idx + 1) % SCENARIOS.length, 0);
      }, step.delay);
    }

    function syncAutoPlayback() {
      if (canTick()) {
        if (!state.timer) runScenario(state.scenarioIndex, state.stepIndex);
      } else {
        clearTimer();
      }
    }

    if ("IntersectionObserver" in window) {
      new IntersectionObserver(
        (entries) => {
          state.inView = entries[0].isIntersecting;
          syncAutoPlayback();
        },
        { threshold: 0.05 }
      ).observe(launcherEl);
    }
    visibilityCallbacks.push(() => syncAutoPlayback());

    inputEl.addEventListener("focus", () => {
      if (state.mode !== "live") {
        stopAuto("live");
        state.pinned = null;
        state.phase = "search";
        state.query = "";
        inputEl.value = "";
        state.selected = 0;
        render();
      }
    });

    inputEl.addEventListener("input", () => {
      stopAuto("live");
      state.query = inputEl.value;
      state.phase = state.pinned ? "pinned" : "search";
      state.selected = 0;
      render();
    });

    inputEl.addEventListener("keydown", (e) => {
      stopAuto("live");
      const results = getResults(state.query);
      if (e.key === "ArrowDown" && results.length) {
        e.preventDefault();
        state.selected = (state.selected + 1) % results.length;
        render();
      } else if (e.key === "ArrowUp" && results.length) {
        e.preventDefault();
        state.selected = (state.selected - 1 + results.length) % results.length;
        render();
      } else if (e.key === "Tab" && !state.pinned) {
        const actionMatch = results.find((r) => r.item.kind === "action");
        if (actionMatch) {
          e.preventDefault();
          state.pinned = actionMatch.item.id;
          state.query = "";
          inputEl.value = "";
          state.phase = "pinned";
          render();
        }
      } else if (e.key === "Backspace" && state.pinned && inputEl.value === "") {
        e.preventDefault();
        state.pinned = null;
        state.phase = "search";
        render();
      } else if (e.key === "Enter") {
        e.preventDefault();
        if (e.metaKey && state.query.trim()) {
          state.phase = "toast";
          state.toastText = T.openedWeb + state.query.trim();
          render();
        } else {
          activateSelected();
        }
      } else if (e.key === "Escape") {
        e.preventDefault();
        if (state.phase === "output" || state.phase === "toast") {
          state.phase = state.pinned ? "pinned" : "search";
        } else if (state.pinned) {
          state.pinned = null;
          state.phase = "search";
        } else {
          state.query = "";
          inputEl.value = "";
        }
        render();
      }
    });

    scenarioBtns.forEach((btn, idx) => {
      btn.addEventListener("click", () => {
        if (reducedMotionQuery.matches || state.mode === "paused") {
          stopAuto("paused");
          applyStaticSnapshot(idx);
        } else {
          state.mode = "auto";
          runScenario(idx, 0);
        }
      });
    });

    if (toggleBtn) {
      toggleBtn.addEventListener("click", () => {
        if (state.mode === "auto") {
          stopAuto("paused");
          render();
        } else {
          state.mode = "auto";
          runScenario(state.scenarioIndex, 0);
        }
      });
    }

    if (state.mode === "auto") runScenario(0, 0);
    else applyStaticSnapshot(0);
  }

  // =========================================================================
  // 2. CHAPTER 1: HANGUL JAMO & MATCHING STAGE (Viewport-gated, class-toggled)
  // =========================================================================
  const jamoSection = document.getElementById("jamo-stage");
  if (jamoSection) {
    const modeBtns = Array.from(document.querySelectorAll(".jamo-mode-btn"));
    const stepPillsWrap = document.getElementById("jamo-step-pills");
    const typedEl = document.getElementById("jamo-typed");
    const streamEl = document.getElementById("jamo-stream");
    const tierEl = document.getElementById("jamo-tier");
    const ribbonEl = document.getElementById("jamo-ribbon");
    const hitIconEl = document.getElementById("jamo-hit-icon");
    const hitNameEl = document.getElementById("jamo-hit-name");
    const hitExplainEl = document.getElementById("jamo-hit-explain");

    const MODES = {
      hangul: {
        name: isKo ? "계산기 · Calculator" : "Calculator · 계산기",
        icon: "÷",
        bg: "#ea580c",
        tiles: ["ㄱ", "ㅖ", "ㅅ", "ㅏ", "ㄴ", "ㄱ", "ㅣ"],
        steps: [
          { input: "ㄱ", hit: [0], tier: T.tierPrefix, explain: isKo ? "초성 ㄱ이 첫 자모와 일치" : "Initial ㄱ matches the first jamo" },
          { input: "계", hit: [0, 1], tier: T.tierPrefix, explain: isKo ? "ㄱ ㅖ 일치 — 후보 그대로 유지" : "ㄱ ㅖ matches cleanly in sequence" },
          { input: "곗", hit: [0, 1, 2], tier: T.tierPrefix, explain: isKo ? "받침 ㅅ을 ㄱ ㅖ ㅅ로 풀어 계산기가 사라지지 않음" : "Mid-composition 곗 splits to ㄱ ㅖ ㅅ so Calculator stays #1" },
          { input: "계사", hit: [0, 1, 2, 3], tier: T.tierPrefix, explain: isKo ? "ㄱ ㅖ ㅅ ㅏ 일치 + 최근 90일 사용 빈도 반영" : "Matches ㄱ ㅖ ㅅ ㅏ, ordered by 90-day usage days" },
          { input: "계산기", hit: [0, 1, 2, 3, 4, 5, 6], tier: T.tierExact, explain: isKo ? "이름 전체 일치 — 최상단 고정" : "Exact name match — pinned to the top tier" },
        ],
      },
      initials: {
        name: "Visual Studio Code",
        icon: "</>",
        bg: "#0284c7",
        tiles: ["V", "S", "C"],
        steps: [
          { input: "v", hit: [0], tier: T.tierInitials, explain: isKo ? "첫 단어 머리글자 V 일치" : "First word initial V matched" },
          { input: "vs", hit: [0, 1], tier: T.tierInitials, explain: isKo ? "V · S 머리글자 일치" : "Word initials V · S matched" },
          { input: "vsc", hit: [0, 1, 2], tier: T.tierInitials, explain: isKo ? "단어 머리글자 V·S·C 일치 — 앞부분 일치와 같은 등급" : "Word initials V·S·C match in the primary match tier" },
        ],
      },
      scattered: {
        name: "ChatGPT",
        icon: "✦",
        bg: "#10a37f",
        tiles: ["C", "h", "a", "t", "G", "P", "T"],
        steps: [
          { input: "c", hit: [0], tier: T.tierPrefix, explain: isKo ? "첫 글자 C 일치" : "Prefix C matched" },
          { input: "ca", hit: [0, 2], tier: T.tierScattered, explain: isKo ? "순서대로 흩어진 C · a 일치" : "Ordered scattered letters C · a" },
          { input: "cat", hit: [0, 2, 3], tier: T.tierScattered, explain: isKo ? "흩어진 글자 C·a·t 일치 — 앞부분 일치 다음에 정렬" : "Scattered letters C·a·t — ranked cleanly below prefix matches" },
        ],
      },
    };

    let activeMode = "hangul";
    let activeStep = 2; // Start on the iconic "곗" frame
    let cycleTimer = null;
    let inView = false;
    let userLocked = false;
    let cellNodes = [];
    let pillNodes = [];

    function buildModeDOM(modeKey) {
      const m = MODES[modeKey];
      hitIconEl.textContent = m.icon;
      hitIconEl.style.background = m.bg;
      hitNameEl.textContent = m.name;

      ribbonEl.style.setProperty("--cols", String(m.tiles.length));
      ribbonEl.innerHTML = m.tiles.map((ch) => `<span class="jamo-cell">${ch}</span>`).join("");
      cellNodes = Array.from(ribbonEl.children);

      stepPillsWrap.innerHTML = m.steps
        .map((s, i) => `<button type="button" class="jamo-step-pill" data-step="${i}" aria-current="false">${s.input}</button>`)
        .join("");
      pillNodes = Array.from(stepPillsWrap.children);
    }

    function applyStep(idx) {
      const m = MODES[activeMode];
      activeStep = idx % m.steps.length;
      const step = m.steps[activeStep];
      typedEl.textContent = step.input;
      if (streamEl) {
        streamEl.textContent = step.hit.map((i) => m.tiles[i]).join(" · ");
      }
      tierEl.textContent = step.tier;
      hitExplainEl.textContent = step.explain;

      const hitSet = new Set(step.hit);
      for (let i = 0; i < cellNodes.length; i++) {
        cellNodes[i].classList.toggle("is-hit", hitSet.has(i));
      }
      for (let i = 0; i < pillNodes.length; i++) {
        pillNodes[i].setAttribute("aria-current", i === activeStep ? "true" : "false");
      }
    }

    function stopCycle() {
      if (cycleTimer) {
        clearInterval(cycleTimer);
        cycleTimer = null;
      }
    }

    function syncCycle() {
      stopCycle();
      if (reducedMotionQuery.matches || userLocked || !inView || document.hidden) return;
      cycleTimer = setInterval(() => {
        if (!inView || document.hidden || userLocked) {
          stopCycle();
          return;
        }
        applyStep((activeStep + 1) % MODES[activeMode].steps.length);
      }, 1500);
    }

    modeBtns.forEach((btn) => {
      btn.addEventListener("click", () => {
        userLocked = true;
        stopCycle();
        activeMode = btn.dataset.mode;
        modeBtns.forEach((b) => b.setAttribute("aria-pressed", b === btn ? "true" : "false"));
        buildModeDOM(activeMode);
        applyStep(activeMode === "hangul" ? 2 : MODES[activeMode].steps.length - 1);
      });
    });

    stepPillsWrap.addEventListener("click", (e) => {
      const btn = e.target.closest(".jamo-step-pill");
      if (!btn) return;
      userLocked = true;
      stopCycle();
      applyStep(Number(btn.dataset.step));
    });

    if ("IntersectionObserver" in window) {
      new IntersectionObserver(
        (entries) => {
          inView = entries[0].isIntersecting;
          syncCycle();
        },
        { threshold: 0.25 }
      ).observe(jamoSection);
    }
    visibilityCallbacks.push(() => syncCycle());

    buildModeDOM(activeMode);
    applyStep(activeStep);
  }

  // =========================================================================
  // 3. CHAPTER 2: LAZY HARDWARE-DECODED DEMO VIDEO (Zero load on first screen)
  // =========================================================================
  const videoEl = document.getElementById("demo-video");
  const videoToggleBtn = document.getElementById("video-toggle-btn");
  const videoBadge = document.getElementById("video-status-badge");
  if (videoEl && videoToggleBtn) {
    let loaded = false;
    let userPaused = reducedMotionQuery.matches;
    let inView = false;

    function updateVideoUI(playing, showBadge) {
      videoToggleBtn.textContent = playing ? T.pauseVideo : T.playVideo;
      if (videoBadge) {
        videoBadge.hidden = !showBadge;
        videoBadge.textContent = T.videoPausedBadge;
      }
    }

    function ensureLoaded() {
      if (loaded) return;
      const src = videoEl.dataset.src;
      if (!src) return;
      videoEl.src = src;
      loaded = true;
    }

    function syncVideo() {
      if (inView && !userPaused && !document.hidden) {
        ensureLoaded();
        const p = videoEl.play();
        if (p && typeof p.catch === "function") p.catch(() => {});
        updateVideoUI(true, false);
      } else {
        if (!videoEl.paused) videoEl.pause();
        updateVideoUI(false, inView && userPaused);
      }
    }

    videoToggleBtn.addEventListener("click", () => {
      userPaused = !userPaused;
      if (!userPaused) ensureLoaded();
      syncVideo();
    });

    if ("IntersectionObserver" in window) {
      new IntersectionObserver(
        (entries) => {
          inView = entries[0].isIntersecting;
          syncVideo();
        },
        { threshold: 0.2 }
      ).observe(videoEl);
    }
    visibilityCallbacks.push(() => syncVideo());

    updateVideoUI(false, false);
  }

  // =========================================================================
  // 4. CHAPTER 3: INTERACTIVE 1.3.0 SETTINGS -> GENERAL PREVIEW
  // =========================================================================
  const miniScreen = document.getElementById("mini-screen");
  if (miniScreen) {
    const miniGrid = document.getElementById("mini-launcher-grid");
    const miniEmpty = document.getElementById("mini-launcher-empty");
    const miniPlaceholder = document.getElementById("mini-placeholder");
    const miniHint = document.getElementById("mini-hint");
    const miniPosTag = document.getElementById("mini-pos-tag");
    const miniControls = document.getElementById("mini-controls");
    const miniLabels = Array.from(miniScreen.querySelectorAll(".mini-dot-app span"));

    const NAMES_EN = ["App Store", "Calculator", "Calendar", "Clock", "Finder", "Mail", "Maps", "Messages", "Notes", "Preview", "Safari", "Terminal"];
    const NAMES_KO = ["계산기", "메모", "메시지", "미리보기", "미리알림", "사전", "시계", "시스템 설정", "캘린더", "터미널", "Finder", "Safari"];

    let miniKo = isKo;

    function syncPosTag() {
      if (!miniPosTag) return;
      const isLast = miniScreen.dataset.pos === "last";
      if (miniKo) {
        miniPosTag.textContent = isLast ? "마지막 종료 지점 · 재시작 후 유지" : "항상 가운데 상단 · 위에서 1/3";
      } else {
        miniPosTag.textContent = isLast ? "Last position · remembered" : "Top center · 1/3 down";
      }
    }

    miniControls.addEventListener("click", (e) => {
      const btn = e.target.closest(".seg-btn");
      if (!btn) return;
      const group = btn.parentElement;
      group.querySelectorAll(".seg-btn").forEach((b) => b.setAttribute("aria-pressed", b === btn ? "true" : "false"));

      if (btn.dataset.pos) {
        miniScreen.dataset.pos = btn.dataset.pos;
        syncPosTag();
      } else if (btn.dataset.grid) {
        const show = btn.dataset.grid === "on";
        miniGrid.dataset.hidden = show ? "false" : "true";
        miniEmpty.hidden = show;
      } else if (btn.dataset.lang) {
        miniKo = btn.dataset.lang === "ko";
        miniPlaceholder.textContent = miniKo ? "앱, 액션, 루틴 검색" : "Search apps, actions, and routines";
        miniHint.textContent = miniKo ? "Tab 만들기 · F3 설정" : "F3 settings";
        miniEmpty.textContent = miniKo ? "앱 이름을 입력하거나 Tab으로 액션을 실행하세요." : "Type an app name or press Tab for actions.";
        const names = miniKo ? NAMES_KO : NAMES_EN;
        miniLabels.forEach((el, i) => {
          if (names[i]) el.textContent = names[i];
        });
        syncPosTag();
      }
    });
  }

  // =========================================================================
  // 5. MOBILE NAVIGATION DRAWER
  // =========================================================================
  const menuBtn = document.getElementById("mobile-menu-btn");
  const drawer = document.getElementById("mobile-drawer");
  if (menuBtn && drawer) {
    function setOpen(open) {
      drawer.dataset.open = open ? "true" : "false";
      menuBtn.setAttribute("aria-expanded", open ? "true" : "false");
    }
    menuBtn.addEventListener("click", () => setOpen(drawer.dataset.open !== "true"));
    drawer.querySelectorAll("a").forEach((link) => link.addEventListener("click", () => setOpen(false)));
    document.addEventListener("keydown", (e) => {
      if (e.key === "Escape" && drawer.dataset.open === "true") {
        setOpen(false);
        menuBtn.focus();
      }
    });
  }
})();
