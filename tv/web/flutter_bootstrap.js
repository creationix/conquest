{{flutter_js}}
{{flutter_build_config}}
// No Flutter service worker. index.html registers Revision's worker.
// Use the app base URL, even for an installed app launched from a deep link.
async function startConquest() {
  try {
    const response = await fetch(new URL('core.wasm', document.baseURI));
    if (!response.ok) throw new Error('Encantis core HTTP ' + response.status);
    const {instance} = await WebAssembly.instantiate(await response.arrayBuffer());
    globalThis.conquestCore = instance.exports;
    await _flutter.loader.load();
  } catch (error) {
    console.error(error);
    const opening = document.getElementById('opening');
    if (!opening) return;
    const retry = document.createElement('button');
    retry.textContent = 'Could not load Lords of Llewsac. Try again';
    retry.onclick = () => location.reload();
    opening.replaceChildren(retry);
    retry.focus();
  }
}
startConquest();
