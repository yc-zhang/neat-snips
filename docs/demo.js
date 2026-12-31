// The demo works only on the bundled illustration. No screen or clipboard access.
const frame = document.querySelector('.desktop');
const selection = frame.querySelector('.selection');
const tools = frame.querySelector('.tools');
const tip = document.querySelector('#tip');
const canvas = frame.querySelector(':scope > canvas');
const mosaic = selection.querySelector('.mosaic');
const hint = tip.textContent;
const patch = { x: .63, y: .16, w: .245, h: .63 };
Object.assign(mosaic.style, {
  left: patch.x * 100 + '%', top: patch.y * 100 + '%',
  width: patch.w * 100 + '%', height: patch.h * 100 + '%'
});
const image = frame.querySelector('img');
const ink = frame.querySelector('.ink');
const colors = ['#ff3730', '#ffd65a', '#1261e6', '#059653', '#fff', '#14271e'];
const layers = ['box', 'arrow', 'label'];
const initial = { x: .18, y: .17, w: .67, h: .54, color: 0, grain: 0, box: false, arrow: true, label: true };
let state = { ...initial };
let drag = null;
let history = [];
const clamp = (n, min, max) => Math.max(min, Math.min(n, max));

function remember(previous) {
  history.push(previous);
  if (history.length > 64) history.shift();
}
function renderMosaic() {
  const { x, y, w, h, grain } = state;
  tools.querySelector('[data-tool="mosaic"]').setAttribute('aria-pressed', String(!!grain));
  const level = ['', '细', '中', '粗'][grain];
  tip.textContent = grain ? '马赛克 · ' + level + '　再点九宫格' + (grain === 3 ? '关闭' : '换档') : hint;
  mosaic.hidden = !grain;
  if (!grain || !image.naturalWidth) return;
  const sw = image.naturalWidth * w * patch.w, sh = image.naturalHeight * h * patch.h;
  const step = [0, 6, 12, 24][grain];
  mosaic.width = Math.max(1, Math.round(sw / step));
  mosaic.height = Math.max(1, Math.round(sh / step));
  const ctx = mosaic.getContext('2d');
  ctx.imageSmoothingQuality = 'high';
  ctx.drawImage(image, (x + w * patch.x) * image.naturalWidth, (y + h * patch.y) * image.naturalHeight,
    sw, sh, 0, 0, mosaic.width, mosaic.height);
}
function render() {
  renderMosaic();
  const { x, y, w, h } = state;
  Object.assign(selection.style, {
    left: x * 100 + '%', top: y * 100 + '%', width: w * 100 + '%', height: h * 100 + '%'
  });
  frame.style.setProperty('--ink', colors[state.color]);
  const { width, height } = frame.getBoundingClientRect();
  const badge = selection.querySelector('.dimensions');
  badge.textContent = Math.round(w * image.naturalWidth) + ' × ' + Math.round(h * image.naturalHeight);
  badge.style.bottom = y < .152 ? 'auto' : '';
  badge.style.top = y < .152 ? '1cqw' : '';
  badge.style.left = Math.min(0, (1-x) * width - badge.offsetWidth - 3) + 'px';
  for (const key of layers) {
    ink.querySelector('#' + key).setAttribute('visibility', state[key] ? 'visible' : 'hidden');
    tools.querySelector('[data-tool="' + key + '"]').setAttribute('aria-pressed', String(state[key]));
  }
  tools.querySelector('[data-tool="undo"]').disabled = !history.length;
  const below = (y+h) * height + 10;
  const above = y * height - tools.offsetHeight - 10;
  const preferred = below + tools.offsetHeight > height - 6 && above > .07 * height ? above : below;
  tools.style.top = Math.min(preferred, height - tools.offsetHeight - 7) + 'px';
  tools.style.right = clamp((1-x-w)*width, 7, width-tools.offsetWidth-7) + 'px';
}
function reset() {
  frame.classList.remove('done');
  canvas.hidden = true;
  tools.hidden = false;
  history = [];
  state = { ...initial };
  render();
}
function position(e) {
  const r = frame.getBoundingClientRect();
  return {x: clamp((e.clientX-r.left)/r.width, .015, .985), y: clamp((e.clientY-r.top)/r.height, .085, .985)};
}
frame.addEventListener('pointerdown', e => {
  if (e.button !== 0 || !e.isPrimary || e.target.closest('.tools') || frame.classList.contains('done')) return;
  frame.setPointerCapture(e.pointerId);
  drag = { ...position(e), previous: { ...state }, id: e.pointerId };
});
frame.addEventListener('pointermove', e => {
  if (e.pointerId !== drag?.id) return;
  const p = position(e);
  const w = Math.abs(drag.x-p.x), h = Math.abs(drag.y-p.y);
  if (w < .035 || h < .035) return;
  state = { ...state, x: Math.min(drag.x,p.x), y: Math.min(drag.y,p.y), w, h };
  tools.hidden = true;
  render();
});
function end(e) {
  if (e.pointerId !== drag?.id) return;
  if (e.type === 'pointercancel') state = drag.previous;
  else if (tools.hidden) remember(drag.previous);
  drag = null;
  tools.hidden = false;
  render();
}
frame.addEventListener('pointerup', end);
frame.addEventListener('pointercancel', end);

function preview() {
  if (!image.naturalWidth) return;
  const { x,y,w,h } = state;
  canvas.width = Math.round(w * image.naturalWidth);
  canvas.height = Math.round(h * image.naturalHeight);
  const ctx = canvas.getContext('2d');
  ctx.drawImage(image, -Math.round(x * image.naturalWidth), -Math.round(y * image.naturalHeight));
  if (state.grain) {
    ctx.imageSmoothingEnabled = false;
    ctx.drawImage(mosaic, patch.x * canvas.width, patch.y * canvas.height,
      patch.w * canvas.width, patch.h * canvas.height);
  }
  // Reuse the SVG coordinates and aspect ratio in the exported preview.
  const scale = Math.min(canvas.width/480, canvas.height/270);
  ctx.translate((canvas.width-480*scale)/2, (canvas.height-270*scale)/2);
  ctx.scale(scale,scale);
  ctx.fillStyle = ctx.strokeStyle = colors[state.color];
  if (state.box) {
    const rect = ink.querySelector('#box');
    ctx.lineWidth = Number(rect.getAttribute('stroke-width'));
    ctx.lineJoin = 'round';
    ctx.strokeRect(...['x','y','width','height'].map(key => Number(rect.getAttribute(key))));
  }
  if (state.arrow) ctx.fill(new Path2D(ink.querySelector('#arrow').getAttribute('d')));
  if (state.label) {
    const text = ink.querySelector('#label');
    const x = Number(text.getAttribute('x')), y = Number(text.getAttribute('y'));
    ctx.translate(x,y);
    ctx.rotate(-11 * Math.PI / 180);
    ctx.font = '700 34px ' + getComputedStyle(text).fontFamily;
    ctx.fillText(text.textContent,0,0);
  }
  frame.classList.add('done');
  canvas.hidden = false;
  tip.textContent = '截图预览 · 仅在本页演示';
  document.querySelector('#reset').focus({preventScroll:true});
}
tools.addEventListener('click', e => {
  const action = e.target.closest('button')?.dataset.tool;
  if (!action) return;
  if (action === 'finish') return preview();
  if (action === 'undo') {
    if (history.length) state = history.pop();
  } else {
    remember({ ...state });
    if (action === 'select') Object.assign(state, {x:.1, y:.14, w:.8, h:.64});
    if (action === 'mosaic') state.grain = (state.grain + 1) % 4;
    if (action === 'color') state.color = (state.color+1) % colors.length;
    if (layers.includes(action)) state[action] = !state[action];
  }
  render();
});
document.querySelector('#reset').addEventListener('click', reset);
document.querySelector('.notice').addEventListener('click', () => document.querySelector('#signing').open = true);
new ResizeObserver(() => { if (!frame.classList.contains('done')) render(); }).observe(frame);
image.addEventListener('load', render);
render();
