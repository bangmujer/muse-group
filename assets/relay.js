// Inti relay Muse Group — mekanisme diadaptasi dari resep
// Muse-Productive (pianpilova-web): snapshot baris sebelum
// kirim, isi terverifikasi, Enter terverifikasi, panen beda
// himpunan. Ditulis ulang untuk Muse Group, dipakai semua
// platform (iOS/Android/macOS/Windows).
window.__mgRows = () => {
  const input = document.querySelector(
    'textarea,[contenteditable=true]');
  let root = document.body;
  if (input) {
    let el = input;
    for (let i = 0; i < 8 && el.parentElement; i++) {
      el = el.parentElement;
      const sib = [...el.children].find(c =>
        !c.contains(input) &&
        c.scrollHeight > c.clientHeight + 40 &&
        (c.innerText || '').trim().length > 0);
      if (sib) { root = sib; break; }
    }
  }
  const nodes = root.querySelectorAll(
    'model-response,.model-response-text,' +
    'message-content,article,' +
    '[data-message-author-role],' +
    '[class*="message"],[class*="bubble"]');
  let texts = [...nodes]
    .map(n => (n.innerText || '').trim())
    .filter(s => s.length > 0 && !/^(memeriksa percakapan|checking the conversation|percakapan dengan gemini|conversation with gemini|gemini membalas|gemini is responding|gemini adalah ai|gemini can make mistakes|masih mengirim|sending)/i.test(s));
  // Buang wadah gabungan yang memuat teks node lain seluruhnya.
  texts = texts.filter((s, i) =>
    !texts.some((o, j) => j !== i && s.length > o.length &&
      s.includes(o)));
  if (texts.length < 2) {
    texts = (root.innerText || '').split('\n')
      .map(s => s.trim()).filter(s => s.length > 1 && !/^(memeriksa percakapan|checking the conversation|percakapan dengan gemini|conversation with gemini|gemini membalas|gemini is responding|gemini adalah ai|gemini can make mistakes|masih mengirim|sending)/i.test(s));
  }
  return texts.slice(-80);
};
window.__mgFill = (text) => {
  const input = document.querySelector(
    'textarea,[contenteditable=true]');
  if (!input) return '';
  input.focus();
  if (input.tagName === 'TEXTAREA' || input.tagName === 'INPUT') {
    const proto = input.tagName === 'TEXTAREA'
      ? HTMLTextAreaElement.prototype
      : HTMLInputElement.prototype;
    Object.getOwnPropertyDescriptor(proto, 'value')
      .set.call(input, text);
  } else {
    document.execCommand('selectAll', false, null);
    document.execCommand('insertText', false, text);
  }
  input.dispatchEvent(new Event('input', {bubbles: true}));
  input.dispatchEvent(new Event('change', {bubbles: true}));
  return (input.value ?? input.innerText ?? '').trim();
};
window.__mgEnter = () => {
  const input = document.querySelector(
    'textarea,[contenteditable=true]');
  if (!input) return false;
  for (const type of ['keydown', 'keypress', 'keyup']) {
    input.dispatchEvent(new KeyboardEvent(type, {
      key: 'Enter', code: 'Enter', keyCode: 13, which: 13,
      bubbles: true, cancelable: true}));
  }
  return true;
};
window.__mgClickSend = () => {
  const buttons = [...document.querySelectorAll(
    'button:not([disabled])')];
  let send = buttons.find(b =>
    /send|kirim/i.test(b.getAttribute('aria-label') || ''));
  if (!send) {
    const input = document.querySelector(
      'textarea,[contenteditable=true]');
    let el = input;
    for (let i = 0; i < 5 && el && !send; i++) {
      el = el.parentElement;
      if (!el) break;
      const near = [...el.querySelectorAll(
        'button:not([disabled])')];
      if (near.length) send = near[near.length - 1];
    }
  }
  if (!send) return false;
  send.click();
  return true;
};
window.__mgInputValue = () => {
  const input = document.querySelector(
    'textarea,[contenteditable=true]');
  return input ? (input.value ?? input.innerText ?? '').trim() : '';
};
