---
id: d1e043654b567813
alias: spin acoustic sun note guide another
kind: reference
title: Using Glacier
created: '2026-11-04'
updated: '2026-12-14'
summary: Practical setup, provider configuration and everyday tool behavior.
tags: [glacier, macos, user-guide]
---

# Using Glacier

[Back to the README](../README.md)

## Getting started and settings


On first launch, the native **Getting started** window offers a short Focused
setup: an opening shortcut, selected-text access, an optional AI provider, local
search folders, clipboard history and login startup. **Try Glacier first** goes
straight to a useful local example without enabling any of those choices.
Closing the window keeps your progress; **Settings → General → Getting started…**
reopens it. Existing configured installations are not forced through the flow.

Accessibility is optional and checked from macOS rather than self-attested.
Provider setup displays the destination and chosen model; saving a key is local,
while **Test connection** sends a separate explicit request. Automatic AI requests
stay off until you opt in per tool. Search folders, clipboard collection and
login startup are separate choices. The navigation checkpoint contains no keys
or copies of your settings. Safe preview keeps OS setup actions unavailable and
lets you try the local examples.

## Retrying a question

If Quick Question, Translate, Concept Lens, Express or Map shows **↩ Retry**,
press Return or click the round arrow to send the same text again. Map keeps
your selected form. A retry makes a new request and may count toward your
provider usage. You can edit the text instead. When a result is ready,
Return copies it and closes the panel.

An output limit means the model ran out of room to finish. Reasoning can
use some of that allowance even for a short question. If the panel says the
request itself is too large, shorten the input. Timeouts and interrupted
connections have their own messages.

Settings applies validated edits as made. Add provider credentials explicitly; saving never contacts a provider. Add folders to local search or opt into Home. Choose enabled modules separately from their keyboard bindings. The shortcuts tab records actual chords; physical-key remapping remains external. API tools support manual generation and optional automatic requests.

**Launch** opens a separate pinned-app palette. In **Settings → Shortcuts**, enable and record the **Apps** shortcut, or load the suggested Hyper layout for Hyper+A and activate saved shortcuts. Choose **Edit manifest…** there to edit `~/Library/Application Support/Glacier/manifest.json`. For example:

```json
{"launch":[{"bundleID":"com.apple.finder"},{"bundleID":"com.apple.Safari","key":"S"}]}
```

The list holds up to eight installed apps. Entries stay in order. By default, eight apps use QWER/ASDF; five or six use QWE/ASD; up to four use QW/AS. An optional letter `key` on an entry overrides its positional key; lowercase letters are accepted and assigned keys must be unique. Press the shown key or click a cell to open or bring forward its app. Enter chooses the hovered cell or the last launched app. Esc, the shortcut again, or clicking away closes the palette. A key without a cell is ignored. Edits take effect on the next opening. No app history is saved by Launch.

When Launcher is enabled, it finds apps in `/Applications`, `~/Applications`,
`/System/Applications` and `/System/Library/CoreServices/Applications`, plus
Finder. These automatic sources index app bundles only. Other local files require
a selected search folder or the Home option.

In **Tools & Data**, Express defaults to natural alternatives in its primary language (English), including for English input. Select **Switch between languages** to send primary-language input to the secondary language and other input to the primary language. Its language pair defaults to English and German and is separate from Translate's source and target settings.

In Express, choose an alternative with ↑/↓ or a click. Return and the round copy button copy only its wording and close; ⌘⇧C does the same. Option+Return copies all validated alternatives with their groups and cues. With manual generation enabled, Return and the round button generate pending input first.

For Email and Message, the per-tool model menu recommends Qwen 3.8 high with a
16,384-token budget. Existing explicit choices stay selected. Drafting separates
source material from the instruction after `/email` or `/msg`, then checks the
candidate in a second model call before showing it. Missing user direction asks
for input; review failure or cancellation does not return an unchecked draft.
Both calls use the configured provider and count toward its usage.

Use `/stance` to consider ways to respond to captured material. Optional
considerations quote the source and tell the draft what to do. Select the ones
you want to carry into the reply, then choose a stance. The linked draft still
uses your configured model and goes through the same fidelity review. Existing
saved stance results remain readable.

## Tip

Tip helps with a word on the tip of your tongue, or with putting a vague idea
into words. Type `tt` in the command pad and press Tab, or type `/tip` followed
by a few loose words, such as `/tip book summary thing back` or
`/tip medicine de name magen`. Words in any language work, without grammar; a
language or region word says which language you want. Tip opens empty from
`tt`, leaving the pad's text and selection behind.

The suggested Hyper layout assigns **Hyper+T** to Tip. In
**Settings → Shortcuts**, choose **Load suggested Hyper layout**, then
**Activate saved shortcuts**. Loading the layout clears Terminal Here's
shortcut if the layout uses it for Tip or another action. To keep the rest
of your layout, clear Hyper+T from Terminal Here and record it for Tip instead.

Tip answers with a volley of about 18 guesses on four sides: **Names** (the
specific thing), **Words** (the everyday term), **Umbrellas** (what it falls
under) and **Nearby** (what turns up beside it). Most guesses are expected to
be wrong; the summary line counts them. Terms you copied before answer first,
under **Picked**, as soon as your words share one with the words you used then.

- Arrows move through the grid while you keep typing. Return, the round copy
  button or a click copies the selected term as plain text and closes.
- **⇧↩ Nearer** turns the selected term into a `Near` chip and asks again
  around it (three chips at most). Removing the last chip (its ×, or ⌫ at
  the start of the field) goes back to the guesses from before that Nearer.
- **↓** past the last row asks for terms not shown yet, below a line.
- **⇥ Lens** opens the Concept lens on the term in the same panel, with a
  `Tip · <your words>` chip. The first Escape returns to Tip as you left it;
  the second closes. Lens is offered only while Concept Lens is enabled. If
  Concept Lens generates only on request, it opens with the term and waits
  for Return.

Tip needs a configured model provider; without one, or offline or with AI
paused, it is unavailable like Quick Question, and `/tip` says "Tip is
unavailable. See Settings." With **Generate automatically while typing** off
(the default for Tip's module), typing only marks the guesses on screen as out
of date: press ⌘↩ to ask, or Return while nothing is selected or while the
selected guess is one of the out-of-date ones (Return never copies those; it
still copies a Picked term). Removing a Near chip can also bring the earlier
guesses back marked out of date, waiting for ⌘↩ or Return. Nearer and ↓
always ask. Holding ↓ stops at the last row; press it again there to ask for
more.

What leaves the Mac, sent to your chosen provider: the words you type; the
terms you anchor with Nearer; and when you ask for more with ↓, every term on
screen, Picked terms included. The picks file itself stays on this Mac:
`~/Library/Application Support/Glacier/tip/picks.json` keeps each copied term
with its gloss, the words and chips you used, the date and a count;
**Settings → Tools & Data → Tip** shows how many there are. A guess can name
something that does not exist; Tip does not check terms against any other
source.

## Clean up selected text

Enable **Plain text** in **Settings → Shortcuts**. The suggested Hyper layout
assigns **Hyper+0**. Select text in an editor and press the shortcut to remove
rich formatting, bold and italic Markdown, and link markup. For example,
`**[North](url)** / [[South|Southbound]]` becomes `North / Southbound`.

To keep only the first linked alternative, open the command pad over the
selection and add a space and `/keepfirst` after the imported text. You can
also replace the pad input with just `/keepfirst`. Return previews the full
replacement, which would be `North` in this example. Press Return again to
apply it or Escape to cancel. Ordinary slashes such as `km/h` stay intact.

Both actions run locally. They need macOS Accessibility access and a single
editable selection. Glacier checks that the original selection is still there
before pasting. Use the editor's Undo command to reverse the edit.

## Paper

Type `pa` then Tab, or `/paper` followed by author names, a year and title
words. A DOI or arXiv ID also works. Use ↑/↓ to choose a paper and Tab to cycle
through Citation + DOI, Citation, DOI and BibTeX. Return copies the selected
format, and ⌘O opens the DOI online. Previously copied papers stay available offline.

In **Settings → Tools & Data**, save an OpenAlex key for OpenAlex lookup. Crossref
works without a key. You can supply a contact email for Crossref. Paper sends
queries to the registries while you search. An optional model fallback only
suggests a search when the registries find nothing. Enable Paper's automatic AI
requests and choose a Paper Search model in **Connections** to use it.

## Mail and Weather

With macOS Accessibility enabled, Glacier can pick up text selected inside a
received Apple Mail message. For Weather, enable location in **Tools & Data**
to request your current location. The panel stays open while macOS asks for
permission. You can also type a place, including in the source-only preview.


## Optional integrations

Personal task/reminder owners, subscription CLI connections and the optional TypeSafe Map verifier are not enabled in this standalone candidate. Map uses ordinary configured generation without that verifier. Glacier has independent preferences, credentials and stores; it does not import a personal Omni setup.

## Navigation

**⌘,** opens Settings while Glacier is active. `/workspace` opens the existing workspace even when the menu-bar icon is hidden or Launcher is disabled. It takes no input and creates no model request or run.

Closing the command pad discards its unfinished input, selected-text source, notes and one-request model choice. Opening it again starts empty unless it captures a new selection from the app in front. Saved runs, stash entries and workspace follow-up drafts remain available.

## Uninstall


Turn off **Launch at login** in Glacier's Settings if enabled, then quit Glacier. Move the `Glacier.app` copy you installed to Trash. To remove its local data, inspect and delete only these Glacier-owned folders in Finder:

- `~/Library/Application Support/Glacier/` — settings, runs, indexes and local helper data.
- `~/Library/Caches/Glacier/` and `~/Library/Logs/Glacier/` — cache and logs.

If you saved API keys, use Keychain Access to inspect and remove Glacier items under `local.Glacier.Development` and `local.Glacier.Development.OpenAlex`. A preview launched with `--support-root` uses that explicitly chosen test root instead; inspect it before deleting it. User-selected search folders and output folders are separate from Glacier's app data.
