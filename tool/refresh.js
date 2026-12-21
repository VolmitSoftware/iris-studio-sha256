// Included only by tool/preview.py. The preview stays entirely on disk.
(() => {
  if (location.protocol !== 'file:') return;
  const build = 'BUILD_ID';
  let lastAction = Date.now();
  for (const event of ['pointerdown', 'keydown', 'wheel', 'input']) {
    addEventListener(event, () => { lastAction = Date.now(); }, { passive: true });
  }
  function check() {
    const file = document.createElement('script');
    file.src = 'current.js?v=' + Date.now();
    const done = () => {
      file.remove();
      setTimeout(check, 1500);
    };
    file.onerror = done;
    file.onload = () => {
      done();
      if (!window.irisBuild || window.irisBuild === build || Date.now() - lastAction < 2000) return;
      if (document.activeElement?.matches('input,textarea,select,[contenteditable=true]')) return;
      const state = window.irisCheckpoint?.();
      if (!state) return;
      sessionStorage.setItem('iris.reload', state);
      location.reload();
    };
    document.head.appendChild(file);
  }
  addEventListener('load', check, { once: true });
})();
