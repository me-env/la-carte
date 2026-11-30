// web-render.swift: the WebKit half of scripts/web-render.sh (read its header for usage). The script compiles it into
// build/web-render/ when this file is newer and feeds it a job list:
//
//   web-render JOBS.tsv [--jobs N] [--timeout SECS] [--local-storage K=V]... [--crop-id ID]... [--env-key K]...
//   JOBS.tsv, one case per line, tab-separated: url width light|dark reduce(0|1) viewport(0|1) out.png root head state
//             source details_open(0|1) viewport_height(0 = by width) path
//
// One process renders every case, N at a time (default 4). Per case: a fresh WKWebView with a non-persistent data
// store (no HTTP cache, cookies or storage from an earlier case), the request ignores local cache, the view's
// appearance sets prefers-color-scheme. It waits for load, document.fonts.ready, every rendered <img> decoded, every
// rendered <video> paused on its poster with data (readyState >= 2), CSS animations finished, then two animation
// frames; then it grows the view to the document height (unless viewport) and captures the whole page into a bitmap of
// exactly 2x CSS px (tiles of 2048 CSS px; whatever the screen's scale). Writes <out>.png and <out stem>.boxes.json.
// --local-storage: set on the page's origin by a user script at document start (before any page script). Every case
// records CSP violations and console errors (console.error, script/resource errors, unhandled rejections) from document
// start. --crop-id: also writes <out dir>/crop/<out stem>--<ID>.png, the element's border box cut from the capture.
// stdout: one line per case, then OVERFLOW / BROKEN / CSP / CONSOLE / ERROR lines. Exit 0 clean, 1 overflow, broken
// image, CSP violation or console error (all PNGs still written), 2 a case failed (timeout, HTTP error, snapshot,
// missing or empty crop element). details_open: every <details> is opened by a
// user script at document end (render-only, before settling); a page without <details> is skipped (no PNG, no failure).
import AppKit
import ImageIO
import UniformTypeIdentifiers
import WebKit

struct Job {
  let url: URL
  let width: Int
  let height: Int  // viewport height, 0 = by width
  let dark: Bool
  let reduce: Bool
  let viewport: Bool
  let detailsOpen: Bool
  let out: String
  let meta: [String: String]
}

struct Fail: Error { let msg: String }

// Phone widths get a phone-shaped viewport (390 -> 844, 320 -> 693), wider ones 800. Only `--viewport` captures and
// vh units see it: a full-page capture grows the view to the document height.
func viewportHeight(_ w: Int) -> CGFloat { w < 600 ? (CGFloat(w) * 844 / 390).rounded() : 800 }

// Run-wide options (the same for every case).
var localStorage: [String: String] = [:]
var cropIds: [String] = []
var envKeys: [String] = []

// --local-storage: set before any page script runs (file:// may refuse localStorage: ignored).
func localStorageScript() -> String {
  let kv = String(data: try! JSONSerialization.data(withJSONObject: localStorage), encoding: .utf8)!
  return "try { for (const [k, v] of Object.entries(\(kv))) localStorage.setItem(k, v); } catch (e) {}"
}

// Every case: record CSP violations and console errors from document start (page world, main frame).
let issuesScript = #"""
(() => {
  const csp = [], con = [];
  Object.defineProperty(window, '__wrIssues', {value: {csp, con}});
  const cut = s => { s = String(s); return s.length > 300 ? s.slice(0, 300) + '...' : s; };
  const str = a => { if (a instanceof Error) return a.name + ': ' + a.message; if (typeof a === 'string') return a;
    try { return JSON.stringify(a); } catch (e) { return String(a); } };
  document.addEventListener('securitypolicyviolation', e => csp.push({directive: e.violatedDirective,
    effective_directive: e.effectiveDirective, blocked_uri: e.blockedURI,
    source: e.sourceFile ? e.sourceFile + ':' + e.lineNumber : '', sample: cut(e.sample || ''),
    disposition: e.disposition}), true);
  const ce = console.error;
  console.error = function (...a) { con.push({kind: 'console.error', message: cut(a.map(str).join(' '))}); return ce.apply(this, a); };
  window.addEventListener('error', e => {
    const t = e.target;
    if (t && t !== window && t.localName) {
      if (['script', 'link', 'img', 'video', 'source'].includes(t.localName))
        con.push({kind: 'resource', tag: t.localName, url: t.currentSrc || t.src || t.href || ''});
      return;
    }
    con.push({kind: 'error', message: cut(e.message), source: e.filename ? e.filename + ':' + e.lineno : ''});
  }, true);
  window.addEventListener('unhandledrejection', e => con.push({kind: 'unhandledrejection', message: cut(str(e.reason))}));
})();
"""#

// Reduce Motion: WebKit has no switch for it, so rewrite the media feature. (prefers-reduced-motion: reduce) and the
// bare (prefers-reduced-motion) become always true, (... : no-preference) always false; in matchMedia (at document
// start) and in every CSSMediaRule, nested @media / @supports included (after load, see settleJS).
let reduceRewrite = #"""
const __wrT = '(min-width: 0px)', __wrF = '(min-width: 1000000px)';
const __wrFix = q => q.replace(/\(\s*prefers-reduced-motion\s*:\s*reduce\s*\)/gi, __wrT)
  .replace(/\(\s*prefers-reduced-motion\s*:\s*no-preference\s*\)/gi, __wrF)
  .replace(/\(\s*prefers-reduced-motion\s*\)/gi, __wrT);
"""#
let reduceShim = reduceRewrite + #"""
(() => { const mm = window.matchMedia.bind(window); window.matchMedia = q => mm(__wrFix(String(q))); })();
"""#

// --details-open: open every <details> (render-only: the page and what the server sends are unchanged).
let detailsOpenScript = "for (const d of document.querySelectorAll('details')) d.open = true;"

// Function body for callAsyncJavaScript; args: reduce (bool), budget (ms). Returns {height} or {timeout: what}.
let settleJS = reduceRewrite + #"""
const deadline = performance.now() + budget;
const within = (p, what) => Promise.race([p.then(() => null),
  new Promise(r => setTimeout(() => r(what()), Math.max(0, deadline - performance.now())))]);
if (reduce) {
  const fix = rules => { for (const r of rules) {
    if (r.media) { const m = r.media.mediaText, n = __wrFix(m); if (n !== m) r.media.mediaText = n; }
    if (r.cssRules) fix(r.cssRules);
  } };
  for (const sh of document.styleSheets) { try { fix(sh.cssRules); } catch (e) {} }
}
const rendered = el => el.getClientRects().length > 0;
let t = await within(document.fonts.ready, () => 'fonts');
if (t) return {timeout: t};
const imgs = [...document.images].filter(rendered);
for (const i of imgs) i.loading = 'eager';
t = await within(Promise.all(imgs.map(i => i.decode().catch(() => {}))),
  () => 'images: ' + imgs.filter(i => !i.complete).map(i => i.currentSrc || i.src).join(', '));
if (t) return {timeout: t};
// Videos: no autoplay, reloaded paused at 0, so the poster shows (deterministic); wait for its data and poster.
const vids = [...document.querySelectorAll('video')].filter(rendered);
const ready = v => new Promise(res => { const ok = () => v.readyState >= 2 && !v.seeking;
  if (ok()) return res(); const tick = () => ok() ? res() : setTimeout(tick, 20); tick(); });
for (const v of vids) {
  if (!v.__wr) { v.__wr = true; v.removeAttribute('autoplay'); v.autoplay = false; v.preload = 'auto'; v.pause(); v.load(); }
}
t = await within(Promise.all(vids.map(v => Promise.all([ready(v),
    v.poster ? Object.assign(new Image(), {src: v.poster}).decode().catch(() => {}) : null]))),
  () => 'videos: ' + vids.filter(v => v.readyState < 2).map(v => `${v.currentSrc || v.src} (readyState ${v.readyState})`).join(', '));
if (t) return {timeout: t};
for (const a of document.getAnimations()) { try { a.finish(); } catch (e) { a.pause(); a.currentTime = 0; } }
t = await within(new Promise(r => requestAnimationFrame(() => requestAnimationFrame(r))), () => 'animation frames');
if (t) return {timeout: t};
return {height: document.documentElement.scrollHeight};
"""#

// Function body; args: ids. Returns {id: [x, y, w, h] in CSS px of the document} (missing ids left out).
let cropJS = #"""
const out = {};
for (const id of ids) {
  const el = document.getElementById(id); if (!el) continue;
  const r = el.getBoundingClientRect(); out[id] = [r.left + scrollX, r.top + scrollY, r.width, r.height];
}
return out;
"""#

// Function body; args: meta (object). Returns the boxes.json text.
let collectJS = #"""
const cv = new OffscreenCanvas(1, 1);  // (createElement makes no canvas in an SVG document)
const cx = cv.getContext('2d', {willReadFrequently: true});
const rgba = s => { cx.clearRect(0, 0, 1, 1); cx.fillStyle = 'rgba(0,0,0,0)'; cx.fillStyle = s; cx.fillRect(0, 0, 1, 1);
  const d = cx.getImageData(0, 0, 1, 1).data; return [d[0], d[1], d[2], +(d[3] / 255).toFixed(3)]; };
const over = (top, bot) => { const a = top[3]; return [0, 1, 2].map(k => Math.round(top[k] * a + bot[k] * (1 - a))).concat([1]); };
// (WebKit gives the content of a closed <details> boxes although it isn't painted: left out.)
const rendered = el => el.getClientRects().length > 0 && !el.closest('details:not([open]) > :not(summary)');
const SKIP = new Set(['source', 'track', 'script', 'style', 'template', 'title', 'desc', 'defs']);
const kids = p => [...p.children].filter(c => !SKIP.has(c.localName) && rendered(c));
const name = el => el.localName + (el.id ? '#' + el.id : '') +
  (typeof el.className === 'string' && el.className.trim() ? '.' + el.className.trim().split(/\s+/).join('.') : '');
const path = el => { const parts = []; for (let e = el; e && e !== document.body && e !== document.documentElement && parts.length < 4; e = e.parentElement) parts.unshift(name(e)); return parts.join(' > '); };
// The slot: the element, or the wrapper it alone fills (picture, a, figure...): siblings are compared slot to slot.
const slotOf = el => { let s = el; while (s.parentElement && s.parentElement !== document.body && kids(s.parentElement).length === 1) s = s.parentElement; return s; };
const ids = new Map(); const idOf = el => { if (!el) return null; if (!ids.has(el)) ids.set(el, ids.size); return ids.get(el); };
const r1 = v => Math.round(v * 10) / 10;
const box = r => ({x: r1(r.left + scrollX), y: r1(r.top + scrollY), w: r1(r.width), h: r1(r.height)});
function effBg(el) {
  const layers = []; let image = false;
  for (let e = el; e; e = e.parentElement) {
    const cs = getComputedStyle(e);
    if (cs.backgroundImage !== 'none') image = true;
    const c = rgba(cs.backgroundColor);
    if (c[3] > 0) { layers.push(c); if (c[3] >= 1) break; }
  }
  const opaque = layers.length > 0 && layers[layers.length - 1][3] >= 1;
  let bg = opaque ? layers.pop() : [255, 255, 255, 1];
  while (layers.length) bg = over(layers.pop(), bg);
  return {bg, opaque, image};
}
function lineStats(el, fs) {
  const w = document.createTreeWalker(el, NodeFilter.SHOW_TEXT), r = document.createRange();
  let n = 0, cur = null, count = 0, max = 0, seen = 0, node;
  while ((node = w.nextNode()) && seen < 6000) {
    const t = node.data;
    for (let i = 0; i < t.length && seen < 6000; i++, seen++) {
      r.setStart(node, i); r.setEnd(node, i + 1);
      const rs = r.getClientRects(); if (!rs.length || rs[0].width === 0) continue;
      const top = rs[0].top;
      if (cur === null || Math.abs(top - cur) > fs * 0.6) { if (cur !== null) max = Math.max(max, count); n++; cur = top; count = 0; }
      count++;
    }
  }
  return {lines: n, max_chars: Math.max(max, count)};
}
const TAGS = 'img,picture,video,svg,figure,section,header,footer,nav,h1,h2,h3,p,li,a,button,pre,code,details,summary';
const TEXT = new Set(['h1', 'h2', 'h3', 'p', 'li', 'a', 'button', 'pre', 'code', 'summary']);
const elements = [];
for (const el of document.querySelectorAll(TAGS)) {
  if (el.localName === 'svg' && el.parentElement && el.parentElement.closest('svg')) continue;
  if (!rendered(el)) continue;
  const cs = getComputedStyle(el), r = el.getBoundingClientRect(), slot = slotOf(el), sp = slot.parentElement;
  const e = {i: idOf(el), tag: el.localName, id: el.id || '', cls: typeof el.className === 'string' ? el.className.trim() : '',
    path: path(el), parent: el.parentElement ? idOf(el.parentElement) : null, parent_path: path(el.parentElement),
    slot_parent: sp ? idOf(sp) : null, slot_index: sp ? kids(sp).indexOf(slot) : 0, rect: box(r)};
  if (el.localName === 'img' || el.localName === 'video') {
    const bl = parseFloat(cs.borderLeftWidth) + parseFloat(cs.paddingLeft), br = parseFloat(cs.borderRightWidth) + parseFloat(cs.paddingRight);
    const bt = parseFloat(cs.borderTopWidth) + parseFloat(cs.paddingTop), bb = parseFloat(cs.borderBottomWidth) + parseFloat(cs.paddingBottom);
    e.content = {x: r1(r.left + scrollX + bl), y: r1(r.top + scrollY + bt), w: r1(r.width - bl - br), h: r1(r.height - bt - bb)};
    e.natural = el.localName === 'img' ? [el.naturalWidth, el.naturalHeight] : [el.videoWidth, el.videoHeight];
    e.current_src = el.currentSrc || el.src || '';
    e.object_fit = cs.objectFit;
    e.radius = Math.max(...['TopLeft', 'TopRight', 'BottomLeft', 'BottomRight'].map(k => parseFloat(cs['border' + k + 'Radius']) || 0));
    e.in_picture = el.parentElement && el.parentElement.localName === 'picture';
    e.alt = el.getAttribute('alt') || el.getAttribute('aria-label') || '';
    if (el.localName === 'video') e.poster = el.poster || '';
  }
  if (TEXT.has(el.localName)) {
    const own = [...el.childNodes].some(c => c.nodeType === 3 && c.data.trim());
    const fs = parseFloat(cs.fontSize), b = effBg(el);
    Object.assign(e, {color: rgba(cs.color), bg: b.bg, bg_opaque: b.opaque, bg_image: b.image, font_size: fs,
      font_weight: parseInt(cs.fontWeight) || 400, own_text: own, text: el.textContent.trim().replace(/\s+/g, ' ').slice(0, 60)});
    if (own) Object.assign(e, lineStats(el, fs));
  }
  // Content wider than its box (scrolls sideways); an inline <code> has no box of its own (clientWidth 0): false.
  if (el.localName === 'pre' || el.localName === 'code') e.overflow_x = cs.display !== 'inline' && el.scrollWidth > el.clientWidth;
  elements.push(e);
}
// Overflow: past the right or left edge of the layout viewport, not clipped by an ancestor (overflow != visible);
// only the outermost offender of a subtree is listed.
const de = document.documentElement, cw = de.clientWidth, off = [], offSet = new Set();
// (a bare SVG document has no body)
for (const el of (document.body || de).querySelectorAll('*')) {
  if (SKIP.has(el.localName) || !rendered(el)) continue;
  const r = el.getBoundingClientRect();
  if (r.width <= 1 || r.height <= 1 || (r.right <= cw + 0.5 && r.left >= -0.5)) continue;
  let clipped = false, inOff = false;
  for (let p = el.parentElement; p && p !== document.body && p !== de; p = p.parentElement) {
    if (offSet.has(p)) { inOff = true; break; }
    const ps = getComputedStyle(p); if (ps.overflowX !== 'visible' || ps.clipPath !== 'none') { clipped = true; break; }
  }
  if (clipped) continue;
  offSet.add(el);
  if (!inOff) off.push({path: path(el), left: r1(r.left), right: r1(r.right), past: r1(Math.max(r.right - cw, -r.left))});
}
const issues = window.__wrIssues || {csp: [], con: []};
const brokenUrls = new Set([...document.images].filter(i => rendered(i) && i.complete && i.naturalWidth === 0).map(i => i.currentSrc || i.src)
  .concat([...document.querySelectorAll('video')].filter(v => rendered(v) && v.error).map(v => v.currentSrc || v.src)));
const consoleErrors = issues.con.filter(c => !(c.kind === 'resource' && (c.tag === 'img' || c.tag === 'video') && brokenUrls.has(c.url)));
const broken = [...document.images].filter(i => rendered(i) && i.complete && i.naturalWidth === 0)
  .map(i => ({tag: 'img', path: path(i), src: i.currentSrc || i.getAttribute('src') || ''}))
  .concat([...document.querySelectorAll('video')].filter(v => rendered(v) && v.error)
  .map(v => ({tag: 'video', path: path(v), src: v.currentSrc || v.src, error: v.error.code})));
return JSON.stringify(Object.assign({}, meta, {
  url: location.href, css_width: innerWidth, css_height: de.scrollHeight,
  scroll_width: de.scrollWidth, client_width: cw,
  overflow: off, broken, csp_violations: issues.csp, console_errors: consoleErrors, elements}), null, 1);
"""#

// WebKit treats a page in an occluded window (display asleep, screen locked, window covered) as hidden: no animation
// frames, so nothing settles. WKWebView's SPI `_setWindowOcclusionDetectionEnabled:` (macOS, WebKit's own tests use it)
// turns that off; without it (a future WebKit), renders work only while the window is unoccluded.
func ignoreOcclusion(_ web: WKWebView) {
  let sel = NSSelectorFromString("_setWindowOcclusionDetectionEnabled:")
  guard web.responds(to: sel) else { return }
  typealias Setter = @convention(c) (AnyObject, Selector, Bool) -> Void
  unsafeBitCast(web.method(for: sel), to: Setter.self)(web, sel, false)
}

final class Flag: @unchecked Sendable { var done = false }

@MainActor final class Slot: NSObject, WKNavigationDelegate {
  let win = NSWindow(contentRect: NSRect(x: 0, y: 0, width: 400, height: 800), styleMask: [.borderless],
                     backing: .buffered, defer: false)
  var web: WKWebView?
  var nav: CheckedContinuation<Void, Error>?
  var status = 0
  var stage = ""

  override init() {
    super.init()
    // A window that is never ordered in counts as hidden: WebKit then runs no animation frames, lazy loading or
    // video. Order it in, fully transparent and click-through (nothing shows on screen, no focus taken); occlusion
    // detection is switched off per view (see ignoreOcclusion) so it renders while the display sleeps or is locked.
    win.alphaValue = 0
    win.ignoresMouseEvents = true
    win.orderFrontRegardless()
  }

  func webView(_ w: WKWebView, decidePolicyFor r: WKNavigationResponse,
               decisionHandler: @escaping @MainActor (WKNavigationResponsePolicy) -> Void) {
    if r.isForMainFrame, let h = r.response as? HTTPURLResponse { status = h.statusCode }
    decisionHandler(.allow)
  }
  func webView(_ w: WKWebView, didFinish _: WKNavigation!) { nav?.resume(); nav = nil }
  func webView(_ w: WKWebView, didFail _: WKNavigation!, withError e: Error) { nav?.resume(throwing: e); nav = nil }
  func webView(_ w: WKWebView, didFailProvisionalNavigation _: WKNavigation!, withError e: Error) {
    nav?.resume(throwing: e); nav = nil
  }

  func teardown() {
    web?.navigationDelegate = nil
    web?.stopLoading()
    win.contentView = nil
    web = nil
  }

  func js(_ body: String, _ args: [String: Any]) async throws -> Any? {
    guard let web else { throw Fail(msg: "view gone") }
    return try await web.callAsyncJavaScript(body, arguments: args, in: nil, contentWorld: .page)
  }

  func settle(_ job: Job, until deadline: Date) async throws -> CGFloat {
    let budget = max(0, deadline.timeIntervalSinceNow) * 1000
    let r = try await js(settleJS, ["reduce": job.reduce, "budget": budget]) as? [String: Any]
    if let t = r?["timeout"] as? String { throw Fail(msg: "timeout, still waiting for \(t)") }
    guard let h = (r?["height"] as? NSNumber)?.doubleValue else { throw Fail(msg: "no document height") }
    return CGFloat(h)
  }

  // nil: skipped (--details-open on a page without <details>).
  func render(_ job: Job, deadline: Date) async throws -> [String]? {
    stage = "page load"
    let cfg = WKWebViewConfiguration()
    cfg.websiteDataStore = .nonPersistent()
    cfg.mediaTypesRequiringUserActionForPlayback = []
    cfg.userContentController.addUserScript(
      WKUserScript(source: issuesScript, injectionTime: .atDocumentStart, forMainFrameOnly: true))
    if !localStorage.isEmpty {
      cfg.userContentController.addUserScript(
        WKUserScript(source: localStorageScript(), injectionTime: .atDocumentStart, forMainFrameOnly: true))
    }
    if job.reduce {
      cfg.userContentController.addUserScript(
        WKUserScript(source: reduceShim, injectionTime: .atDocumentStart, forMainFrameOnly: false))
    }
    if job.detailsOpen {
      cfg.userContentController.addUserScript(
        WKUserScript(source: detailsOpenScript, injectionTime: .atDocumentEnd, forMainFrameOnly: true))
    }
    let w = CGFloat(job.width), vh = job.height > 0 ? CGFloat(job.height) : viewportHeight(job.width)
    let web = WKWebView(frame: NSRect(x: 0, y: 0, width: w, height: vh), configuration: cfg)
    self.web = web
    ignoreOcclusion(web)
    let look = NSAppearance(named: job.dark ? .darkAqua : .aqua)
    win.appearance = look
    web.appearance = look
    win.contentView = web
    win.setContentSize(NSSize(width: w, height: vh))
    web.navigationDelegate = self
    status = 0
    try await withCheckedThrowingContinuation { (c: CheckedContinuation<Void, Error>) in
      nav = c
      if job.url.isFileURL {
        web.loadFileURL(job.url, allowingReadAccessTo: job.url.deletingLastPathComponent())
      } else {
        web.load(URLRequest(url: job.url, cachePolicy: .reloadIgnoringLocalCacheData))
      }
    }
    if status != 0 && !(200..<300).contains(status) { throw Fail(msg: "HTTP \(status)") }
    if job.detailsOpen, (try await js("return document.querySelectorAll('details').length", [:]) as? NSNumber)?.intValue == 0 {
      return nil
    }
    stage = "settle"
    var h = try await settle(job, until: deadline)
    var height = vh
    if !job.viewport {
      for _ in 0..<4 where ceil(h) != height {  // vh units follow the view: grow until the height holds
        height = ceil(h)
        win.setContentSize(NSSize(width: w, height: height))
        h = try await settle(job, until: deadline)
      }
    }
    stage = "boxes"
    var meta: [String: Any] = job.meta
    meta["png"] = (job.out as NSString).lastPathComponent
    meta["scheme"] = job.dark ? "dark" : "light"
    meta["reduce_motion"] = job.reduce
    meta["details_open"] = job.detailsOpen
    meta["viewport_only"] = job.viewport
    meta["viewport_height"] = Int(vh)
    meta["local_storage"] = localStorage
    meta["env_keys"] = envKeys
    guard let boxes = try await js(collectJS, ["meta": meta]) as? String else { throw Fail(msg: "no boxes") }
    let crops = cropIds.isEmpty ? [:] : (try await js(cropJS, ["ids": cropIds]) as? [String: Any]) ?? [:]
    stage = "snapshot"
    let scale = win.backingScaleFactor, W = Int(w) * 2, H = Int(height) * 2
    guard let ctx = CGContext(data: nil, width: W, height: H, bitsPerComponent: 8, bytesPerRow: 0,
                              space: CGColorSpace(name: CGColorSpace.sRGB)!,
                              bitmapInfo: CGImageAlphaInfo.noneSkipLast.rawValue) else { throw Fail(msg: "bitmap") }
    ctx.interpolationQuality = .high
    let tile: CGFloat = 2048
    var y: CGFloat = 0
    while y < height {
      let th = min(tile, height - y)
      let c = WKSnapshotConfiguration()
      c.rect = CGRect(x: 0, y: y, width: w, height: th)
      c.snapshotWidth = NSNumber(value: Double(w * 2 / scale))  // points: x the screen scale = 2x CSS px
      let img = try await web.takeSnapshot(configuration: c)
      var rect = CGRect(origin: .zero, size: img.size)
      guard let cg = img.cgImage(forProposedRect: &rect, context: nil, hints: nil) else { throw Fail(msg: "snapshot") }
      ctx.draw(cg, in: CGRect(x: 0, y: CGFloat(H) - 2 * (y + th), width: CGFloat(W), height: 2 * th))
      y += th
    }
    guard let out = ctx.makeImage(),
          let dest = CGImageDestinationCreateWithURL(URL(fileURLWithPath: job.out) as CFURL, UTType.png.identifier as CFString, 1, nil)
    else { throw Fail(msg: "png") }
    CGImageDestinationAddImage(dest, out, nil)
    guard CGImageDestinationFinalize(dest) else { throw Fail(msg: "writing \(job.out)") }
    let jsonPath = (job.out as NSString).deletingPathExtension + ".boxes.json"
    try boxes.write(toFile: jsonPath, atomically: true, encoding: .utf8)
    try writeCrops(out, crops, job: job, W: W, H: H)
    return problems(boxes, png: (job.out as NSString).lastPathComponent, W: W, H: H)
  }

  // Each --crop-id: the element's border box at 2x, cut from the captured bitmap and clamped to it.
  func writeCrops(_ img: CGImage, _ crops: [String: Any], job: Job, W: Int, H: Int) throws {
    guard !cropIds.isEmpty else { return }
    let dir = ((job.out as NSString).deletingLastPathComponent as NSString).appendingPathComponent("crop")
    try FileManager.default.createDirectory(atPath: dir, withIntermediateDirectories: true)
    let stem = ((job.out as NSString).lastPathComponent as NSString).deletingPathExtension
    var errors: [String] = []
    for id in cropIds {
      guard let r = (crops[id] as? [NSNumber])?.map({ CGFloat($0.doubleValue) }) else { errors.append("no element #\(id)"); continue }
      if r[2] <= 0 || r[3] <= 0 { errors.append("#\(id) has a zero-size box"); continue }
      let rect = CGRect(x: 2 * r[0], y: 2 * r[1], width: 2 * r[2], height: 2 * r[3]).integral
        .intersection(CGRect(x: 0, y: 0, width: W, height: H))
      guard !rect.isNull, rect.width > 0, rect.height > 0, let cut = img.cropping(to: rect) else {
        errors.append("#\(id) is outside the capture"); continue
      }
      let url = URL(fileURLWithPath: (dir as NSString).appendingPathComponent("\(stem)--\(id).png"))
      guard let dest = CGImageDestinationCreateWithURL(url as CFURL, UTType.png.identifier as CFString, 1, nil) else {
        throw Fail(msg: "png")
      }
      CGImageDestinationAddImage(dest, cut, nil)
      guard CGImageDestinationFinalize(dest) else { throw Fail(msg: "writing \(url.path)") }
    }
    if !errors.isEmpty { throw Fail(msg: "crop: " + errors.joined(separator: "; ")) }
  }

  func problems(_ boxes: String, png: String, W: Int, H: Int) -> [String] {
    guard let d = try? JSONSerialization.jsonObject(with: Data(boxes.utf8)) as? [String: Any] else { return [] }
    var lines: [String] = []
    let sw = (d["scroll_width"] as? Int) ?? 0, cw = (d["client_width"] as? Int) ?? 0
    let off = (d["overflow"] as? [[String: Any]]) ?? []
    if sw > cw || !off.isEmpty {
      lines.append("OVERFLOW \(png): scrollWidth \(sw) vs clientWidth \(cw)")
      for o in off {
        lines.append("  \(o["path"] ?? "") left \(o["left"] ?? "") right \(o["right"] ?? "") (\(o["past"] ?? "") px past the edge)")
      }
    }
    for b in (d["broken"] as? [[String: Any]]) ?? [] {
      lines.append("BROKEN \(png): \(b["path"] ?? "") \(b["src"] ?? "")")
    }
    for c in (d["csp_violations"] as? [[String: Any]]) ?? [] {
      let src = (c["source"] as? String).flatMap { $0.isEmpty ? nil : " at \($0)" } ?? ""
      let sample = (c["sample"] as? String).flatMap { $0.isEmpty ? nil : " \"\($0)\"" } ?? ""
      lines.append("CSP \(png): \(c["effective_directive"] ?? "") blocked \(c["blocked_uri"] ?? "")\(src)\(sample) (\(c["disposition"] ?? ""))")
    }
    for c in (d["console_errors"] as? [[String: Any]]) ?? [] {
      let kind = c["kind"] as? String ?? ""
      let what = kind == "resource" ? "<\(c["tag"] ?? "")> failed to load \(c["url"] ?? "")"
        : "\(c["message"] ?? "")" + ((c["source"] as? String).flatMap { $0.isEmpty ? nil : " at \($0)" } ?? "")
      lines.append("CONSOLE \(png): \(kind): \(what)")
    }
    return lines
  }

  // Each case gets `timeout` seconds; a hung load is abandoned (its view torn down) so the next case can run.
  func run(_ job: Job, timeout: Double) async -> Result<[String]?, Fail> {
    let flag = Flag()
    return await withCheckedContinuation { (c: CheckedContinuation<Result<[String]?, Fail>, Never>) in
      let task = Task { @MainActor in
        let r: Result<[String]?, Fail>
        do { r = .success(try await self.render(job, deadline: Date().addingTimeInterval(timeout))) } catch let f as Fail {
          r = .failure(f)
        } catch {
          let ns = error as NSError, js = ns.userInfo["WKJavaScriptExceptionMessage"].map { " \($0)" } ?? ""
          r = .failure(Fail(msg: "\(self.stage): \(ns.localizedDescription)\(js)"))
        }
        if !flag.done { flag.done = true; self.teardown(); c.resume(returning: r) }
      }
      DispatchQueue.main.asyncAfter(deadline: .now() + timeout + 1) {
        MainActor.assumeIsolated {
          if !flag.done {
            flag.done = true
            task.cancel()
            let st = self.stage
            self.teardown()
            c.resume(returning: .failure(Fail(msg: "timeout after \(Int(timeout)) s at \(st)")))
          }
        }
      }
    }
  }
}

@MainActor final class Queue {
  var jobs: [Job] = []
  var next = 0
  var problems = 0
  var failures = 0
  var skipped = 0
}

func parseJobs(_ path: String) -> [Job] {
  guard let text = try? String(contentsOfFile: path, encoding: .utf8) else { fatalError("can't read \(path)") }
  return text.split(separator: "\n").map { line in
    let f = line.split(separator: "\t", omittingEmptySubsequences: false).map(String.init)
    precondition(f.count == 13, "bad job line: \(line)")
    let url = f[0].hasPrefix("/") ? URL(fileURLWithPath: f[0]) : URL(string: f[0])!
    return Job(url: url, width: Int(f[1])!, height: Int(f[11])!, dark: f[2] == "dark", reduce: f[3] == "1", viewport: f[4] == "1",
               detailsOpen: f[10] == "1", out: f[5], meta: ["root": f[6], "head": f[7], "state": f[8], "source": f[9], "path": f[12]])
  }
}

let args = CommandLine.arguments
guard args.count >= 2 else { print("usage: web-render JOBS.tsv [--jobs N] [--timeout SECS] [--local-storage K=V]... [--crop-id ID]... [--env-key K]..."); exit(64) }
func opt(_ name: String, _ def: Double) -> Double {
  if let i = args.firstIndex(of: name), i + 1 < args.count, let v = Double(args[i + 1]) { return v }
  return def
}
func multi(_ name: String) -> [String] {
  args.indices.dropLast().filter { args[$0] == name }.map { args[$0 + 1] }
}
for kv in multi("--local-storage") {
  let k = String(kv.prefix { $0 != "=" }), v = String(kv.dropFirst(k.count + 1))
  localStorage[k] = v
}
cropIds = multi("--crop-id").reduce(into: []) { if !$0.contains($1) { $0.append($1) } }
envKeys = multi("--env-key")
let parallel = max(1, Int(opt("--jobs", 4))), timeout = opt("--timeout", 10)
setvbuf(stdout, nil, _IOLBF, 0)
let app = NSApplication.shared
app.setActivationPolicy(.accessory)
Task { @MainActor in
  let q = Queue()
  q.jobs = parseJobs(args[1])
  let t0 = Date()
  await withTaskGroup(of: Void.self) { g in
    for _ in 0..<min(parallel, q.jobs.count) {
      g.addTask { @MainActor in
        let slot = Slot()
        while q.next < q.jobs.count {
          let job = q.jobs[q.next]
          q.next += 1
          let t = Date()
          let name = (job.out as NSString).lastPathComponent
          switch await slot.run(job, timeout: timeout) {
          case .success(nil):
            q.skipped += 1
            print("  \((name as NSString).deletingPathExtension): no <details>, skipped")
          case .success(let lines?):
            let size = (NSImage(contentsOfFile: job.out)?.representations.first).map { "\($0.pixelsWide)x\($0.pixelsHigh) px" } ?? "?"
            print(String(format: "  %@  %@  %.1fs", name, size, Date().timeIntervalSince(t)))
            q.problems += lines.isEmpty ? 0 : 1
            lines.forEach { print($0) }
          case .failure(let f):
            q.failures += 1
            print("ERROR \(name): \(f.msg)")
          }
        }
      }
    }
  }
  print(String(format: "web-render: %d case(s) in %.1fs, %d with overflow/broken images/CSP/console errors, %d failed%@",
               q.jobs.count, Date().timeIntervalSince(t0), q.problems, q.failures,
               q.skipped > 0 ? ", \(q.skipped) skipped (no <details>)" : ""))
  exit(q.failures > 0 ? 2 : q.problems > 0 ? 1 : 0)
}
app.run()
