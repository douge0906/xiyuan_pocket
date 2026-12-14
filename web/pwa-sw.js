// 首帧后注册。只缓存受控页面实际加载的公开文件，离线重开时才使用副本。
// 发布不兼容的应用外壳时提升版本；只删除本作用域生成的旧缓存。
const scope = new URL(self.registration.scope);
const prefix = 'xiyuan-shell:' + scope.pathname + ':';
const version = prefix + '20261215-1';
const files = new Set([
  '', 'index.html', 'flutter_bootstrap.js', 'flutter.js', 'main.dart.js',
  'manifest.json', 'version.json', 'favicon.png',
  'assets/AssetManifest.bin', 'assets/AssetManifest.bin.json',
  'assets/AssetManifest.json', 'assets/FontManifest.json',
  'assets/fonts/MaterialIcons-Regular.otf', 'assets/assets/images/app_icon.png',
  'assets/packages/cupertino_icons/assets/CupertinoIcons.ttf',
  'assets/shaders/ink_sparkle.frag', 'assets/shaders/stretch_effect.frag',
  'canvaskit/canvaskit.js', 'canvaskit/canvaskit.wasm',
  'canvaskit/chromium/canvaskit.js', 'canvaskit/chromium/canvaskit.wasm'
]);

self.addEventListener('install', event => event.waitUntil(self.skipWaiting()));
self.addEventListener('activate', event => {
  event.waitUntil((async () => {
    try {
      const keys = await caches.keys();
      await Promise.all(keys.filter(k => k.startsWith(prefix) && k !== version)
        .map(k => caches.delete(k)));
    } finally {
      await self.clients.claim();
    }
  })());
});

function isPublic(url) {
  if (url.search || url.hash) return false;
  if (url.origin === 'https://api.wxxydouge.icu') {
    return /^\/static\/fonts\/[a-z0-9_-]+\/v\d+\/[\w.-]+\.woff2$/i.test(url.pathname);
  }
  return url.origin === scope.origin && url.pathname.startsWith(scope.pathname)
    && files.has(url.pathname.slice(scope.pathname.length));
}

self.addEventListener('fetch', event => {
  const request = event.request;
  if (request.method !== 'GET' || request.headers.has('authorization') ||
      request.headers.has('range') || !isPublic(new URL(request.url))) return;

  // 完全保留在线更新、CDN 及浏览器缓存行为。拒绝访问、错误页不回退也不写缓存。
  // 主包脚本由本站跳转到跨域 CDN。匿名 CORS 才能校验返回的状态和路径，
  // CDN 配置异常时仍允许浏览器按原始脚本请求加载。
  const main = new URL(request.url).pathname === scope.pathname + 'main.dart.js';
  const response = main && request.mode === 'no-cors'
    ? fetch(request.url, {mode: 'cors', credentials: 'omit', cache: request.cache})
        .catch(() => fetch(request))
    : fetch(request);
  event.respondWith(response.catch(async error => {
    const copy = await (await caches.open(version)).match(request);
    if (copy) return copy;
    throw error;
  }));
  event.waitUntil(response.then(async result => {
    if (result.status !== 200 || /\b(private|no-store)\b/i.test(result.headers.get('cache-control') || '')) return;
    const url = new URL(result.url);
    if (!isPublic(url) && !(url.origin === 'https://static.wxxydouge.icu' &&
        /^\/static\/h5\/b\d+-[0-9a-f]+\/(main\.dart\.js|canvaskit\/(chromium\/)?canvaskit\.(js|wasm))$/.test(url.pathname))) return;
    const html = (result.headers.get('content-type') || '').includes('text/html');
    if (html !== (request.mode === 'navigate')) return;
    const copy = result.clone();
    await (await caches.open(version)).put(request, copy);
  }).catch(() => {}));
});
