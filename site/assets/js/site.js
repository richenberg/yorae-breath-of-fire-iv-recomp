/* Yorae Project page: sticky bar, before/after pairs, gallery, lightbox and
   release data. Plain JavaScript; the page still reads without it. */
(function () {
  'use strict';

  var REPO = 'https://github.com/richenberg/yorae-breath-of-fire-iv-recomp';
  var API = 'https://api.github.com/repos/richenberg/yorae-breath-of-fire-iv-recomp/releases';
  var MAX_RELEASES = 8;

  // The page under /pt/ sets lang and data-base on <html>, and is otherwise
  // the same markup, so paths and the few strings built here follow those two.
  var DOC = document.documentElement;
  var PT = /^pt/i.test(DOC.getAttribute('lang') || '');
  var BASE = DOC.getAttribute('data-base') || '';
  var DATE_LOCALE = PT ? 'pt-BR' : 'en-GB';
  var WORDS = PT ? {
    newest: 'Mais recente',
    notesOn: 'As notas de cada vers\u00e3o est\u00e3o no ',
    notesEnd: '.'
  } : {
    newest: 'Newest',
    notesOn: 'Release notes are published on ',
    notesEnd: '.'
  };

  // Used when shots/gallery.json is absent or unreadable (file://, say).
  // Slugs and captions follow tools/assets/site_shots.py.
  // slug, name, caption. Slugs and captions follow tools/assets/site_shots.py.
  var SHOTS = [
    ['ps1-after', 'Widescreen and HD-2D', 'Native widescreen with the HD-2D pass.'],
    ['aspect-219', 'Ultrawide', 'Ultrawide, 21:9. 32:9 works too.'],
    ['rays-on', 'Cloud shadows', 'Cloud shadows drifting over the shallows.'],
    ['battle', 'Battle', 'Battle, with the redrawn HUD.'],
    ['menu', 'The camp menu', 'The camp menu, drawn in TrueType.'],
    ['preset-vivid', 'The Vivid preset', 'The Vivid preset.'],
    ['scenery-dock', 'The pier', 'Boats at the pier.'],
    ['scenery-wall', 'The wall town', 'The wall town.'],
    ['scenery-temple', 'The temple', 'The temple, lit from within.'],
    ['scenery-market', 'The market', 'Market stalls.'],
    ['scenery-beach', 'The shallows', 'The shallows.'],
    ['scenery-town', 'The desert town', 'The desert town.']
  ];

  // Same order as SHOTS: name, caption.
  var SHOTS_PT = [
    ['Widescreen e HD-2D', 'Widescreen nativo com o passe HD-2D.'],
    ['Ultrawide', 'Ultrawide, 21:9. 32:9 tamb\u00e9m funciona.'],
    ['Sombras de nuvem', 'Sombras de nuvem passando sobre a \u00e1gua rasa.'],
    ['Batalha', 'Uma batalha, com a HUD redesenhada.'],
    ['O menu de acampamento', 'O menu de acampamento, desenhado em TrueType.'],
    ['O preset Vivid', 'O preset Vivid.'],
    ['O p\u00eder', 'Barcos no p\u00eder.'],
    ['A cidade murada', 'A cidade murada.'],
    ['O templo', 'O templo, iluminado por dentro.'],
    ['O mercado', 'As barracas do mercado.'],
    ['A \u00e1gua rasa', 'A \u00e1gua rasa.'],
    ['A cidade do deserto', 'A cidade do deserto.']
  ];

  var SVG_NS = 'http://www.w3.org/2000/svg';

  var reducedMotion = window.matchMedia('(prefers-reduced-motion: reduce)').matches;

  function $(sel, root) { return (root || document).querySelector(sel); }
  function $$(sel, root) {
    return Array.prototype.slice.call((root || document).querySelectorAll(sel));
  }
  function el(tag, cls, text) {
    var node = document.createElement(tag);
    if (cls) node.className = cls;
    if (text) node.textContent = text;
    return node;
  }

  /* ── header ── */

  function initBar() {
    var bar = $('#bar');
    if (!bar) return;
    function update() { bar.classList.toggle('stuck', window.scrollY > 8); }
    window.addEventListener('scroll', update, { passive: true });
    update();
  }

  /* ── hero video: no autoplaying footage for reduced motion ── */

  function initHero() {
    if (!reducedMotion) return;
    var frame = $('.hero-video iframe');
    if (frame) frame.parentNode.removeChild(frame);
  }

  /* ── the enlarge control ──
     Every picture gets its own target, so the page never has to guess
     whether a press on a pair meant "drag" or "look closer". */

  function zoomIcon() {
    var svg = document.createElementNS(SVG_NS, 'svg');
    svg.setAttribute('viewBox', '0 0 20 20');
    svg.setAttribute('aria-hidden', 'true');
    var path = document.createElementNS(SVG_NS, 'path');
    path.setAttribute('d',
      'M12 3h5v5 M17 3l-6 6 M8 17H3v-5 M3 17l6-6');
    path.setAttribute('stroke-linecap', 'round');
    path.setAttribute('stroke-linejoin', 'round');
    svg.appendChild(path);
    return svg;
  }

  // data lives on the trigger, so the lightbox needs no registry of its own
  function describe(node, shot) {
    node.setAttribute('data-zoom', '');
    node.dataset.zoomSrc = shot.src;
    node.dataset.zoomAlt = shot.alt || '';
    node.dataset.zoomCap = shot.caption || shot.alt || '';
    node.dataset.zoomTitle = shot.title || '';
    node.dataset.zoomW = shot.width || '';
    node.dataset.zoomH = shot.height || '';
    return node;
  }

  function addZoomButton(container, shot, open) {
    var button = el('button', 'zoom-btn');
    button.type = 'button';
    button.setAttribute('aria-label', shot.compare
      ? 'Compare these two full size'
      : 'See this picture full size');
    button.appendChild(zoomIcon());
    describe(button, shot);
    if (shot.compare) button.dataset.zoomCompare = '';
    button.addEventListener('click', function (e) {
      e.preventDefault();
      if (open) open(button);
    });
    container.appendChild(button);
    return button;
  }

  /* A picture's name is the heading of the block it belongs to: the h3 of
     its feature, pair or card, and failing that the section's own h2. The
     lightbox shows it, so an enlarged picture still says what it is of. */
  function titleFor(node) {
    var host = node.closest && node.closest('article');
    var h = host && host.querySelector('h3');
    if (h) return h.textContent.trim();
    var sec = node.closest && node.closest('section');
    var h2 = sec && sec.querySelector('h2');
    return h2 ? h2.textContent.trim() : '';
  }

  function imgInfo(img) {
    return {
      src: img.getAttribute('src') || img.currentSrc,
      alt: img.alt,
      width: img.getAttribute('width'),
      height: img.getAttribute('height')
    };
  }

  /* Single pictures: the button in the corner, and the picture itself. */
  function initFigures(open) {
    $$('figure.shot, .card').forEach(function (box) {
      var img = $('img', box);
      if (!img) return;
      var capNode = $('figcaption', box);
      var shot = imgInfo(img);
      shot.caption = capNode ? capNode.textContent.trim() : img.alt;
      shot.title = titleFor(box);
      var button = addZoomButton(box, shot, open);
      img.classList.add('is-zoomable');
      img.addEventListener('click', function () { if (open) open(button); });
    });
  }

  /* ── before/after pairs ──
     While the pointer is down the split is the pointer: the script writes
     clip-path on the second picture and a transform on the seam, element by
     element, with no transition and nothing driven through a parent
     variable. A press that neither moves nor changes the split is a click,
     and opens the picture instead. */

  function initCompare(open) {
    $$('figure.compare[data-compare]').forEach(function (fig) {
      var range = $('input[type="range"]', fig);
      var after = $('.cmp-b', fig);
      var before = $('.cmp-a', fig);
      var seam = $('.cmp-seam', fig);
      if (!range || !after) return;

      var labels = $$('figcaption span', fig).map(function (s) {
        return s.textContent.trim();
      });
      var width = fig.clientWidth;

      if (seam) { seam.style.left = '0px'; }

      function paint() {
        var v = Number(range.value);
        after.style.clipPath = 'inset(0 0 0 ' + v + '%)';
        if (seam) seam.style.transform = 'translateX(' + (width * v / 100) + 'px)';
        if (labels.length === 2) {
          range.setAttribute('aria-valuetext',
            v + '% ' + labels[0] + ', ' + (100 - v) + '% ' + labels[1]);
        }
      }
      function remeasure() { width = fig.clientWidth; paint(); }
      // the lightbox calls this after it has moved the figure in or out
      fig.remeasure = remeasure;

      range.addEventListener('input', paint);
      range.addEventListener('change', paint);
      if (window.ResizeObserver) {
        new ResizeObserver(remeasure).observe(fig);
      } else {
        window.addEventListener('resize', remeasure);
      }
      paint(); // the browser may restore a value on reload

      if (!before || !open) return;
      // Enlarging a pair enlarges the pair: the lightbox takes this very
      // figure in, slider and all, and gives it back on close.
      var button = addZoomButton(fig, {
        compare: true,
        src: before.getAttribute('src'),
        alt: before.alt,
        title: titleFor(fig),
        caption: 'Drag the seam to compare. ' +
          (labels[0] || 'Before') + ' on the left, ' +
          (labels[1] || 'After') + ' on the right.'
      }, open);

      // a press that went nowhere and moved nothing was meant as a click
      var down = null;
      range.addEventListener('pointerdown', function (e) {
        down = { x: e.clientX, y: e.clientY, v: range.value, t: Date.now() };
      });
      range.addEventListener('pointerup', function (e) {
        var start = down;
        down = null;
        if (!start) return;
        var moved = Math.abs(e.clientX - start.x) + Math.abs(e.clientY - start.y);
        if (moved < 6 && range.value === start.v && Date.now() - start.t < 400) {
          open(button);
        }
      });
      range.addEventListener('pointercancel', function () { down = null; });
    });
  }

  /* ── lightbox ──
     One dialog for every picture on the page. The triggers are read from
     the document each time, so the gallery can fill in later. */

  function initLightbox() {
    var box = $('dialog[data-lightbox]');
    if (!box || typeof box.showModal !== 'function') return null;
    var frame = $('.lightbox-frame', box);
    var img = $('img', box);
    var cap = $('.lightbox-cap', box);
    var title = $('.lightbox-title', box);
    var close = $('.lightbox-close', box);
    var prev = $('.lightbox-prev', box);
    var next = $('.lightbox-next', box);
    var trigger = null;
    var lent = null;      // the figure the page has lent to the dialog
    var standIn = null;   // what keeps its place in the page meanwhile

    function triggers() { return $$('[data-zoom]:not([data-zoom-compare])'); }

    function settle(fig) {
      // after the move the figure has a new width; the seam follows it
      requestAnimationFrame(function () {
        if (fig && typeof fig.remeasure === 'function') fig.remeasure();
      });
    }

    // Give the figure back exactly where it was, at the split the user left.
    function giveBack() {
      if (lent && standIn && standIn.parentNode) {
        lent.classList.remove('is-zoomed');
        standIn.parentNode.replaceChild(lent, standIn);
        settle(lent);
      }
      lent = null;
      standIn = null;
    }

    function borrow(fig) {
      var rect = fig.getBoundingClientRect();
      standIn = el('div');
      standIn.style.height = rect.height + 'px';
      standIn.setAttribute('aria-hidden', 'true');
      fig.parentNode.replaceChild(standIn, fig);
      fig.classList.add('is-zoomed');
      frame.insertBefore(fig, frame.firstChild);
      lent = fig;
    }

    function show(node) {
      if (!node) return;
      var d = node.dataset;
      var pair = 'zoomCompare' in d ? node.closest('figure.compare') : null;
      giveBack();
      trigger = node;

      if (pair) {
        img.hidden = true;
        img.removeAttribute('src');
        borrow(pair);
      } else {
        img.hidden = false;
        // The box is the size of the picture before the picture lands, so
        // the dialog opens at its final size and nothing jumps.
        var w = Number(d.zoomW) || 16;
        var h = Number(d.zoomH) || 9;
        img.width = w;
        img.height = h;
        img.style.aspectRatio = w + ' / ' + h;
        img.style.width = 'min(calc(94vw - 2px), ' + (72 * w / h).toFixed(2) + 'vh)';
        img.alt = d.zoomAlt || '';
        img.src = d.zoomSrc;
      }
      if (title) {
        title.textContent = d.zoomTitle || '';
        title.hidden = !d.zoomTitle;
      }
      cap.textContent = d.zoomCap || d.zoomAlt || '';

      // Arrows move the seam of an enlarged pair; they walk the pictures
      // everywhere else, so a pair shows no next and previous.
      var many = !pair && triggers().length > 1;
      if (prev) prev.hidden = !many;
      if (next) next.hidden = !many;
    }

    function step(dir) {
      if (lent) return;
      var all = triggers();
      var i = all.indexOf(trigger);
      if (i < 0 || all.length < 2) return;
      show(all[(i + dir + all.length) % all.length]);
    }

    close.addEventListener('click', function () { box.close(); });
    if (prev) prev.addEventListener('click', function () { step(-1); });
    if (next) next.addEventListener('click', function () { step(1); });

    // A click on the dialog itself, not on its content, is the backdrop.
    box.addEventListener('click', function (e) { if (e.target === box) box.close(); });
    box.addEventListener('keydown', function (e) {
      // a focused slider owns its arrows
      if (lent || e.target.tagName === 'INPUT') return;
      if (e.key === 'ArrowLeft') { step(-1); e.preventDefault(); }
      else if (e.key === 'ArrowRight') { step(1); e.preventDefault(); }
    });
    // Esc closes a modal dialog by itself; every way out ends up here.
    box.addEventListener('close', function () {
      giveBack();
      if (trigger && document.contains(trigger)) trigger.focus();
    });

    return function (node) {
      show(node);
      if (!box.open) box.showModal();
      if (lent) {
        settle(lent);
        var range = $('input[type="range"]', lent);
        if (range) range.focus();
      }
    };
  }

  /* ── gallery ── */

  function galleryItem(shot, open) {
    var button = el('button');
    button.type = 'button';
    var img = el('img');
    img.loading = 'lazy';
    img.width = 1920;
    img.height = 1080;
    img.alt = shot.caption;
    // A picture that was never taken leaves no broken tile behind.
    img.addEventListener('error', function () { button.remove(); });
    img.src = shot.src;
    button.appendChild(img);
    button.appendChild(el('figcaption', '', shot.caption));
    describe(button, {
      src: shot.src, alt: shot.caption, caption: shot.caption,
      title: shot.title || '', width: 1920, height: 1080
    });
    button.addEventListener('click', function () { if (open) open(button); });
    return button;
  }

  /* gallery.json: a list (or {"shots": [...]}) of slugs, or of objects with
     "slug" or "file", and "caption". */
  function readShots(data) {
    var list = Array.isArray(data) ? data : (data && data.shots) || [];
    return list.map(function (item) {
      if (typeof item === 'string') item = { slug: item };
      var file = item && (item.file || (item.slug && item.slug + '.webp'));
      if (!file) return null;
      return {
        src: BASE + 'shots/' + String(file).replace(/^shots\//, ''),
        caption: item.caption || '',
        title: item.title || ''
      };
    }).filter(Boolean);
  }

  function initGallery(open) {
    var gallery = $('div.gallery[data-gallery]');
    if (!gallery) return;
    var fallback = SHOTS.map(function (s) {
      var pt = PT && SHOTS_PT[SHOTS.indexOf(s)];
      return {
        src: BASE + 'shots/' + s[0] + '.webp',
        title: pt ? pt[0] : s[1],
        caption: pt ? pt[1] : s[2]
      };
    });

    function fill(shots) {
      var frag = document.createDocumentFragment();
      shots.forEach(function (s) { frag.appendChild(galleryItem(s, open)); });
      gallery.textContent = '';
      gallery.appendChild(frag);
    }

    getJSON(BASE + 'shots/gallery.json').then(function (data) {
      var shots = readShots(data);
      fill(shots.length ? shots : fallback);
    }, function () {
      fill(fallback);
    });
  }

  /* ── releases ── */

  function getJSON(url) {
    if (!window.fetch) return Promise.reject(new Error('no fetch'));
    var ctl = window.AbortController ? new AbortController() : null;
    var timer = ctl && setTimeout(function () { ctl.abort(); }, 8000);
    return fetch(url, ctl ? { signal: ctl.signal } : {}).then(function (res) {
      if (!res.ok) throw new Error('HTTP ' + res.status);
      return res.json();
    }).finally(function () { if (timer) clearTimeout(timer); });
  }

  function formatDate(iso) {
    var d = new Date(iso);
    if (!iso || isNaN(d.getTime())) return '';
    return d.toLocaleDateString(DATE_LOCALE,
      { day: 'numeric', month: 'short', year: 'numeric', timeZone: 'UTC' });
  }

  function setText(sel, text) {
    if (!text) return;
    $$(sel).forEach(function (node) { node.textContent = text; });
  }

  function applyLatest(rel) {
    if (!rel || !rel.tag_name) return;
    var assets = rel.assets || [];
    var asset = assets.filter(function (a) { return /setup.*\.exe$/i.test(a.name); })[0] ||
                assets.filter(function (a) { return /\.exe$/i.test(a.name); })[0];
    var url = (asset && asset.browser_download_url) || rel.html_url;

    setText('[data-release-name]', rel.name || rel.tag_name);
    setText('[data-release-date]', formatDate(rel.published_at));
    if (asset) setText('[data-asset-name]', asset.name);
    if (url && url.indexOf('https://github.com/') === 0) {
      $$('[data-release-url]').forEach(function (a) { a.href = url; });
    }
  }

  // Release bodies are Markdown from the API: built as text nodes, never HTML.
  function inline(parent, text) {
    var re = /`([^`]+)`|\*\*([^*]+)\*\*|\[([^\]]+)\]\(([^)\s]+)\)/g;
    var last = 0, m;
    while ((m = re.exec(text))) {
      parent.appendChild(document.createTextNode(text.slice(last, m.index)));
      if (m[1]) parent.appendChild(el('code', '', m[1]));
      else if (m[2]) parent.appendChild(el('strong', '', m[2]));
      else if (/^https:\/\//.test(m[4])) {
        var a = el('a', '', m[3]);
        a.href = m[4];
        parent.appendChild(a);
      } else parent.appendChild(document.createTextNode(m[3]));
      last = re.lastIndex;
    }
    parent.appendChild(document.createTextNode(text.slice(last)));
  }

  function renderBody(root, markdown) {
    var list = null, block = null, text = '';

    function flush() {
      if (block) inline(block, text);
      block = null;
      text = '';
    }
    String(markdown || '').replace(/<!--[\s\S]*?-->/g, '').split(/\r?\n/).forEach(function (line) {
      var m;
      if (!line.trim()) {
        flush();
        list = null;
      } else if ((m = line.match(/^\s*#{1,6}\s+(.*)$/))) {
        flush();
        list = null;
        inline(root.appendChild(el('h4')), m[1]);
      } else if ((m = line.match(/^\s*[-*+]\s+(.*)$/))) {
        flush();
        if (!list) list = root.appendChild(el('ul'));
        block = list.appendChild(el('li'));
        text = m[1];
      } else if (block) {
        text += ' ' + line.trim();
      } else {
        list = null;
        block = root.appendChild(el('p'));
        text = line.trim();
      }
    });
    flush();
  }

  function renderReleases(box, releases) {
    var frag = document.createDocumentFragment();
    releases.forEach(function (rel, i) {
      var row = el('article', 'release');
      var head = el('div');
      var tag = el('div', 'release-tag', rel.tag_name);
      if (i === 0) tag.appendChild(el('span', 'newest', WORDS.newest));
      head.appendChild(tag);
      head.appendChild(el('span', 'release-when', formatDate(rel.published_at)));
      var body = el('div', 'release-body');
      renderBody(body, rel.body);
      row.appendChild(head);
      row.appendChild(body);
      frag.appendChild(row);
    });
    box.textContent = '';
    box.appendChild(frag);
  }

  // No list to show: swap the "Reading..." line for something that stays true.
  function releasesFallback(box) {
    var p = el('p', 'muted', WORDS.notesOn);
    var a = el('a', '', 'GitHub');
    a.href = REPO + '/releases';
    p.appendChild(a);
    p.appendChild(document.createTextNode(WORDS.notesEnd));
    box.textContent = '';
    box.appendChild(p);
  }

  function initReleases() {
    getJSON(API + '/latest').then(applyLatest).catch(function () {
      /* keep what the HTML says */
    });

    var box = $('div.releases[data-releases]');
    if (!box) return;
    getJSON(API + '?per_page=' + MAX_RELEASES).then(function (list) {
      var shown = (Array.isArray(list) ? list : []).filter(function (r) {
        return !r.draft && !r.prerelease;
      });
      if (!shown.length) throw new Error('no releases');
      renderReleases(box, shown);
    }).catch(function () {
      releasesFallback(box);
    });
  }

  var open = initLightbox();
  initBar();
  initHero();
  initFigures(open);
  initCompare(open);
  initGallery(open);
  initReleases();
}());
