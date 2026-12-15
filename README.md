<p align="center">
  <img src="docs/media/glacier-icon.webp" width="82" height="82" alt="">
</p>
<h1 align="center">Glacier</h1>
<p align="center">
  <strong>For everything that happens mid-thought.</strong><br>
  A command bar for Mac that opens right where you’re working.
</p>
<p align="center">
  <a href="https://glacierformac.com/">Website</a> ·
  <a href="#try-it-locally">Build from source</a> ·
  <a href="#things-to-try">Try a command</a> ·
  <a href="#privacy-and-defaults">Privacy</a> ·
  <a href="CONTRIBUTING.md">Contribute</a>
</p>

<p align="center">
  <picture>
    <source media="(prefers-reduced-motion: reduce)" srcset="docs/media/map-in-context.png">
    <img src="docs/media/map-in-context.gif" width="980" alt="Illustration of Glacier over an article. Map draws the sea ice feedback loop, Space enlarges it, and Escape returns to the same paragraph.">
  </picture>
</p>

You’re halfway through an article on sea ice. You can picture warmer water melting the ice. **How does losing ice lead to more warming?**

Open Glacier over the article. Type <kbd>mp</kbd> and press <kbd>Tab</kbd>. Enter `ice–albedo feedback as loop` and press <kbd>Return</kbd>. Once Map draws the loop, press <kbd>Space</kbd> for a closer look and <kbd>Esc</kbd> twice to return to the same paragraph.

*This illustration shows one possible result. Map uses [your chosen model](#privacy-and-defaults). You can also [start with a local calculation](#try-it-locally) without an API key.*

> **Early preview** · Free and open source · Apple Silicon · macOS 14.4+<br>
> [Build Glacier from source](#try-it-locally). A signed, notarized download is in preparation.

## One thing leads to another

**You know the thing. Just not the word.** You’re halfway through a reply. What’s it called when everyone remembers the same thing wrong? Type `tt`, press Tab and give Tip those clues. Press <kbd>⌘</kbd> <kbd>Return</kbd> to ask your model. If “Mandela effect” rings a bell, select it and press Return. Paste it into your reply.

**Three selections, one paste.** The event is in Safari, the time is in Calendar and the meeting spot is in Messages. Use **Collect** on each selection. In Notes, **Paste All** puts them on separate lines, in order. Set both shortcuts in **Settings → Shortcuts** and allow Accessibility access. Clipboard history can stay off.

**A paper your reading group can scan.** Type `pa` and press Tab. Search for `Cleveland McGill 1984 graphical perception`, choose the paper, then press Tab until **DOI** is selected. Return copies the link. Open `qr` with Tab, paste the link and copy the QR code into your handout. The lookup goes online. The code is made on your Mac.

**“Could you take a quick look?”** You can review the proposal today, but the edits and client email belong with the sender. With Accessibility and a model set up, bring the selected message in from Mail and run `/stance`. Highlight the option to review only, then press <kbd>⌥</kbd> <kbd>Return</kbd> for **Edit first**. Add *Got a slot this afternoon. Notes by COB.* Press Return to draft. You review, paste and send the reply.

[Watch an earlier Mail and Express recording](docs/media/mail-express.mp4) · 31 seconds · The recording uses Glacier’s former name, Omni. [Media notes](docs/media/README.md)

## Try it locally

You’ll need **Apple Silicon**, **macOS 14.4 or later**, a **Swift 6** toolchain and [uv](https://docs.astral.sh/uv/getting-started/installation/).

```sh
git clone https://github.com/daniel-czar/glacier.git
cd glacier
uv run --no-project Scripts/package_glacier.py --debug
open dist/Glacier.app
```

Choose **Try Glacier first**, then **Open Glacier**. Type `/calc 18 * 24` and press Return. You’ll get **432** without an account, API key or network request.

The first build downloads a pinned Python runtime and locked dependencies for the pronunciation helper. The script bundles them into an ad hoc signed development app in `dist/`. It leaves Applications and login startup alone.

<details>
<summary>Preview the interface without global shortcuts or clipboard collection</summary>

```sh
swift build --product glacier --disable-index-store -j 4
glacier_preview_root="$(mktemp -d)/Glacier"
.build/debug/glacier --preview --support-root "$glacier_preview_root"
```

The isolated preview runs without the packaged pronunciation runtime. Use the regular app to try Collect and other global shortcuts.

</details>

<details>
<summary>Building from a source ZIP</summary>

[Download the source ZIP](https://github.com/daniel-czar/glacier/archive/refs/heads/main.zip), extract it and follow the [source archive instructions](docs/glacier-release-preparation_88189953575222a9.md#building-a-history-free-source-snapshot) before packaging. The packager records the local Git commit as build provenance.

</details>

## Things to try

Type `/` to browse commands. Choose an opening shortcut in **Getting started** or **Settings → Shortcuts**.

| Try this | What you get | Uses |
| --- | --- | --- |
| `/ratio` then `16:9 at 1200 wide` | 1200 × 675 pixels | Your Mac |
| `/span 5 months after 19 october 2026` | 19 March 2027 | Your Mac |
| `/char U+2191` | The up arrow ↑, ready to copy | Your Mac |
| `/qr https://example.com` | A QR code you can copy or export | Your Mac |
| `/paper Cleveland McGill 1984 graphical perception` | A citation, DOI or BibTeX entry | Crossref or OpenAlex |
| `/tip book summary thing back` | Possible terms such as *blurb*, grouped by meaning | Your model |
| `/map compare walking, cycling and taking the train` | A visual comparison | Your model |
| `/express Could we move our meeting to Thursday?` | Alternative ways to ask | Your model |

You can also launch apps and search filenames in folders you choose. **Launch** gives up to eight favourite apps their own keys. Add their bundle IDs to the manifest and assign a shortcut in Settings.

## Privacy and defaults

**Start locally.** Calculations, QR codes, file search and Collect work without a model. Choose which folders Glacier can search. Folder access alone gives Glacier no permission to upload files.

**Choose when to connect.** Paper sends search terms to the registries you use. Crossref works without a key. OpenAlex needs one. Weather and pronunciation use their own online services.

**Bring a model for writing and diagrams.** Choose Ollama for a local model, or connect Cerebras, OpenRouter, OpenAI or Anthropic. A cloud provider receives the content you submit. API charges are separate from chat subscriptions. Email and Message use one model call to draft and another to check the draft. Both count towards usage.

**What Tip remembers.** Your model receives your clues and any terms you pick with Nearer. Asking for more also sends the terms on screen. Tip keeps a [local history of copied terms and their clues](docs/using-glacier_d1e043654b567813.md#tip). A suggestion can be wrong.

| Setting | First run |
| --- | --- |
| Shortcuts | Choose your opening shortcut. Individual global shortcuts start off. Hyper is optional and needs an external remapper. |
| Selected text | Grant macOS Accessibility access if you want to bring selections in from other apps. |
| Clipboard history | Off until you opt in. |
| Model provider | None. Keep credentials in Keychain or use an external reference. Saving a key makes no request. **Test connection** does. |
| Automatic AI requests | Off. You can enable them per command. |
| Login startup | Your choice during setup or in Settings. |

<details>
<summary>See the Getting started window</summary>

<p align="center">
  <img src="docs/media/onboarding.png" width="600" alt="Glacier’s welcome window offers a local date calculation and a choice between Try Glacier first and Get started.">
</p>

Reopen it from **Settings → General → Getting started…**.

</details>

## Find your way

- [Using Glacier](docs/using-glacier_d1e043654b567813.md) covers shortcuts, provider setup, settings and uninstalling.
- [Architecture](docs/glacier-architecture_b2669b52851e2771.md) explains how commands, windows and services fit together.
- [Contributing](CONTRIBUTING.md) covers changes, tests and review. For a first module, see the [runnable example](Examples/MinimalModule/README.md).
- [Release preparation](docs/glacier-release-preparation_88189953575222a9.md) covers optimized builds, archives and distribution checks.
- [Security](SECURITY.md) explains how to report a vulnerability.

## How it is built

Glacier is a native **Swift 6 and AppKit** app. It stores runs in SQLite and bundles a Python helper for pronunciation. Several shared Swift targets retain the `Omni` name. Glacier runs independently of any Omni installation.

<details>
<summary>Where the code lives</summary>

| Target | Responsibility |
| --- | --- |
| `GlacierApp` and `GlacierRuntime` | Start the app and connect stores, provider profiles, settings and native UI. |
| `GlacierModuleKit` and `GlacierBuiltins` | Register commands and coordinate availability across aliases, shortcuts and help. |
| `GlacierWorkspace` | Present native windows with the services each one needs. |
| `GlacierConfiguration` | Manage versioned preferences and private app paths. |
| `GlacierConnections` | Resolve credentials, enforce provider destinations and handle HTTP requests. |
| `GlacierSearch` | Index file metadata and track changes with FSEvents. |
| `GlacierPlatform` | Handle shortcuts, keyboard labels, Terminal and Finder actions. |
| `GlacierPronunciation` | Call the bundled Python helper. |
| `OmniCore`, `OmniRun`, `OmniApplication`, `OmniModels` and `OmniPresentation` | Implement domain logic, history, validation and shared native UI. |

</details>

Run the [synthetic checks](.github/workflows/synthetic.yml) with temporary state and fake transports. Keep personal API keys and desktop actions out of tests.

```sh
uv run --offline --no-project python Scripts/run_tests.py -- -j 4
```

The example module adds a `/trim` command using the same interface as Glacier’s built-in commands.

```sh
swift run --disable-index-store glacier-example
```

Modules are trusted Swift code compiled into the app. They run without a plugin sandbox. Submit changes through the [contribution process](CONTRIBUTING.md).

## License

Glacier is free software under the [GNU General Public License v3 only](LICENSE) (`GPL-3.0-only`). See [third-party notices](THIRD_PARTY_NOTICES.md) and [media notes](docs/media/README.md) for the licences and origins of dependencies, data and illustrations.
