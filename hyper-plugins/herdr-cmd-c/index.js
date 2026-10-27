// Make copying inside herdr land on the macOS clipboard (and so in Alfred's
// clipboard history).
//
// Cmd+C: Hyper's Copy menu item is moved off Cmd+C in hyper.json, so the
// keypress reaches the terminal. If Hyper itself has a selection (Shift+drag),
// copy that like before. Otherwise send Cmd+C as a Kitty keyboard protocol
// sequence (super+c), which herdr treats as a host-forwarded Cmd+C.
//
// OSC 52: herdr hands copied text to the host terminal as an OSC 52 escape.
// Hyper's xterm.js ignores OSC 52, so handle it here and write the text to the
// system clipboard.
//
// Right-click: herdr's pane menu duplicates Hyper's, so right-clicks are kept
// away from herdr.
const SUPER_C = '\x1b[99;9u';
const OSC_CLIPBOARD = 52;
const RIGHT_BUTTON = 2;

const isCmdC = (event) =>
  event.type === 'keydown' &&
  event.metaKey &&
  !event.ctrlKey &&
  !event.altKey &&
  !event.shiftKey &&
  event.key === 'c';

// OSC 52 payload is "<selection>;<base64 text>". A "?" payload is a clipboard
// read request, which is not answered.
const decodeOsc52 = (payload) => {
  const base64 = payload.slice(payload.indexOf(';') + 1);
  if (base64 === '?') return null;
  try {
    const bytes = Uint8Array.from(atob(base64), (char) => char.charCodeAt(0));
    return new TextDecoder().decode(bytes);
  } catch (_) {
    return null;
  }
};

exports.decorateTerm = (Term, { React }) =>
  class extends React.Component {
    constructor(props) {
      super(props);
      this.onDecorated = this.onDecorated.bind(this);
    }

    // Hyper calls this once the xterm instance exists and already has Hyper's
    // keyboardHandler attached. xterm keeps only one custom key handler, so
    // attaching ours replaces Hyper's, and ours delegates to it.
    onDecorated(term) {
      if (this.props.onDecorated) this.props.onDecorated(term);
      if (!term || !term.term) return;

      const xterm = term.term;
      const hyperHandler = term.keyboardHandler.bind(term);
      xterm.attachCustomKeyEventHandler((event) => {
        if (!isCmdC(event)) return hyperHandler(event);

        if (xterm.hasSelection()) {
          navigator.clipboard.writeText(xterm.getSelection());
        } else {
          window.rpc.emit('data', { uid: this.props.uid, data: SUPER_C, escaped: false });
        }
        return false;
      });

      xterm.parser.registerOscHandler(OSC_CLIPBOARD, (payload) => {
        const text = decodeOsc52(payload);
        if (text !== null) navigator.clipboard.writeText(text);
        return true;
      });

      // Keep right-clicks from reaching xterm, so herdr never opens its pane
      // menu. Hyper's own menu still opens: it listens for `contextmenu` on the
      // window, which these listeners leave alone.
      const swallowRightButton = (event) => {
        if (event.button === RIGHT_BUTTON) event.stopImmediatePropagation();
      };
      for (const type of ['mousedown', 'mouseup']) {
        xterm.element.addEventListener(type, swallowRightButton, true);
      }
    }

    render() {
      return React.createElement(Term, { ...this.props, onDecorated: this.onDecorated });
    }
  };
