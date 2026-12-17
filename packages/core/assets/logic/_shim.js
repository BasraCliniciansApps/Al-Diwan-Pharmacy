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
