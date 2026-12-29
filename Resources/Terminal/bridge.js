'use strict';
const send = message => window.webkit.messageHandlers.consoleBridge.postMessage(message);
const terminal = new XTermBundle.Terminal({
  fontFamily: 'Menlo, monospace', fontSize: 13, lineHeight: 1.16,
  cursorBlink: true, scrollback: 10000, macOptionIsMeta: false,
  theme: {
    background: '#151921', foreground: '#e5e9f2', cursor: '#94beff',
    blue: '#78aaff', green: '#68dbb4', red: '#ff827a', yellow: '#f5cb77',
    magenta: '#cda3ff', cyan: '#73d9f4', selectionBackground: '#365788'
  }
});
const fit = new XTermBundle.FitAddon();
terminal.loadAddon(fit);
const container = document.getElementById('terminal');
terminal.open(container);
terminal.onData(input => send({ input }));
terminal.onBinary(input => send({ bytes: btoa(input) }));
window.renderBytes = bytes => terminal.write(Uint8Array.from(atob(bytes), c => c.charCodeAt(0)));
window.focusTerminal = () => terminal.focus();
window.copyTerminal = () => send({ copy: terminal.getSelection() });
window.pasteTerminal = text => terminal.paste(text);
let size;
function resize() {
  if (container.clientWidth < 50 || container.clientHeight < 24) return;
  fit.fit();
  const {cols, rows} = terminal;
  const next = cols + 'x' + rows;
  if (size !== next) {
    size = next;
    send({cols, rows});
  }
}
new ResizeObserver(resize).observe(container);
resize();
terminal.focus();
