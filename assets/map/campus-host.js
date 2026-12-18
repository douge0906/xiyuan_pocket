// 宿主负责就绪检查、边距和教学楼深链。通过页面已有搜索入口选择精确楼名，
// 不依赖模块内部的压缩变量名，不修改原页面、定位或导航算法。
window.mountCampusMap = function (target) {
  const search = document.getElementById('search');
  const results = document.getElementById('results');
  if (!document.querySelector('#stage canvas') || !search || !search.oninput ||
      !results || !document.getElementById('planWalk')?.onclick) return false;
  // 与原页面相同的移动断点，仅缩短内边距，仍优先保留系统安全区。
  if (!document.getElementById('campus-insets')) {
    const style = document.createElement('style');
    style.id = 'campus-insets';
    style.textContent = (
      '@media (max-width:760px),(pointer:coarse) and (max-height:550px){' +
        'body{--top:max(7px,env(safe-area-inset-top));--safe:max(5px,env(safe-area-inset-bottom))}' +
      '}'
    );
    document.head.append(style);
  }
  const building = (target || '').replace(/\d{3,4}$/, '');
  if (!building) return true;
  search.value = building;
  search.dispatchEvent(new Event('input', {bubbles: true}));
  const match = Array.from(results.querySelectorAll('button'))
    .find(button => button.firstChild?.textContent?.trim() === building);
  if (match) match.click();
  return true;
};
