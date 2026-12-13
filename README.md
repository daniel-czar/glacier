<div align="center">

<img src="docs/media/glacier-icon.webp" width="96" height="96" alt="Glacier's blue ice-crevasse icon">

# Glacier

**Your Mac toolkit. One shortcut away.**<br>
Quietly capable.

Native macOS · Useful even without AI · Bring your own API keys

[![Synthetic checks](https://img.shields.io/github/actions/workflow/status/daniel-czar/glacier/synthetic.yml?branch=main&label=synthetic%20checks&style=flat-square)](.github/workflows/synthetic.yml)
[![License: GPL-3.0-only](https://img.shields.io/badge/license-GPL--3.0--only-3b6ea5?style=flat-square)](LICENSE)
[![macOS 14.4+](https://img.shields.io/badge/macOS-14.4%2B-3b6ea5?style=flat-square)](Package.swift)
[![Swift 6](https://img.shields.io/badge/Swift-6-3b6ea5?style=flat-square)](Package.swift)

[Website](https://glacierformac.com/) · [Try it locally](#try-it-locally) · [Things to try](#things-to-try) · [Privacy and defaults](#privacy-and-defaults) · [Find your way](#find-your-way)

</div>

Glacier brings app launching, file search, writing, visual thinking and
everyday utilities into one keyboard-first Mac app. Open it, type a command
or bring in selected text, and take the result back to what you were doing.

> [!NOTE]
> **Early preview.** Glacier builds from source today, and a signed,
> notarized download is in preparation. The current packaged target is
> **Apple Silicon on macOS 14.4 or later**.

## From an email to the right words

Bring a message into the command pad, ask for a reply, then use Express to
explore another way to say it.

![A captioned demo: select a message in Mail, draft a reply, explore alternative wording in Express, and paste the chosen wording back into Mail.](docs/media/mail-express.gif)

The [31-second MP4](docs/media/mail-express.mp4) has playback controls and
sharper text. The recording predates the rename from Omni, so that name still
appears in places, and the personal email address is masked
([media notes](docs/media/README.md)). Drafting and Express need a configured
model provider.

## A small tool for the task in front of you

| When you want to… | Reach for… |
| :-- | :-- |
| Open an app or find a file | Launch's keyed app palette, or the launcher and local search over folders you choose |
| Draft a reply, translate a passage or find better wording | Email, Message, Translate and Express |
| Turn an idea into something you can see | Map's seven diagram forms and Concept Lens; copy image and text together |
| Find the word on the tip of your tongue | Tip: a few loose words in, guesses from four sides out |
| Work out dimensions, dates or a quick calculation | Ratio, Span and Calculator, on your Mac |
| Make a QR code or find a symbol | QR, Characters and Emoji, without an AI key |
| Find a paper and copy its citation | Paper searches OpenAlex and Crossref and copies a citation, DOI or BibTeX |
| Keep useful text within reach | Optional clipboard history, Collect and stash |

What each kind of tool connects to:

| Tools | Connection |
| :-- | :-- |
| Local tools: Launch, search, Ratio, Span, Calculator, QR, Characters, Emoji | None. No account and no AI connection |
| Writing and thinking tools: Email, Message, Translate, Express, Map, Concept Lens, Tip | **Your chosen provider and model**: Cerebras, OpenRouter, OpenAI, Anthropic or Ollama |
| Paper, Weather, pronunciation | Their own services |

Provider API charges are billed by the provider, separately from any ChatGPT
or Claude subscription.

## Try it locally

You need **macOS 14.4+, a Swift 6 toolchain and
[uv](https://docs.astral.sh/uv/getting-started/installation/)**. Clone the
repository, then build and open the local development app:

```sh
git clone https://github.com/daniel-czar/glacier.git
cd glacier

# Build a local development app, including its pronunciation helper.
uv run --no-project Scripts/package_glacier.py --debug

# Launch the app you just built.
open dist/Glacier.app
```

- **First build.** The pronunciation helper's first build downloads a pinned
  Python runtime and locked dependencies and bundles them into the app, so
  the app ships with its own Python.
- **Development signing.** The package is ad hoc signed for development. The
  packaging command leaves Applications and login startup untouched.
- **Source ZIP.** You can also
  [download the source ZIP](https://github.com/daniel-czar/glacier/archive/refs/heads/main.zip),
  which holds source code to build from. Extract it and follow the
  [source-archive setup](docs/glacier-release-preparation_88189953575222a9.md#building-a-history-free-source-snapshot)
  before packaging: the packager records build provenance from a local Git
  commit.

### Look around without shortcuts or clipboard collection

The isolated preview runs the UI with global shortcuts and clipboard
collection disabled:

```sh
swift build --product glacier --disable-index-store -j 4
glacier_preview_root="$(mktemp -d)/Glacier"
.build/debug/glacier --preview --support-root "$glacier_preview_root"
```

The source-only preview runs without the packaged pronunciation runtime. For
optimized builds, archives and the remaining public-download checks, see
[release preparation](docs/glacier-release-preparation_88189953575222a9.md).

## Things to try

Type `/` to browse commands. Start with the local tools, then add a provider
when you want the writing and thinking tools.

| In the command pad | What happens | Connection |
| :-- | :-- | :-- |
| `/calc 18 * 24` | Calculate a result | Local |
| `/span 5 months after 19 october 2026` | Return **19 Mar 2027** | Local |
| `/ratio` | Open the proportions and dimensions tool | Local |
| `/qr https://example.com` | Make a QR code to copy or export | Local |
| `/char U+2191` | Browse characters and copy a symbol | Local |
| `/paper Cleveland McGill 1984 graphical perception` | Find a registry record and copy its citation | OpenAlex and Crossref |
| `/map compare walking, cycling and taking the train` | Generate a visual comparison | Your model provider |
| `/express Could we move our meeting to Thursday?` | Explore alternative wording | Your model provider |
| `/tip book summary thing back` | Guesses for a word you are circling; copied terms stay on your Mac | Your model provider |

For an email reply, bring in the message first, then add your direction after
`/email`, such as "accept, but suggest Thursday at 14:00." Glacier keeps the
source message apart from your instruction, then drafts and reviews the reply
in two model calls before it shows the result. Both calls count toward
provider usage.

**Launch** is a keyed app palette. Add up to eight apps by bundle ID in
Glacier's manifest, then set its shortcut in **Settings → Shortcuts**. The
suggested Hyper layout assigns Hyper+A.

## Privacy and defaults

<p align="center"><img src="docs/media/onboarding.png" width="600" alt="Glacier's native Getting started screen, with a local date calculation and the choices Try Glacier first or Get started."></p>

The first-run setup asks about each choice below. **Try Glacier first** takes
you to local examples without completing setup, and **Settings → General →
Getting started…** brings the setup back.

| Choice | Starts as | What it means |
| :-- | :-- | :-- |
| Opening shortcut | Yours to pick | Individual global tool shortcuts start off. Hyper is optional and needs an external key remapper |
| Selected-text access | Optional | Uses macOS Accessibility; local tools work without it |
| Search folders | Folders you choose | Search access does not authorize uploading file contents |
| Clipboard history | Off | Opt in during setup or in Settings |
| AI provider | None | A saved key stays in Keychain or an external reference you choose. **Test connection** is a separate network request |
| Automatic AI requests | Off | Enable them per tool. Content sent to a cloud provider leaves your Mac; an Ollama profile can use a local model |
| Login startup | Yours to pick | Set during setup or in Settings |

[Using Glacier](docs/using-glacier_d1e043654b567813.md) covers provider setup,
Express and Tip controls, settings and uninstalling. [Security](SECURITY.md) describes
the boundaries and how to report a vulnerability.

## Find your way

| You want to… | Start with |
| :-- | :-- |
| Try Glacier | [Try it locally](#try-it-locally) → [Things to try](#things-to-try) |
| Use it every day | [Using Glacier](docs/using-glacier_d1e043654b567813.md) |
| Understand how it is built | [Architecture](docs/glacier-architecture_b2669b52851e2771.md) |
| Add a tool | [Minimal module example](Examples/MinimalModule/README.md) · `Sources/GlacierModuleKit` |
| Contribute a change | [Contribution guide](CONTRIBUTING.md) |
| Build a release | [Release preparation](docs/glacier-release-preparation_88189953575222a9.md) |
| Report a vulnerability | [`SECURITY.md`](SECURITY.md) |
| Check licences | [Third-party notices](THIRD_PARTY_NOTICES.md) · [demo-media provenance](docs/media/README.md) |

## How it is built

Glacier is a **Swift 6 and AppKit** app with SQLite-backed run storage and a
bundled pronunciation helper.

```mermaid
flowchart TB
    app["GlacierApp"] --> runtime["GlacierRuntime"]
    runtime --> modules["Modules"]
    runtime --> workspace["Workspace"]
    runtime --> connections["Connections"]
    runtime --> search["Search"]
    runtime --> platform["Platform"]
    runtime --> pronunciation["Pronunciation"]
    modules & workspace & connections & search & platform & pronunciation --> omni["Omni foundation"]
    pronunciation --> helper(["Python helper"])
```

| Part | Owns |
| :-- | :-- |
| `GlacierApp` | Process entry |
| `GlacierRuntime` | Composes local stores, providers, settings and native UI |
| Modules: `GlacierModuleKit`, `GlacierBuiltins` | The compiled-module interface: module availability across aliases, shortcuts and help, and the tool catalogue that modules register in |
| `GlacierWorkspace` | Native tool windows, wired to injected services |
| `GlacierConfiguration` | Versioned preferences and private app paths |
| `GlacierConnections` | Credential sources, per-provider destination grants, Keychain references and HTTP transports |
| `GlacierSearch` | Search sources, metadata snapshots and FSEvents updates |
| `GlacierPlatform` | Shortcuts, keyboard labels, Terminal and Finder actions |
| `GlacierPronunciation` | The bridge to the pinned, app-bundled Python helper |
| Omni foundation: `OmniCore`, `OmniRun`, `OmniApplication`, `OmniModels`, `OmniPresentation` | Domain, run history, model validation and native surfaces |

Some shared source targets keep the `Omni` name from the project's origins.
Glacier runs standalone, independent of any Omni installation.

Run the synthetic test suite:

```sh
uv run --offline --no-project python Scripts/run_tests.py -- -j 4
```

Tests use temporary state, fake transports and synthetic platform effects;
they must not use personal API keys or operate your desktop. The
[synthetic checks workflow](.github/workflows/synthetic.yml) runs the Swift and
Python checks.

To add a tool, start with the runnable
[minimal module example](Examples/MinimalModule/README.md). It registers a
`/trim` tool through the same module interface the app uses:

```sh
swift run --disable-index-store glacier-example
```

Modules run as trusted, compiled Swift code inside the app, without a plugin
sandbox, and arrive through ordinary pull requests. The [architecture](docs/glacier-architecture_b2669b52851e2771.md)
and the [contribution guide](CONTRIBUTING.md) have the code map, validation
commands and contribution expectations.

## License

Glacier is free software under **[GNU GPL v3 only](LICENSE)**
(`GPL-3.0-only`). You can use, inspect, modify and redistribute it under those
terms. Dependencies and data keep their own licenses; see
[third-party notices](THIRD_PARTY_NOTICES.md) and
[demo-media provenance](docs/media/README.md).
