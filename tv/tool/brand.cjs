// Run with Node and sharp installed. All platform sizes come from this artwork.
// iOS supplies its own mask. macOS needs a transparent margin and Android
// masks and moves the two independent adaptive layers.
const fs = require('node:fs');
const path = require('node:path');
const sharp = require('sharp');
sharp.concurrency(1);
sharp.cache(false);
process.chdir(path.resolve(__dirname, '..'));
const res = 'android/app/src/main/res';
const defs = `<defs>
  <radialGradient id="sky" cx=".49" cy=".34" r=".74"><stop stop-color="#168f99"/><stop offset=".67" stop-color="#074259"/><stop offset="1" stop-color="#061d33"/></radialGradient>
  <linearGradient id="gold" x2="0" y2="1"><stop stop-color="#fff6bb"/><stop offset=".42" stop-color="#ffcc61"/><stop offset="1" stop-color="#f08a27"/></linearGradient>
  <linearGradient id="silk" x2=".9" y2=".6"><stop stop-color="#ff9051"/><stop offset=".5" stop-color="#ff4d35"/><stop offset="1" stop-color="#c91c35"/></linearGradient>
  <clipPath id="mac"><rect x="9" y="9" width="82" height="82" rx="18.5"/></clipPath>
</defs>`;
const sky = `<rect width="100" height="100" fill="url(#sky)"/>
<circle cx="50" cy="50" r="40" fill="none" stroke="#58cfcb" opacity=".45" stroke-width=".7"/>
<circle cx="50" cy="50" r="37" fill="none" stroke="#58cfcb" opacity=".25" stroke-width=".55"/>
<path fill="#88eff1" d="M19 26l1 3 3 1-3 1-1 3-1-3-3-1 3-1zM78 18l.9 2.4 2.5 1-2.5.9L78 25l-.9-2.7-2.5-.9 2.5-1z"/>
<path d="M0 74l13-9 10 4 21-10 20 5 13-4 23 12v28H0z" fill="#062a40"/>
<path d="M0 83q12-6 25-1t25 0 25 0 25 0v18H0z" fill="#086077"/>
<path d="M0 87q12-6 25-1t25 0 25 0 25 0v14H0z" fill="#06273a"/>
<path d="M30 83q10 4 20 0t20 0" stroke="#55e2d6" stroke-width="1.8" stroke-linecap="round" fill="none"/>`;
const walls = 'M17 40h8v6h6v-6h7V28h7v6h10v-6h7v12h7v6h6v-6h8v15l-4 5 3 16H59V65a9 9 0 0 0-18 0v11H18l3-16-4-5Z';
const flag = 'M49 10C57 5 61 16 75 10L70 18 76 22C63 29 59 17 49 23Z';
const mark = `<g stroke-linejoin="round">
<path d="M50 32V10" stroke="#052338" stroke-width="6"/>
<path d="${flag}" fill="url(#silk)" stroke="#052338" stroke-width="2"/>
<path d="M50 10C57 5 61 16 75 10Q63 17 58 13L50 12Z" fill="#ffb475"/>
<path d="M50 32V9" stroke="#fff3b5" stroke-width="2.8" stroke-linecap="round"/>
<path d="${walls}" transform="translate(0 1)" stroke="#031c30" stroke-width="5" fill="#052338"/>
<path d="${walls}" fill="url(#gold)"/>
<path fill="#bc5622" d="M21 60h14l3-5H17zm58 0H65l-3-5h21zM18 76l3-16h3l-2 16zm64 0-3-16h-3l2 16z"/>
<path fill="#ffed96" d="M17 53h21v2H17zm45 0h21v2H62z"/>
<path fill="url(#gold)" d="M35 76V52h4V40h22v12h4v24h-6V65a9 9 0 0 0-18 0v11z"/>
<path d="M35 76V52h4V40M65 76V52h-4V40" stroke="#b55720" stroke-width="2.25" fill="none"/>
<path d="M39 76V65a11 11 0 0 1 22 0v11" fill="none" stroke="#ffe49b" stroke-width="2"/>
<path fill="#072b40" d="M47 49v-6a3 3 0 0 1 6 0v6zM26 70v-4a2 2 0 0 1 4 0v4zm44 0v-4a2 2 0 0 1 4 0v4z"/>
</g>`;
const mono = `<path fill="white" d="${walls}M48 30V10H52V30Z${flag}"/>`;
const center = (scale, body) => `<g transform="translate(50 50) scale(${scale}) translate(-50 -50)">${body}</g>`;
const mac = `<rect x="9" y="10.5" width="82" height="82" rx="18.5" fill="#000" opacity=".22"/><g clip-path="url(#mac)">${center(.82,sky+mark)}</g><rect x="9.5" y="9.5" width="81" height="81" rx="18" fill="none" stroke="#fff" stroke-opacity=".22"/>`;
async function render(file, width, body, height=width, alpha=false) {
  const svg = `<svg xmlns="http://www.w3.org/2000/svg" width="${width}" height="${height}" viewBox="0 0 ${100*width/height} 100">${defs}${body}</svg>`;
  const output=sharp(Buffer.from(svg));
  if(!alpha) output.removeAlpha();
  fs.mkdirSync(path.dirname(file),{recursive:true});
  await output.png().toFile(file);
}
async function main() {
  const [,version,build] = fs.readFileSync('pubspec.yaml','utf8').match(/^version: ([^+]+)\+(\d+)$/m);
  fs.writeFileSync('lib/release.dart', `// Generated from pubspec.yaml by tool/brand.cjs.\nconst releaseLabel = 'v${version} · Build ${build}';\n`);
  for (const platform of ['ios','macos']) {
    const dir = platform+'/Runner/Assets.xcassets/AppIcon.appiconset';
    for (const i of JSON.parse(fs.readFileSync(dir+'/Contents.json')).images) {
      const px = parseFloat(i.size)*parseFloat(i.scale);
      await render(dir+'/'+i.filename, px, platform==='ios'?sky+mark:mac,px,platform==='macos');
    }
  }
  for (const n of [1,2,3]) await render('ios/Runner/Assets.xcassets/LaunchImage.imageset/LaunchImage'+(n===1?'':'@'+n+'x')+'.png',112*n,mark,112*n,true);
  for (const dir of ['web/icons','../site/icons']) {
    for (const n of [32,192,512,180]) await render(dir+'/'+(n===180?'apple-touch-icon':'icon-'+n)+'.png', n, sky+mark);
    await render(dir+'/maskable.png',512,sky+center(.86,mark));
  }
  for(const [name,scale] of Object.entries({mdpi:1,hdpi:1.5,xhdpi:2,xxhdpi:3,xxxhdpi:4})){
    const n=108*scale;
    await render(res+'/mipmap-'+name+'/ic_launcher.png',48*scale,mac,48*scale,true);
    await render(res+'/drawable-'+name+'/conquest_foreground.png',n,center(.73,mark),n,true);
    await render(res+'/drawable-'+name+'/conquest_mono.png',n,center(.73,mono),n,true);
  }
  await render(res+'/drawable-nodpi/conquest_sky.png',432,center(.74,sky).replace('<rect width="100" height="100"', '<rect x="-20" y="-20" width="140" height="140"'));
  const banner = `<rect width="178" height="100" fill="#082a39"/><g transform="translate(3 20) scale(.62)">${mark}</g>
    <text x="66" y="54" font-family="Helvetica Neue,Arial,sans-serif" font-size="22" font-weight="900" fill="#fff3d9">Conquest</text>
    <text x="67" y="67" font-family="Arial,sans-serif" font-size="6.2" font-weight="bold" letter-spacing=".75" fill="#ffc365">LAND, WEALTH &amp; WAR</text>`;
  await render(res+'/drawable-xhdpi/banner.png',640,banner,360);
}
main().catch(e=>{console.error(e);process.exitCode=1});
