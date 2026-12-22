// Open OSC 8 hyperlinks in the default browser.
//
// Programs inside herdr (Claude Code, for one) print links as OSC 8
// hyperlinks. Hyper does not give xterm.js a handler for them, so xterm.js
// falls back to its default: a confirm() that says "This link could
// potentially be dangerous", then window.open(). Hyper only sends http(s)
// popups elsewhere when the URL is known up front, and xterm.js opens
// about:blank first, so the link loads in a bare Hyper window.
//
// The hyperlinks plugin only covers URLs it finds in plain text, not OSC 8.
//
// Two layers fix it:
// - decorateTerm (renderer) gives xterm.js a link handler, so OSC 8 clicks
//   open the browser with no confirm().
// - onWindow (main) catches any popup that still opens, and sends its first
//   http(s) page to the browser instead of loading it in Hyper.
const { shell } = require('electron');

const PATCHED = Symbol('osc8-links');
const POPUP_TIMEOUT_MS = 5000;

const WEB_PROTOCOLS = new Set(['http:', 'https:']);

const isWebUrl = (uri) => {
  try {
    return WEB_PROTOCOLS.has(new URL(uri).protocol);
  } catch (_) {
    return false;
  }
};

const linkHandler = {
  activate: (_event, uri) => {
    if (isWebUrl(uri)) shell.openExternal(uri);
  },
};

// A popup opened as about:blank and then pointed at a link: open the link in
// the browser and close the popup before it shows.
const redirectPopup = (popup) => {
  const onNavigate = (event, url) => {
    if (!isWebUrl(url)) return;
    event.preventDefault();
    shell.openExternal(url);
    popup.destroy();
  };
  popup.webContents.on('will-navigate', onNavigate);
  popup.webContents.on('will-redirect', onNavigate);
  // A hidden popup that never navigates would linger, so close it.
  setTimeout(() => {
    if (!popup.isDestroyed()) popup.destroy();
  }, POPUP_TIMEOUT_MS);
};

// Replaces Hyper's window-open handler, which only knows the URL when the
// popup opens. Hyper calls onWindow again when plugins reload, so patch once.
exports.onWindow = (win) => {
  if (win[PATCHED]) return;
  win[PATCHED] = true;

  win.webContents.setWindowOpenHandler(({ url }) => {
    if (isWebUrl(url)) {
      shell.openExternal(url);
      return { action: 'deny' };
    }
    if (url === 'about:blank') {
      return { action: 'allow', overrideBrowserWindowOptions: { show: false } };
    }
    return { action: 'deny' };
  });
  win.webContents.on('did-create-window', redirectPopup);
};

exports.decorateTerm =(Term, { React }) =>
  class extends React.Component {
    constructor(props) {
      super(props);
      this.onDecorated = this.onDecorated.bind(this);
    }

    onDecorated(term) {
      if (this.props.onDecorated) this.props.onDecorated(term);
      if (term && term.term) term.term.options.linkHandler = linkHandler;
    }

    render() {
      return React.createElement(Term, { ...this.props, onDecorated: this.onDecorated });
    }
  };
