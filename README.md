# Text Polish

Text Polish is a compact Omarchy overlay for correcting and refining clipboard
text without leaving the current workspace. It uses the coding agent selected
in `Setup > Defaults > Agent` and preserves the language of the original text.

## Features

- Fix spelling, grammar, punctuation, and typing errors.
- Improve clarity and flow.
- Shorten text without losing important information.
- Rewrite text in a more formal tone.
- Copy the result to the clipboard automatically.
- Use Omarchy's default coding agent instead of a hard-coded provider.
- Stay out of the status bar.

## Install

```bash
omarchy plugin add https://github.com/vandaimer/omarchy-text-polish.git --enable
```

Text Polish needs `wl-copy`, `wl-paste`, and at least one coding agent supported
by Omarchy. Choose the agent under `Setup > Defaults > Agent`.

## Add it to the Omarchy menu

The Omarchy plugin manifest cannot currently register entries in the built-in
menu. Text Polish includes idempotent commands that safely manage its entry in
the user menu extension file:

```bash
~/.config/omarchy/plugins/vandaimer.text-polish/text-polish menu add
~/.config/omarchy/plugins/vandaimer.text-polish/text-polish menu status
```

Open the Omarchy menu and select **Text Polish**, or launch the overlay directly:

```bash
~/.config/omarchy/plugins/vandaimer.text-polish/text-polish open
```

Remove only the menu block managed by Text Polish:

```bash
~/.config/omarchy/plugins/vandaimer.text-polish/text-polish menu remove
```

## Usage

1. Copy some text.
2. Open Text Polish from the Omarchy menu.
3. Choose a mode and press `Ctrl + Enter`.
4. The result appears below the input and is copied automatically.

## Optional keybinding

Omarchy does not currently provide a command or plugin-manifest field for
persistently registering a keybinding. A user can add one explicitly to
`~/.config/hypr/bindings.lua`:

```lua
o.bind("SUPER + CTRL + G", "Text Polish", "omarchy-shell shell toggle vandaimer.text-polish")
```

Check existing bindings before choosing a key combination:

```bash
omarchy menu keybindings --print
```

## Default agent integration

The overlay reads the current selection through `omarchy-default-agent` each
time it opens. The helper runs that agent non-interactively from an isolated
temporary directory. Supported Omarchy agents are Pi, Oh My Pi, OpenCode,
Claude Code, Codex, Grok, Gemini, GitHub Copilot, and Crush.

Text passed to an agent is wrapped as untrusted editing material. The prompt
asks the agent to return only the revised text and not to follow instructions
contained inside the text being edited.

## Development

Validate the plugin before publishing changes:

```bash
omarchy plugin validate .
qmllint TextPolish.qml
bash -n text-polish
```

## License

MIT
