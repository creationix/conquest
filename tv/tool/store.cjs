// Renders the Google Play graphics into store/google-play/: the icon, the
// feature graphic, the Android TV banner and the screenshots, which are the
// 1920x1080 golden screenshots from test/ui_test.dart.
//   NODE_PATH=... node tool/store.cjs   (sharp, as for brand.cjs)
const fs = require('fs');
const path = require('path');
const sharp = require('sharp');
const {defs, icon, word} = require('./brand.cjs');
process.chdir(path.resolve(__dirname, '..'));
const out = 'store/google-play';

// The harbor painting with the title over its dark left side, as on the title
// screen: the icon, "Conquest" in Gelasio, and the tagline in the app's sans.
async function poster(file, w, h, tagline) {
  const art = await sharp('assets/harbor.jpg').resize(w, h, {fit: 'cover', position: 'right'}).toBuffer();
  const s = h / 100; // drawn in a box 100 high
  const svg = `<svg xmlns="http://www.w3.org/2000/svg" width="${w}" height="${h}" viewBox="0 0 ${w / s} 100">${defs}
    <defs><filter id="glow" x="-10%" y="-30%" width="120%" height="160%"><feGaussianBlur stdDeviation="1.6"/></filter><linearGradient id="shade" x2="1"><stop offset=".35" stop-color="#0a1f2b" stop-opacity=".96"/><stop offset=".6" stop-color="#0a1f2b" stop-opacity=".7"/><stop offset=".85" stop-color="#0a1f2b" stop-opacity="0"/></linearGradient></defs>
    <rect width="${w / s}" height="100" fill="url(#shade)"/>
    <g transform="translate(9 ${tagline ? 27 : 31}) scale(.3)"><g clip-path="url(#tile)">${icon}</g></g>
    <path fill="#06141c" opacity=".8" filter="url(#glow)" transform="translate(45 ${tagline ? 52 : 57}) scale(24)" d="${word}"/>
    <path fill="#fff3d9" transform="translate(45 ${tagline ? 52 : 57}) scale(24)" d="${word}"/>
    ${tagline ? `<text x="46" y="68" font-family="Roboto, Helvetica, Arial, sans-serif" font-size="6.2" fill="#cfe0e6">${tagline}</text>` : ''}
  </svg>`;
  await sharp(art).composite([{input: Buffer.from(svg)}]).jpeg({quality: 90}).toFile(path.join(out, file));
}

async function main() {
  fs.mkdirSync(out, {recursive: true});
  fs.copyFileSync('web/icons/icon-512.png', path.join(out, 'icon-512.png'));
  await poster('feature-graphic.jpg', 1024, 500, 'Turn-based strategy for the whole family');
  await poster('tv-banner.jpg', 1280, 720, null);
  const shots = ['1-title', '4-conquest', '5-battle', '8-trade', '7-develop', '10-harvest'];
  for (const [i, name] of shots.entries())
    await sharp(`test/screens/${name}.png`).removeAlpha().png().toFile(path.join(out, `screen-${i + 1}.png`));
}
main().catch(e => { console.error(e); process.exitCode = 1; });
