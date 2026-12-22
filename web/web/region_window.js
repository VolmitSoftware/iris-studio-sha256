// Move the live Jaspr subtree into its own document. The parent retains
// its mount point so dock/close can restore it before reconciliation.
window.irisOpenPane = (name,width,height,closed) => {
  const popup = window.open('about:blank','_blank','popup,width='+width+',height='+height);
  if (!popup) return null;
  const doc = popup.document;
  doc.title = name + ' — Iris Studio';
  const base = doc.createElement('base');
  base.href = document.baseURI;
  doc.head.append(base);
  for (const css of document.querySelectorAll('style,link[rel=stylesheet]')) {
    doc.head.append(css.cloneNode(true));
  }
  doc.body.className = 'arcane-ui';
  let parent, child, ended = false;
  const restore = () => {
    if (child && parent && child.parentNode === doc.body) parent.append(child);
  };
  const close = () => {
    restore();
    if (!popup.closed) popup.close();
  };
  window.addEventListener('pagehide',close);
  popup.onpagehide = () => {
    restore();
    window.removeEventListener('pagehide',close);
    if (!ended) closed();
    ended = true;
  };
  return (node) => {
    if (!node) { ended = true; close(); return; }
    if (ended || popup.closed) return;
    const theme = node.closest('.arcane-ui');
    if (theme) doc.body.style.cssText = theme.style.cssText;
    doc.body.style.margin = '0';
    if (parent === node && child) return;
    restore();
    parent = node;
    child = node.firstElementChild;
    if (child) doc.body.append(child);
  };
};

// A same-origin view of the editor's existing renderer. Never send draft data
// through URLs, storage, postMessage or a second application instance.
window.irisOpenRegion = function(event, camera) {
  const popup = window.open('about:blank', '_blank', 'popup,width=860,height=760');
  if (!popup) return null;
  const doc = popup.document;
  doc.title = 'Live region — Iris Studio';
  const add = (type, parent = doc.body, text = '') => {
    const el = doc.createElement(type);
    el.textContent = text;
    parent.append(el);
    return el;
  };
  add('style', doc.head, `
    body { margin:0; display:flex; flex-direction:column; height:100vh;
      background:#f7f8fa; color:#202124; font:13px system-ui }
    body.dark { background:#27292b; color:#dfe1e5; color-scheme:dark }
    main { flex:1; overflow:hidden; position:relative; touch-action:none; border-radius:4px;
      background:white; cursor:grab; min-height:0 }
    .dark main { background:#1b1c1f }
    main:active { cursor:grabbing }
    canvas { position:absolute; pointer-events:none; transform-origin:0 0 }
    footer,header { display:flex; align-items:center; gap:6px; padding:6px 10px }
    header { height:24px }
    button { background:transparent; color:inherit; border:0; padding:5px 8px;
      font:inherit; border-radius:3px; cursor:pointer }
    button:hover { background:#80808036 }
    input { min-width:44px; flex:1; accent-color:#3574f0 }
    output { min-width:56px; font-variant-numeric:tabular-nums }
  `);
  const title = add('header');
  const view = add('main'), base = add('canvas',view), patch = add('canvas',view);
  view.setAttribute('aria-label', 'Live region');
  const bar = add('footer');
  let zoom = 1, x = 0, y = 0, w = 0, h = 0, detail, pointer;
  const button = (label, fn) => { add('button',bar,label).onclick = fn; };
  button('Fit view', () => { zoom = 1; x = y = 0; move(); });
  button('Surface', () => event('surface', 0));
  const slider = add('input',bar), level = add('output',bar);
  slider.type = 'range';
  slider.setAttribute('aria-label','Region slice');
  slider.oninput = () => event('slice',slider.valueAsNumber);
  button('Dock', () => popup.close());
  function move(report = true) {
    if (!w || !h) return;
    const width = view.clientWidth, height = view.clientHeight;
    const unit = Math.min(width / w, height / h) * zoom;
    const left = x + (width * zoom - w * unit) / 2;
    const top = y + (height * zoom - h * unit) / 2;
    const place = (el,l,t,scale) => {
      el.style.transform = 'translate3d('+l+'px,'+t+'px,0) scale('+scale+')';
      el.style.imageRendering = scale * popup.devicePixelRatio >= 1 ? 'pixelated' : 'auto';
    };
    place(base,left,top,unit * w / base.width);
    patch.hidden = !detail || zoom < 3.5 || zoom * popup.devicePixelRatio < 6;
    base.style.clipPath = '';
    if (!patch.hidden) {
      const {dx,dy,scale} = detail;
      place(patch,left + dx * unit,top + dy * unit,unit / scale);
      const a = dx/w*100, b = dy/h*100;
      const r = a + patch.width/scale/w*100, d = b + patch.height/scale/h*100;
      base.style.clipPath = `polygon(evenodd,0 0,100% 0,100% 100%,0 100%,0 0,
        ${a}% ${b}%,${r}% ${b}%,${r}% ${d}%,${a}% ${d}%,${a}% ${b}%)`;
    }
    if (report) camera(width,height,zoom,x,y,popup.devicePixelRatio);
  }
  popup.onresize = () => move();
  view.tabIndex = 0;
  view.onkeydown = e => {
    if (e.ctrlKey || e.metaKey || e.altKey) return;
    const step = e.shiftKey ? 128 : 32;
    switch (e.key) {
      case 'ArrowLeft': x += step; break;
      case 'ArrowRight': x -= step; break;
      case 'ArrowUp': y += step; break;
      case 'ArrowDown': y -= step; break;
      default: return;
    }
    e.preventDefault();
    move();
  };
  view.onwheel = e => {
    e.preventDefault();
    const factor = e.deltaMode === 1 ? 16 : e.deltaMode === 2 ? view.clientHeight : 1;
    const next = Math.max(.5,Math.min(64,zoom * Math.exp(-e.deltaY * factor / 350)));
    x += (e.offsetX - x) * (1-next/zoom);
    y += (e.offsetY - y) * (1-next/zoom);
    zoom = next;
    move();
  };
  let turnTimer, tap;
  view.oncontextmenu = e => e.preventDefault();
  view.onpointerdown = e => {
    if (e.button !== 0 && e.button !== 2) return;
    view.setPointerCapture(e.pointerId);
    pointer = e;
    if (e.button === 2) {
      tap=true;
      turnTimer = popup.setInterval(() => { tap=false; event('rotate',1); },520);
    }
  };
  view.onpointermove = e => {
    if (pointer?.pointerId !== e.pointerId) return;
    if (e.buttons === 2) {
      const dx = e.clientX - pointer.clientX;
      if (Math.abs(dx) > 5) { tap=false; popup.clearInterval(turnTimer); }
      if (Math.abs(dx) >= 46) {
        event('rotate',Math.sign(dx));
        pointer = e;
      }
      return;
    }
    x += e.clientX - pointer.clientX;
    y += e.clientY - pointer.clientY;
    pointer = e;
    move();
  };
  view.onpointerup = e => {
    if(e.button===2 && tap) event('rotate',1);
  };
  view.onlostpointercapture = () => {
    popup.clearInterval(turnTimer);
    pointer = null;
  };
  const close = () => popup.close();
  window.addEventListener('pagehide',close);
  let closed = false;
  popup.onpagehide = () => {
    window.removeEventListener('pagehide',close);
    closed = true;
    event('close',0);
  };
  function draw(canvas,bytes,width,height) {
    if (canvas.width !== width || canvas.height !== height) {
      canvas.width = width;
      canvas.height = height;
    }
    canvas.getContext('2d').putImageData(new ImageData(
      new Uint8ClampedArray(bytes.buffer,bytes.byteOffset,bytes.byteLength),width,height),0,0);
  }
  return (command,data) => {
    if (closed || popup.closed) return;
    if (command === 'close') return close();
    if (command === 'caption') {
      doc.body.classList.toggle('dark',data.dark);
      title.textContent = data.text;
      return;
    }
    const resized = w !== data.w || h !== data.h;
    w = data.w; h = data.h;
    if (data.bytes) draw(base,data.bytes,data.width,data.height);
    detail = null;
    if (data.detail) {
      draw(patch,data.detail,data.pw,data.ph);
      detail = {dx:data.left,dy:data.edge,scale:data.scale};
    }
    slider.min = data.floor;
    slider.max = data.top;
    if (!slider.matches(':active')) slider.value = data.y;
    level.textContent = 'Y ' + data.y;
    move(resized);
  };
};
