// Pass Cmd+C through to herdr so it copies herdr's mouse selection.
//
// Hyper's Copy menu item is moved off Cmd+C in .hyper.js, so the keypress
// reaches the terminal. If Hyper itself has a selection (Shift+drag), copy that
// like before. Otherwise send Cmd+C as a Kitty keyboard protocol sequence
// (super+c), which herdr treats as a host-forwarded Cmd+C.
const SUPER_C = '\x1b[99;9u';

// TEMP debug log; remove once Cmd+C is confirmed working.
const debug = (msg) => {
  try {
    require('fs').appendFileSync(
      require('path').join(require('os').homedir(), '.hyper_plugins', 'herdr-cmd-c.log'),
      `${new Date().toISOString()} ${typeof window === 'undefined' ? 'main' : 'renderer'} ${msg}\n`
    );
  } catch (_) {}
};
debug('plugin loaded');

const isCmdC = (event) =>
  event.type === 'keydown' &&
  event.metaKey &&
  !event.ctrlKey &&
  !event.altKey &&
  !event.shiftKey &&
  event.key === 'c';

exports.decorateTerm = (Term, { React }) =>
  class extends React.Component {
    constructor(props) {
      super(props);
      this.onDecorated = this.onDecorated.bind(this);
    }

    // Hyper calls this before its componentDidMount creates the xterm instance
    // and attaches `keyboardHandler` (xterm keeps only one handler). Wrapping
    // the method here makes Hyper attach our version, and xterm is read lazily.
    onDecorated(term) {
      if (this.props.onDecorated) this.props.onDecorated(term);
      debug(`onDecorated term=${!!term} xterm=${!!(term && term.term)}`);
      if (!term) return;

      const hyperHandler = term.keyboardHandler.bind(term);
      term.keyboardHandler = (event) => {
        if (event.type === 'keydown' && event.metaKey) {
          debug(`cmd keydown key=${event.key} shift=${event.shiftKey} alt=${event.altKey} ctrl=${event.ctrlKey}`);
        }
        if (!isCmdC(event)) return hyperHandler(event);

        const xterm = term.term;
        if (xterm.hasSelection()) {
          debug('copying Hyper selection');
          navigator.clipboard.writeText(xterm.getSelection());
        } else {
          debug(`sending super+c to uid=${this.props.uid}`);
          window.rpc.emit('data', { uid: this.props.uid, data: SUPER_C, escaped: false });
        }
        return false;
      };
    }

    render() {
      return React.createElement(Term, { ...this.props, onDecorated: this.onDecorated });
    }
  };
