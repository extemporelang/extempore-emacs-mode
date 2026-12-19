# Extempore Emacs mode

A major mode for editing [Extempore](https://extemporelang.github.io) code. It
needs Emacs 29.1 or later.

## Installation

From MELPA: <kbd>M-x</kbd> `package-install` <kbd>RET</kbd> `extempore-mode`
<kbd>RET</kbd>. Or download `extempore-mode.el` and use `package-install-file`.

The `extempore` binary should be on your `exec-path`, or set
`extempore-program` to its path (`bin/extempore` in a release,
`build/extempore` in a source build):

```elisp
(setq extempore-program "/path/to/extempore/bin/extempore")
```

On macOS, an Emacs started from the Dock or Finder usually needs this, since it
doesn't have your shell's `PATH`. If the binary isn't found, the commands which
need it (<kbd>M-x</kbd> `eglot` among them) ask for it, and offer to save the
answer for future sessions.

## Evaluating code

By default (`extempore-transport` is `nrepl`) the mode starts
[Eglot](https://www.gnu.org/software/emacs/manual/html_node/eglot/) with
Extempore's language server, `extempore lsp`. That connects to a running
Extempore's [nREPL server](https://extemporelang.github.io/guides/nrepl/),
which it finds as `extempore send` does: `$EXTEMPORE_NREPL_PORT`, then a
`.nrepl-port` file in the file's directory or above it, then port 7888. Set
`extempore-nrepl-port` (and `extempore-nrepl-host`) to say otherwise, and
`extempore-nrepl-process` to evaluate in another Scheme process, such as
`"utility"`.

| command                            | key                         |                                                  |
| ---------------------------------- | --------------------------- | ------------------------------------------------ |
| `extempore-send-dwim`              | <kbd>C-M-x</kbd>            | the region, or the top-level form at point       |
| `extempore-send-definition`        | <kbd>C-c C-c</kbd>          | the top-level form at point                      |
| `extempore-send-last-sexp`         | <kbd>C-x C-e</kbd>          | the expression before point                      |
| `extempore-send-region`            | <kbd>C-c C-r</kbd>          | the region                                       |
| `extempore-send-buffer`            | <kbd>C-c C-k</kbd>          | the buffer, as it stands                         |
| `extempore-interrupt`              | <kbd>C-c C-b</kbd>          | stop the evaluation which is running             |
| `extempore-switch-to-process-buffer` | <kbd>C-c C-z</kbd>        | go to the `*extempore*` buffer, or start Extempore there |
| `extempore-repl`                   | <kbd>C-c C-e</kbd>          | a REPL on the running Extempore (`extempore repl`) |
| `extempore-format-buffer`          |                             | format with `extempore fmt`                      |

Evaluation doesn't block Emacs. Each result shows in the echo area and at the
end of its form until you next edit the buffer (`extempore-show-results-inline`
turns that off). Errors are also marked as diagnostics, and what the code
prints goes to the `*extempore output*` buffer. Eglot adds completion, eldoc
from the server's hover, and <kbd>M-x</kbd> `eglot-format`.

`extempore-run` starts Extempore in the `*extempore*` buffer. It asks for the
arguments, starting from `extempore-program-args`. Extempore starts in the
current project's root (or the file's directory, outside a project): set
`extempore-path` to always use another directory, or give a prefix argument to
be asked for one. `extempore-path` isn't used to find the binary.

Set `extempore-format-on-save` to format each file as it's saved.

## The legacy transport

Extempore releases before the nREPL server only accept code over a socket on
port 7099. Set `extempore-transport` to `legacy`, then connect a buffer with
<kbd>C-c C-j</kbd> (`extempore-connect`; with a prefix argument it asks for
the host and port). `extempore-disconnect` closes the connection.

## Tests

```sh
emacs -Q --batch -L . -l test/extempore-mode-test.el -f ert-run-tests-batch-and-exit
```

The tests which evaluate need `EXTEMPORE_TEST_PROGRAM` (an `extempore` binary)
and `EXTEMPORE_TEST_PORT` (the nREPL port of a running Extempore), and are
skipped without them.

## Licence

MIT: see [LICENSE](LICENSE).
