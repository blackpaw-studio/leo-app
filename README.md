<p align="center">
  <img src="docs/images/readme/icon.png" width="128" height="128" alt="Leo app icon">
</p>

<h1 align="center">Leo</h1>

<p align="center">Mission control for your coding agents.</p>

<p align="center">
  <picture>
    <source media="(prefers-color-scheme: dark)" srcset="docs/images/readme/mac-hero-dark.png">
    <img src="docs/images/readme/mac-hero-light.png" alt="Leo for Mac: agent sidebar, terminal and agent brief">
  </picture>
</p>

Leo is a Mac app for running many coding agents at once. Each agent lives in a
real terminal; the sidebar shows which ones are working, finished, or waiting
on you.

## Features

- **Needs-you inbox.** Questions and permission requests from every agent land
  in one list. Answer them without hunting for the right window.

  <picture>
    <source media="(prefers-color-scheme: dark)" srcset="docs/images/readme/mac-inbox-dark.png">
    <img src="docs/images/readme/mac-inbox-light.png" alt="Needs-you inbox with a question and a permission request">
  </picture>

- **Agent brief.** Returning to an agent shows a short summary of where you
  left off.
- **Real terminal, plus browser and drawer panes.** Each agent runs in a
  Ghostty terminal. Open a browser pane or a drawer terminal beside it.
- **Machines.** Run agents on other hosts and manage them from the same
  sidebar.
- **Live progress and usage.** Task progress and per-agent usage update as the
  agents work.
- **Plugins.** Add panes and integrations; install from a `leo://` link.

## Harnesses

claude, codex, opencode, pi, and Antigravity.

## Download

[Download Leo.dmg](https://github.com/blackpaw-studio/leo-app/releases/latest/download/Leo.dmg)
(macOS 13 or later, Apple silicon and Intel). Leo updates itself with Sparkle.

Or install with Homebrew:

```sh
brew install --cask blackpaw-studio/tap/leo-app
```

## Leo and the daemon

The Mac app bundles the Leo daemon, so there is nothing else to install. For a
CLI or headless install, see [leo.blackpaw.studio](https://leo.blackpaw.studio)
and the [leo repository](https://github.com/blackpaw-studio/leo).
`brew install --cask blackpaw-studio/tap/leo` installs the CLI only, not the app.

## iOS

An iOS app is in TestFlight beta.

## Built on Ghostty

Leo is a fork of [Ghostty](https://github.com/ghostty-org/ghostty) by Mitchell
Hashimoto and the Ghostty contributors, and uses its terminal core. The Mac app
is AppKit. Ghostty is released under the MIT license; see [LICENSE](LICENSE).

## Building from source

See [LEO.md](LEO.md).
