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
