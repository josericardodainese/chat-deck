import Foundation

/// Semantic, cosmetic skin for Google Chat running inside a pane.
///
/// The script never reads message text or sends data anywhere. It resolves a small
/// number of stable/semantic hooks in the host page, tags those elements with
/// ChatDeck-owned attributes, and uses those tags as the only stable CSS surface.
enum ZenSkin {
    static func script(enabled: Bool) -> String {
        template.replacingOccurrences(of: "__ENABLED__", with: enabled ? "true" : "false")
    }

    private static let template = #"""
(() => {
  'use strict';

  const enabled = __ENABLED__;
  const STYLE_ID = 'chatdeck-zen-style';
  const ATTR = 'data-cdz';
  const TAG = {
    rail: 'rail',
    hide: 'hide',
    feed: 'feed',
    shell: 'shell',
    layout: 'layout',
    aux: 'aux',
    flat: 'flat',
    stream: 'stream',
    composer: 'composer',
    composerWrap: 'composer-wrap',
    composerPill: 'composer-pill'
  };

  // Selector chains are ordered most-specific first and end in locale-independent hooks.
  const SEL = {
    banner: ['header[role="banner"]', '[role="banner"]'],
    search: ['[role="search"]', 'form[role="search"]'],
    main: ['[role="main"][data-group-id]', '[role="main"]'],
    sidebarRows: [
      '[data-section-type="1"] [role="listitem"][data-group-id],[data-section-type="2"] [role="listitem"][data-group-id]'
    ],
    sidebarSections: ['[data-section-type="1"],[data-section-type="2"]'],
    homeRows: ['[role="listitem"][data-group-id][data-is-unread]'],
    topic: ['c-wiz[data-topic-id]', '[data-topic-id]'],
    compose: ['[role="main"] [role="textbox"]', '[role="textbox"]'],
    fab: ['[data-is-fab]']
  };

  const sel = (key) => (SEL[key] || []).join(',');
  const first = (key, root = document) => {
    for (const query of SEL[key] || []) {
      try {
        const found = root.querySelector(query);
        if (found) return found;
      } catch (_) {}
    }
    return null;
  };
  const visible = (el) => {
    if (!el || !el.isConnected) return false;
    const r = el.getBoundingClientRect();
    return r.width > 4 && r.height > 4;
  };
  const firstVisible = (key, root = document) => {
    for (const query of SEL[key] || []) {
      try {
        const found = Array.from(root.querySelectorAll(query)).find(visible);
        if (found) return found;
      } catch (_) {}
    }
    return null;
  };
  const attrName = (tag) => `${ATTR}-${tag}`;
  const tagSelector = (tag) => `[${attrName(tag)}]`;
  const setTag = (el, tag) => {
    if (el && !el.hasAttribute(attrName(tag))) el.setAttribute(attrName(tag), '');
  };
  const clearTag = (tag) => {
    document.querySelectorAll(tagSelector(tag)).forEach((el) => el.removeAttribute(attrName(tag)));
  };
  const rect = (el) => el ? el.getBoundingClientRect() : new DOMRect();

  function declarationBlock(declarations) {
    return Object.entries(declarations).map(([key, value]) => `${key}:${value} !important;`).join('');
  }
  function rule(selectors, declarations) {
    return `${selectors.join(',')}{${declarationBlock(declarations)}}`;
  }

  function buildCSS() {
    const parts = [];
    const rail = tagSelector(TAG.rail);
    const feed = tagSelector(TAG.feed);
    const shell = tagSelector(TAG.shell);
    const layout = tagSelector(TAG.layout);
    const aux = tagSelector(TAG.aux);
    const flat = tagSelector(TAG.flat);
    const stream = tagSelector(TAG.stream);
    const composer = tagSelector(TAG.composer);
    const composerWrap = tagSelector(TAG.composerWrap);
    const composerPill = tagSelector(TAG.composerPill);

    parts.push(rule(SEL.banner.concat(SEL.search), { display: 'none' }));
    parts.push(rule([feed, aux], { display: 'none' }));

    // Content layout: the shell/wrapper are resolved in JS, so these rules do not
    // depend on any generated Google class or noisy descendant selector.
    parts.push(rule([layout, shell, '[role="main"][data-group-id]'], {
      flex: '1 1 auto',
      width: 'auto',
      'max-width': 'none',
      'min-width': '0'
    }));

    // Compact, rectangular navigation rail.
    parts.push(rule([rail], {
      width: '190px',
      'min-width': '190px',
      'max-width': '190px',
      flex: '0 0 190px',
      'overflow-x': 'hidden',
      background: '#fafafa',
      'border-right': '1px solid #dadce0',
      'border-radius': '0',
      'box-shadow': 'none'
    }));
    parts.push(rule([`${rail} div`, `${rail} section`, `${rail} c-wiz`], {
      'border-radius': '0',
      'box-shadow': 'none'
    }));
    parts.push(rule([`${rail} *:not(img):not(image)`], {
      'background-color': 'transparent',
      color: '#3c4043',
      'border-color': 'transparent'
    }));
    parts.push(rule([`${rail} c-wiz:not([hidden])`], { 'background-color': '#fafafa' }));
    parts.push(rule([`${rail} [data-section-type]:not([data-section-type="1"]):not([data-section-type="2"])`, `${rail} ${tagSelector(TAG.hide)}`], {
      display: 'none'
    }));
    parts.push(rule([`${rail} [role="listitem"][data-group-id]`], {
      'min-height': '36px',
      height: '36px',
      'border-radius': '4px'
    }));
    parts.push(rule([`${rail} [role="listitem"][data-group-id] *`], { 'font-size': '12px' }));
    parts.push(rule([`${rail} img`], { 'max-width': '24px', 'max-height': '24px' }));
    parts.push(rule([`${rail} *:hover`], { 'background-color': 'transparent' }));
    parts.push(rule([`${rail} [role="listitem"]:hover`], { 'background-color': 'rgba(60,64,67,0.08)' }));

    // Native Chat FAB hook (data-is-fab), restyled as a normal minimal button.
    parts.push(rule([`${rail} [data-is-fab]`], {
      background: '#fff',
      border: '1px solid #dadce0',
      'border-radius': '6px',
      'box-shadow': 'none',
      'min-height': '34px',
      margin: '6px 8px'
    }));
    parts.push(rule([`${rail} [data-is-fab] *:not(img):not(image)`], {
      'border-radius': '6px',
      'box-shadow': 'none'
    }));

    // Flat application surfaces. Nodes are tagged geometrically in JS; CSS never scans
    // the page with broad structural selectors.
    parts.push(rule([flat], {
      'border-radius': '0',
      'box-shadow': 'none'
    }));

    // Full-width conversation stream.
    parts.push(rule([stream], {
      'max-width': 'none',
      width: 'auto',
      'margin-left': '0',
      'margin-right': '0',
      'align-self': 'stretch'
    }));
    parts.push(rule(['[role="main"] c-wiz[data-topic-id]', '[role="main"] [data-topic-id]'], {
      'padding-left': '16px',
      'padding-right': '16px',
      'align-self': 'flex-start',
      'margin-left': '0',
      'margin-right': '0',
      width: '100%',
      'box-sizing': 'border-box'
    }));

    // Composer: one rectangular bordered box, aligned with the full-width stream.
    parts.push(rule([composerWrap], {
      'max-width': 'none',
      width: 'auto',
      flex: '1 1 auto',
      'justify-content': 'flex-start',
      'align-items': 'stretch'
    }));
    parts.push(rule([composer], {
      'max-width': 'none',
      width: 'auto',
      flex: '1 1 auto',
      'align-self': 'stretch',
      'margin-left': '16px',
      'margin-right': '16px',
      'border-radius': '6px',
      border: '1px solid #dadce0',
      'box-shadow': 'none'
    }));
    parts.push(rule([composerPill], {
      'border-radius': '6px',
      'background-color': 'transparent',
      'box-shadow': 'none'
    }));

    return parts.join('\n');
  }

  function markLeanRail(rail) {
    if (!rail) return;
    const keepSelector = '[data-section-type="1"],[data-section-type="2"]';
    const wanted = new Set();
    rail.querySelectorAll('[role="button"],[role="listitem"],[role="link"]').forEach((el) => {
      if (el.closest(keepSelector) || el.closest(sel('fab'))) return;
      wanted.add(el);
    });
    rail.querySelectorAll(tagSelector(TAG.hide)).forEach((el) => {
      if (!wanted.has(el)) el.removeAttribute(attrName(TAG.hide));
    });
    wanted.forEach((el) => {
      if (!el.hasAttribute(attrName(TAG.hide))) el.setAttribute(attrName(TAG.hide), '');
    });
  }

  function tagRail(main) {
    const existing = document.querySelector(tagSelector(TAG.rail));
    if (existing && existing.isConnected && !(main && existing.contains(main))) {
      markLeanRail(existing);
      return existing;
    }
    clearTag(TAG.rail);

    const anchor = firstVisible('sidebarRows') || firstVisible('sidebarSections');
    if (!anchor) return null;
    let node = anchor;
    let rail = null;
    const maxRailWidth = Math.min(520, Math.max(320, window.innerWidth * 0.55));
    while (node && node !== document.documentElement) {
      if (main && node.contains(main)) break;
      const r = rect(node);
      const pr = node.parentElement ? rect(node.parentElement) : new DOMRect();
      // Ignore row-sized containers. The rail root is tall; then keep climbing
      // through equal-width wrappers and stop at the first large width jump.
      if (r.width >= 220 && r.width <= maxRailWidth && r.height >= window.innerHeight * 0.45 && r.left <= 24) {
        rail = node;
        if (pr.width > r.width + 80) break;
      }
      node = node.parentElement;
    }
    if (!rail) return null;
    setTag(rail, TAG.rail);
    markLeanRail(rail);
    return rail;
  }

  function tagFeed(main) {
    clearTag(TAG.feed);
    const row = Array.from(document.querySelectorAll(sel('homeRows')))
      .find((el) => visible(el) && !el.closest('[data-section-type]'));
    if (!row) return null;

    let feed = row.closest('[role="region"]');
    if (!feed) {
      let node = row.parentElement;
      while (node && node !== document.body) {
        const r = rect(node);
        if (r.height > 240 && r.width > 240 && r.width < window.innerWidth * 0.7) {
          feed = node;
          break;
        }
        node = node.parentElement;
      }
    }
    if (!feed || (main && feed.contains(main))) return null;

    // Hide the whole half-width Home card rather than only its inner region.
    let card = feed;
    while (card.parentElement && card.parentElement !== document.body) {
      const cr = rect(card);
      const pr = rect(card.parentElement);
      if (pr.width > cr.width + 80 || Math.abs(pr.left - cr.left) > 8) break;
      card = card.parentElement;
    }
    setTag(card, TAG.feed);
    return card;
  }

  function commonAncestor(a, b) {
    if (!a || !b) return null;
    const ancestors = new Set();
    let node = a;
    while (node) {
      ancestors.add(node);
      node = node.parentElement;
    }
    node = b;
    while (node) {
      if (ancestors.has(node)) return node;
      node = node.parentElement;
    }
    return null;
  }

  function findContentShell(anchor, rail) {
    if (!anchor) return null;
    const railRight = rail ? rect(rail).right : 0;
    let candidate = anchor;
    let node = anchor;
    while (node && node.parentElement && node.parentElement !== document.body) {
      const parent = node.parentElement;
      const pr = rect(parent);
      if (rail && parent.contains(rail)) break;
      if (pr.left < railRight - 4) break;
      candidate = parent;
      node = parent;
    }
    return candidate;
  }

  function tagShell(main, feed, rail) {
    clearTag(TAG.shell);
    clearTag(TAG.layout);
    const shell = findContentShell(main || feed, rail);
    if (!shell) return { shell: null, wrap: null };
    if (shell !== main) setTag(shell, TAG.shell);

    let wrap = rail && shell ? commonAncestor(rail, shell) : null;
    if (wrap && wrap !== document.body && wrap !== document.documentElement) setTag(wrap, TAG.layout);
    return { shell, wrap };
  }

  function tagStream(main) {
    document.querySelectorAll(tagSelector(TAG.stream)).forEach((el) => {
      if (!el.isConnected) el.removeAttribute(attrName(TAG.stream));
    });
    if (!main || document.querySelector(tagSelector(TAG.stream))) return;
    const topic = first('topic', main);
    if (!topic) return;
    const mainWidth = rect(main).width;
    let node = topic;
    while (node && node !== main && node !== document.body) {
      const maxWidth = getComputedStyle(node).maxWidth;
      if (maxWidth.endsWith('px') && parseFloat(maxWidth) > 200 && parseFloat(maxWidth) < mainWidth) {
        setTag(node, TAG.stream);
        return;
      }
      node = node.parentElement;
    }
  }

  function tagComposer(main) {
    [TAG.composer, TAG.composerWrap, TAG.composerPill].forEach((tag) => {
      document.querySelectorAll(tagSelector(tag)).forEach((el) => {
        if (!el.isConnected) el.removeAttribute(attrName(TAG.stream));
      });
    });
    if (!main || document.querySelector(tagSelector(TAG.composer))) return;
    const textbox = first('compose', main);
    if (!textbox) return;

    let node = textbox;
    for (let i = 0; i < 10 && node; i += 1) {
      const style = getComputedStyle(node);
      const wide = rect(node).width > 300;
      if (wide && (parseFloat(style.borderTopLeftRadius) || 0) >= 16) setTag(node, TAG.composerPill);
      const color = style.backgroundColor.match(/rgba?\((\d+),\s*(\d+),\s*(\d+)(?:,\s*([\d.]+))?/);
      const opaque = color && (color[4] === undefined || Number(color[4]) > 0.5);
      if (opaque && wide) {
        setTag(node, TAG.composer);
        if (node.parentElement) setTag(node.parentElement, TAG.composerWrap);
        return;
      }
      node = node.parentElement;
    }
  }

  function tagFlatSurfaces(shell) {
    clearTag(TAG.flat);
    if (!shell) return;
    const walk = (el, depth) => {
      if (!el || depth > 12) return;
      for (const child of el.children) {
        const r = rect(child);
        const large = r.width >= 120 && r.height >= 180;
        if (large && !child.closest('[data-topic-id]')) {
          const style = getComputedStyle(child);
          const radius = parseFloat(style.borderTopLeftRadius) || 0;
          if (radius >= 8 || style.boxShadow !== 'none') setTag(child, TAG.flat);
        }
        if (r.width >= 100 && r.height >= 100) walk(child, depth + 1);
      }
    };
    walk(shell, 0);
  }

  function tagAuxPanel(rail, shell, wrap) {
    clearTag(TAG.aux);
    if (!rail || !shell) return;
    const host = wrap && wrap.parentElement ? wrap.parentElement : null;
    if (!host) return;

    const markIfAux = (el, depth) => {
      if (!el || depth > 4) return;
      if (el !== wrap) {
        const r = rect(el);
        if (r.width >= 20 && r.width <= 110 && r.height >= 180 && r.left > rect(shell).right - 4) {
          setTag(el, TAG.aux);
          return;
        }
      }
      for (const child of el.children) markIfAux(child, depth + 1);
    };
    for (const child of host.children) {
      if (child !== wrap) markIfAux(child, 0);
    }
  }

  function applyTags() {
    const main = first('main');
    const rail = tagRail(main);
    const feed = tagFeed(main);
    const { shell, wrap } = tagShell(main, feed, rail);
    if (main) {
      tagStream(main);
      tagComposer(main);
    }
    tagFlatSurfaces(shell);
    tagAuxPanel(rail, shell, wrap);
  }

  function teardown() {
    document.getElementById(STYLE_ID)?.remove();
    Object.values(TAG).forEach(clearTag);
    if (window.__chatdeckZenObserver) {
      window.__chatdeckZenObserver.disconnect();
      window.__chatdeckZenObserver = null;
    }
    window.__chatdeckZenScheduled = false;
    return true;
  }

  if (!enabled) return teardown();

  let style = document.getElementById(STYLE_ID);
  if (!style) {
    style = document.createElement('style');
    style.id = STYLE_ID;
    document.documentElement.appendChild(style);
  }
  style.textContent = buildCSS();

  const schedule = () => {
    if (window.__chatdeckZenScheduled) return;
    window.__chatdeckZenScheduled = true;
    setTimeout(() => {
      window.__chatdeckZenScheduled = false;
      try { applyTags(); } catch (_) {}
    }, 140);
  };

  try { applyTags(); } catch (_) {}

  if (!window.__chatdeckZenObserver && document.body) {
    window.__chatdeckZenObserver = new MutationObserver((mutations) => {
      for (const mutation of mutations) {
        if (mutation.addedNodes && mutation.addedNodes.length) {
          schedule();
          return;
        }
      }
    });
    window.__chatdeckZenObserver.observe(document.body, { childList: true, subtree: true });
  }
  return true;
})()
"""#
}
