const shots = {
  build: 'A city doubles production on its land and the neighboring lands you own.',
  trade: 'Blue offers two coal for one timber. Would you take the deal if it helped Blue build a boat?',
  attack: 'A horse can reach Eberfell from two lands away. Bring it along for a better chance of winning.'
};
const shot = document.querySelector('#shot');
const choices = document.querySelectorAll('.choices button');
for (const choice of choices) {
  choice.onclick = () => {
    for (const other of choices) other.setAttribute('aria-pressed', String(other === choice));
    shot.src = shot.parentNode.href = 'images/' + choice.dataset.image + '.png';
    shot.alt = choice.dataset.alt;
    document.querySelector('figcaption').textContent = shots[choice.dataset.image];
  };
}

// The image links still open at full size in browsers without dialog support.
const viewer = document.querySelector('dialog');
if (viewer.showModal) {
  for (const link of document.querySelectorAll('.preview')) {
    link.onclick = event => {
      if (event.metaKey || event.ctrlKey || event.shiftKey || event.altKey) return;
      event.preventDefault();
      const image = viewer.querySelector('img');
      image.src = link.href;
      image.alt = link.querySelector('img').alt;
      viewer.showModal();
    };
  }
  viewer.onclick = () => viewer.close();
}

// The harbor moves as it does on the game's title screen, drawn by the same
// shader (harbor.glsl) into a canvas cropped like the picture. The still
// picture stays without WebGL, and for those who ask for less motion.
const scene = document.querySelector('.scene');
if (scene && !matchMedia('(prefers-reduced-motion: reduce)').matches) animateHarbor(scene).catch(() => {});

async function animateHarbor(still) {
  const W = 1983, H = 793, LOOP = 24;
  const load = src => {
    const image = new Image();
    image.src = src;
    return image.decode().then(() => image);
  };
  const [source, image, mask] = await Promise.all([
    fetch('harbor.glsl').then(r => r.ok ? r.text() : Promise.reject(new Error(r.status))),
    load('images/harbor.jpg'),
    load('images/harbor-mask.png'),
  ]);
  const canvas = document.createElement('canvas');
  canvas.className = 'scene';
  canvas.setAttribute('aria-hidden', 'true');
  const gl = canvas.getContext('webgl', {antialias: false, depth: false});
  if (!gl) return;

  const program = gl.createProgram();
  for (const [type, text] of [[gl.VERTEX_SHADER, 'attribute vec2 a; void main() { gl_Position = vec4(a, 0, 1); }'], [gl.FRAGMENT_SHADER, source]]) {
    const shader = gl.createShader(type);
    gl.shaderSource(shader, text);
    gl.compileShader(shader);
    if (!gl.getShaderParameter(shader, gl.COMPILE_STATUS)) throw new Error(gl.getShaderInfoLog(shader));
    gl.attachShader(program, shader);
  }
  gl.linkProgram(program);
  if (!gl.getProgramParameter(program, gl.LINK_STATUS)) throw new Error(gl.getProgramInfoLog(program));
  gl.useProgram(program);

  // One triangle that covers the canvas.
  gl.bindBuffer(gl.ARRAY_BUFFER, gl.createBuffer());
  gl.bufferData(gl.ARRAY_BUFFER, new Float32Array([-1, -1, 3, -1, -1, 3]), gl.STATIC_DRAW);
  gl.enableVertexAttribArray(0);
  gl.vertexAttribPointer(0, 2, gl.FLOAT, false, 0, 0);

  for (const [unit, name, picture] of [[0, 'uImage', image], [1, 'uMask', mask]]) {
    gl.activeTexture(gl.TEXTURE0 + unit);
    gl.bindTexture(gl.TEXTURE_2D, gl.createTexture());
    gl.texImage2D(gl.TEXTURE_2D, 0, gl.RGBA, gl.RGBA, gl.UNSIGNED_BYTE, picture);
    gl.texParameteri(gl.TEXTURE_2D, gl.TEXTURE_MIN_FILTER, gl.LINEAR);
    gl.texParameteri(gl.TEXTURE_2D, gl.TEXTURE_WRAP_S, gl.CLAMP_TO_EDGE);
    gl.texParameteri(gl.TEXTURE_2D, gl.TEXTURE_WRAP_T, gl.CLAMP_TO_EDGE);
    gl.uniform1i(gl.getUniformLocation(program, name), unit);
  }
  const at = name => gl.getUniformLocation(program, name);
  const [uOrigin, uDrawn, uTime, uHeight] = ['uOrigin', 'uDrawn', 'uTime', 'uHeight'].map(at);

  // Drawn at the picture's shape, so the page's CSS crops it as it crops the
  // picture; no more pixels than the screen shows, and never more than the picture has.
  const fit = () => {
    const box = still.getBoundingClientRect();
    const k = Math.min(1, Math.max(box.width / W, box.height / H) * devicePixelRatio) || 1;
    canvas.width = Math.round(W * k);
    canvas.height = Math.round(H * k);
    gl.viewport(0, 0, canvas.width, canvas.height);
    gl.uniform2f(uOrigin, 0, 0);
    gl.uniform2f(uDrawn, canvas.width, canvas.height);
    gl.uniform1f(uHeight, canvas.height);
  };
  const draw = () => {
    gl.uniform1f(uTime, (performance.now() / 1000) % LOOP);
    gl.drawArrays(gl.TRIANGLES, 0, 3);
  };
  fit();
  draw();
  still.after(canvas);
  addEventListener('resize', () => {
    fit();
    draw();
  });

  // Thirty frames a second is plenty for water, and none while it's out of sight.
  let visible = true, last = 0;
  const frame = now => {
    if (!visible) return;
    if (now - last > 30) {
      last = now;
      draw();
    }
    requestAnimationFrame(frame);
  };
  new IntersectionObserver(([entry]) => {
    const was = visible;
    visible = entry.isIntersecting;
    if (visible && !was) requestAnimationFrame(frame);
  }).observe(canvas);
  requestAnimationFrame(frame);
}
