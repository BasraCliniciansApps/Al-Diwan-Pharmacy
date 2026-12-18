/* Diwan desktop: minimal browser-environment shim for running the web logic files unchanged inside QuickJS (calculations only). */
(function (g) {
  function mk() { var f = function () { return p; }; var p = new Proxy(f, { get: function (t, k) { return k === Symbol.toPrimitive ? function () { return ''; } : k === 'then' ? undefined : k === 'length' ? 0 : p; }, apply: function () { return p; }, construct: function () { return p; }, set: function () { return true; } }); return p; }
  g.window = g; g.self = g;
  if (!g.console) g.console = { log() {}, warn() {}, error() {}, info() {}, debug() {} };
  var store = {};
  g.localStorage = { getItem: function (k) { return k in store ? store[k] : null; }, setItem: function (k, v) { store[k] = String(v); }, removeItem: function (k) { delete store[k]; }, key: function (i) { return Object.keys(store)[i]; }, get length() { return Object.keys(store).length; } };
  g.setTimeout = function () { return 0; }; g.clearTimeout = function () {}; g.setInterval = function () { return 0; }; g.clearInterval = function () {};
  ['addEventListener', 'removeEventListener', 'dispatchEvent', 'matchMedia', 'requestAnimationFrame', 'getComputedStyle', 'open', 'scrollTo', 'postMessage', 'fetch'].forEach(function (k) { g[k] = mk(); });
  g.document = mk(); g.navigator = mk(); g.location = mk();
})(globalThis);

/* QuickJS على ويندوز يعتبر الوقت المحلي هو UTC، فيخرج «اليوم» خاطئاً قبل 3 فجراً بتوقيت العراق. __tz(دقائق) يصحح Date
   من إزاحة الجهاز التي يمررها Dart؛ لا يفعل شيئاً إن كان المحرك صحيحاً أصلاً. */
function __tz(off) {
  var N = Date, P = N.prototype, ms = off * 60000;
  if (-new N(2026, 0, 15, 12).getTimezoneOffset() === off) return false;
  var LOCAL = /^\d{4}-\d\d-\d\d[T ]\d\d:\d\d(:\d\d(\.\d+)?)?$/;
  ['FullYear', 'Month', 'Date', 'Day', 'Hours', 'Minutes', 'Seconds', 'Milliseconds'].forEach(function (k) {
    P['get' + k] = function () { return new N(this.getTime() + ms)['getUTC' + k](); };
    if (k !== 'Day') P['set' + k] = function () { var t = new N(this.getTime() + ms); t['setUTC' + k].apply(t, arguments); return this.setTime(t.getTime() - ms); };
  });
  P.getTimezoneOffset = function () { return -off; };
  var parse = function (s) { return LOCAL.test(s) ? N.parse(s.replace(' ', 'T') + 'Z') - ms : N.parse(s); };
  var D = function (a, b, c, d, e, f, g) {
    if (!(this instanceof D)) return new N().toString();
    var n = arguments.length;
    if (n === 0) return new N();
    if (n === 1) return typeof a === 'string' ? new N(parse(a)) : new N(a);
    return new N(N.UTC(a, b, n > 2 ? c : 1, d || 0, e || 0, f || 0, g || 0) - ms);
  };
  D.prototype = P; D.now = N.now; D.UTC = N.UTC; D.parse = parse; Date = D;
  return true;
}
