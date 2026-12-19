---
id: b2669b52851e2771
alias: raven crumble start any tiny review
kind: architecture
title: Glacier architecture
created: '2026-11-02'
updated: '2026-12-14'
tags:
- glacier
- macos
- open-source
---

# Glacier architecture

Glacier is a detached native Swift/AppKit app. It reuses the current Omni window/session/core implementation while replacing its personal composition, credentials and paths. The original Omni installation is never a runtime dependency.

## Ownership

- `GlacierApp` owns process entry. `GlacierRuntime` composes local stores, providers, settings and native UI.
- `GlacierWorkspace` coordinates existing native tool windows against injected services; it has no fixture or installed-personal-owner graph.
- `GlacierConfiguration` owns nonsecret versioned preferences and private app paths. `GlacierModuleKit` projects module availability across aliases, shortcuts and help.
- `GlacierConnections` owns selected credential sources, per-provider destination grants, Keychain references and HTTP transports. No background credential discovery or connection testing occurs.
- `GlacierSearch` owns explicit sources, metadata snapshots, source authority and FSEvents updates. `OmniApplication.LauncherService` supplies the existing scorer and interaction pipeline.
- `GlacierPlatform` adapts shortcuts, keyboard labels, terminal/Finder actions and help. Registration is explicit and safe preview forbids it.
- `GlacierPronunciation` owns a versioned stdin/events bridge to a pinned app-bundled Python helper. The helper receives request-scoped credentials, never a personal CLI environment.
- `OmniCore`, `OmniRun`, `OmniApplication`, `OmniModels`, `OmniPresentation` retain the proven domain, run history, model validation and native surfaces. `OmniFixtures` is test-only.

## Authority

The entry point uses new app identities and stores. All automated checks use temporary roots and fake effects; provider keys and live-smoke flags are stripped by the test runner. Module-off and shortcut-off are distinct. A module check applies to typed routes as well as hotkeys. Source revocation clears active index generations and prevents old result actions from bypassing current scope. Explicit Finder actions use their separate selection/origin authority.

Production composition adds app-only roots for system, shared and user Applications folders, and a direct Finder bundle root. The direct root grants Finder itself without traversing its contents or embedded helper apps. Injected app roots replace these defaults in synthetic tests; an empty injected list keeps fixtures isolated. Search policy still governs cached rows, watcher updates and launch authority after source changes.

The app's local filename search does not send its index to a model. AI-assisted corpus metadata sharing is not enabled by default. AI pause stops inference; offline stops remote services while allowing configured loopback models. Manual generation remains available when automatic typing-triggered generation is off.

Desktop invocations reserve foreground order before asynchronous work starts. Native hotkeys use external-selection entry points; pad Tab actions use pad-local input. Clipboard handoffs transfer an explicit return target without reading a hidden application's selection. An active external app takes precedence over a workspace that remains visible in the background.

For local Markdown links selected with Hyper O, R or G, the path destination takes precedence over display text and URL guesses. Glacier resolves absolute, home-relative and file URL destinations directly; G does not query the configured search index for those links. Search remains the fallback for other G input. Only existing local paths are acted on, and line or heading references are removed only when the literal path does not exist. Relative destinations have no implicit base in Glacier.

Shutdown is terminal for the desktop and native workspace: queued settings changes and actions cannot restart services or reopen a panel. Session revision checks discard stale completions; cancellation of a still-current request resolves through the existing failure state instead of leaving a busy indicator indefinitely.

Mail's selection path uses bounded WebKit text markers on the focused web
area when the normal selection attributes cannot supply text. Weather keeps
its panel open through Core Location consent and reconciles focus return with
the authorization callback. Switching to an unrelated app still dismisses it.

### Selection cleanup

The Text cleanup module exposes the opt-in Plain text shortcut and the
pad-local `/keepfirst` command. Both run locally and require an editable
selection exposed through Accessibility. The direct action preserves each
label. The command can remove words, so it displays the proposed replacement
before applying it. Disabling the module invalidates pending edits.

`SelectionEdit` pins the application, window, control, range and text
before the pad takes focus. It checks them again before one native paste.
Using clipboard text as a fallback would risk replacing an unrelated
selection. A string-only paste can inherit the original formatting, so the
temporary item also offers unstyled rich representations. The editor owns Undo.
Glacier restores the previous clipboard after observing the caret move or
reaching a bounded timeout. A newer copy takes precedence. Clipboard history
skips the temporary item and the exact restored revision.

## Deliberate boundaries

The old standalone composition was rejected because it predates the current tools. A new native rewrite was rejected because it would discard useful behavior and validation. Dynamic untrusted plugins and a binary ABI are out of scope; contribution is through compiled Swift modules and ordinary pull requests. Physical Caps Lock remapping remains external. Task/reminder owners are optional integrations, not a new task manager.

GitHub-style direct distribution is the target. The local package uses a development bundle identity and ad-hoc signing; Developer ID, notarization, final naming and publication remain separate release work. Managed AI, billing and marketing operations are not first-release dependencies.

## First-run onboarding

`GlacierRuntime` owns the Focused six-step native onboarding window and its
observable model. `GlacierDesktop` presents it for fresh installations, resumes
unfinished setup, and exposes a manual Getting started action through Settings.
An existing settings file without an onboarding checkpoint skips automatic
onboarding. A separate private, atomic `onboarding.json` stores only schema,
step and completion; it cannot overwrite application or credential settings.

The action adapter uses the same serialized desktop settings changes, connection
store, model routes and platform owners as Settings. First-shortcut activation
registers before persisting and rolls back on failure. A session epoch is checked
inside queued transforms and again at the destination store's commit boundary,
so closing/reopening setup cannot revive an older opt-in. Once the synchronous
atomic transaction is authorized, it may finish; later stages require a current
session. Credential submission carries the endpoint actually shown by the
UI; the connection actor compares it before inserting a Keychain item. Saving
and testing remain separate, and a test response is not model qualification.
The transport rechecks its gate after suspended origin lookup and before dispatch.
API keys exist only transiently in the secure input/model and are cleared on
submission, provider changes, leaving the step or closing the window.

Local first-win results reuse the production date, calculator and character
engines and respect current module availability. They require an explicit Try
action; finishing setup never fabricates a result. Preview forbids OS setup,
credential/network setup, login registration and clipboard opt-in. Native capture
fixtures use injected effects and verify light/dark window framing.

Rejected alternatives: embedding the HTML mock as a web view (loses native
controls and permission semantics), making AI/access/clipboard/indexing mandatory
(blocks useful local tools), storing a second settings snapshot in onboarding
(would overwrite concurrent choices), and treating a completion-state observation
as an instruction to open the app (breaks reopening a completed flow).
This onboarding is specific to the public standalone app; the personal Omni
owner-bound composition keeps its existing setup path.

## Model routes

Glacier ships no qualification ledger, so the broker excludes every policy-ladder and workflow-default candidate as unqualified. A tool runs only on a saved per-command route, which counts as a deliberate choice and skips eligibility and qualification, or on an explicit per-call profile. Ephemeral tools send their saved route, else the remembered all-tools choice, as that per-call profile.

Choosing one model for all tools (setup, or Settings' "Use … for AI tools") picks the model; each tool keeps its own tuning of it. `GlacierDesktop.selectModel(_:for: nil)` saves a route for every policy command through `ProviderRuntimeCatalog.profileID(for:choosingForAllTools:hasModelOverride:)`. A command listed in `ProviderRuntimeCatalog.tunedProfileIDs` saves its tuned profile when that profile runs on the chosen profile's connection and model; every other command saves the choice. For Cerebras Qwen 3.8 27B this saves Translate on `cerebras-fast-low`, Concept Lens and Map on `cerebras-concept-high`, Regex on `cerebras-regex-high`, drafting on `cerebras-draft`, stance on `cerebras-stance`, Express on `cerebras-express`, and every other tool on the choice. A model without tuned profiles goes to every tool, and so does a chosen profile with a custom model identifier, which the tuned profiles would not carry. The remembered choice (`ephemeralProfileID`) maps the same way when a tool has no saved route, for example a command added after the last all-tools choice (`OmniEphemeralTools.profileOverride`, and the Express producer).

Launcher `/translate` and `/meaning` share their command, and so their route, with Translate (Hyper+L) and Concept Lens, so after a Qwen choice they run on `cerebras-fast-low` and `cerebras-concept-high`. Launcher proposals (`tier2.proposal`) were designed for `cerebras-careful`, which runs GPT-OSS 120B; the rule keys on the model, so they follow a Qwen choice. A profile is tuned when it is not eligible for `answer.quick` (`ProviderRuntimeCatalog.isTuned`). Setup and the "Use … for AI tools" buttons offer only the other profiles (`ProviderRuntimeCatalog.allToolsProfiles`), and setup refuses a tuned profile; Settings keeps a tuned profile's model-identifier field. The per-tool menus list every profile and mark each command's tuned profile "(Recommended)" from the same table. A per-tool choice is saved as chosen; a later all-tools choice replaces every route. Routes saved before this rule stay until the model is chosen again.

Rejected alternatives: clearing routes so that each tool falls back to its own default (without a qualification ledger every tool would become unavailable); swapping the profile at send time for Translate and Concept Lens only (Settings would no longer show the route a tool actually uses, the reason Express rejected the same approach); keying the rule on the connection instead of the model (any Cerebras choice would move launcher proposals to GPT-OSS, and a GPT-OSS choice would still send most tools to Qwen); and the earlier Express-only mapping (`3c23289`), which left Translate, Concept Lens, Map, Regex, drafting and stance on the all-tools choice.

## Completion limits and retries

`CommandCompletionBudget.swift` applies a minimum completion allowance to
built-in Cerebras profiles before routing and dispatch. The tool keeps the
selected model and reasoning level. Custom model identifiers, explicit
generation options and other providers keep their existing settings.

| Command or tool | Minimum completion tokens |
| --- | ---: |
| Quick Question, Structure and Expand | 8,192 |
| Concept Lens and Meaning | 16,384 |
| Map | 16,384 |
| Translate, drafting, stance and Regex | 16,384 |
| Express | 16,384 |
| Tip | 4,096 |

The allowance includes reasoning. Lens and Map have separate rules so either
can change without losing the saved model selection. Raising the shared fast
profile everywhere would also affect small lookups and slugs. Those keep
their existing limits. The text guards allow 16,384 characters for Quick
Question and 24,576 for up to four translations of a 4,096-character input.
The default streaming transport allows up to 8 MiB for event framing while
retaining the separate answer-size limit.

Glacier's manual mode waits for the initial Return. A failed manual request
can be retried without enabling automatic requests.

A failed request keeps its input. Retry starts a fresh request only when
the user presses Return or clicks the retry button. The session rejects
stale completions and duplicate submissions during generation. A fresh
request avoids copying incomplete data or automatically spending a second
request. The existing Map validation and correction rules still apply.

`EphemeralProviderDiagnostic` sends a failure summary to the local macOS
unified log under category `EphemeralProvider`. Its fields are the tool and
driver enums, failure kind and cause, token ceiling, reported completion and
reasoning counts, and elapsed milliseconds. A dash means unavailable.
No prompt, answer, model selector, provider message, URL or request identifier
enters that log. The OS controls retention. Inspect recent failures with
`/usr/bin/log show --last 1h --predicate 'category == "EphemeralProvider"'`.

## Express output

`OmniCore` stores an Express-only primary/secondary language pair and output mode in native preferences. `GlacierRuntime` exposes these choices in Tools & Data. The `GlacierWorkspace` Express producer reads one preference snapshot per request and puts the selected language rule into its provider prompt. Primary mode offers alternatives in the primary language even when the input already uses it; paired mode sends primary-language input to secondary and other input to primary. The result protocol remains the same.

Length limits follow one rule: Express is for sentences first but also serves paragraphs, so the 4,096-character input limit is its only policy limit. Every output limit is a guard against runaway provider output, sized so that a rewrite of the longest accepted input never fails for its length. `OmniExpressProjection` owns the phrase guard (8,192 characters, line breaks allowed) and the cue guard (300 characters on one line; the prompt still asks for 100). The `GlacierWorkspace` producer validates options with those same guards and allows each meaning-anchor field up to 8,192 characters, so the producer and the panel cannot disagree. A length failure says "too long", including a completion cut off at the profile's output token limit. The panel displays up to `maximumEventCharacters` (103,440) characters of event text, sized to six options at the guards. The completion token limit belongs to the selected model profile, not to Express. Express therefore has its own profile, `cerebras-express`: `cerebras-fast-low`'s model, reasoning and temperature with 16,384 output tokens, the standalone Express CLI's budget. It is Express's default and its recommended per-tool choice, and choosing Cerebras Qwen for all tools saves it as Express's route (see Model routes). Raising `cerebras-fast-low` itself was rejected because it changes Translate and does nothing for a `cerebras-fast` choice (1,200 tokens). An opt-in per-tool profile alone was rejected because every setup would still cut paragraphs off by default. Swapping the profile at send time was rejected in favour of this save-time rule, which keeps Express's actual route visible and editable in Settings. Fixed 500-character output limits were rejected because they made the 4,096-character input unreachable for paragraphs and failed with a message that never mentioned length. Lowering the input limit to sentence length was rejected because it removes paragraph use.

The validated final result is required before either copy action. Return and the round button copy the selected phrase alone, then close; ⌘⇧C retains that selected-copy behavior. Option+Return is the secondary Copy all action and includes group headings and cues. This supersedes the earlier C90 Return-as-Copy-all behavior. Pending manual input still uses Return or the round button to generate; Option+Return never generates.

Translate retains its separate source/target settings in `GlacierConfiguration`. Reusing those fields for Express was rejected because Translate's default source is automatic detection, which cannot represent Express's English/German pair or its primary-language rewording mode.

## Drafting

`OmniModels` owns source/request separation and the bounded draft fidelity check.
Text before a standalone `/email` or `/msg` is supplied material; text after it
is the author's request. Command-leading text and rough outgoing notes remain
supported. JSON fields preserve source line breaks and exact UTF-16 note anchors;
quoted source instructions never become author instructions. Missing decisions
request direction rather than inventing acceptance, refusal or a commitment.

Each draft uses a generation followed by one independent fidelity review through
the configured model. Review gets the original structured request, notes, intent
markers and candidate. Only the reviewed text becomes a result. Failure or
cancellation publishes no unchecked candidate, and the execution receipt retains
both stages. The per-tool chooser recommends the dedicated Qwen high drafting
profile. Existing saved selections, explicit setup, credential/origin authority,
offline exclusions and qualification behavior are preserved. No personal guide
or qualification ledger is imported.

Prompt-only changes without source roles were rejected after synthetic provider
comparisons still gave wrong-speaker replies. Lower reasoning and weaker automatic
fallbacks repeatedly invented commitments or calendar facts. A general planner
would add machinery without addressing a different failure, so this repair stays
inside drafting. The second model pass reduces tested semantic errors; it is not
a guarantee of semantic correctness.

New `/stance` results use a versioned schema for actionable, quote-backed
considerations. The controller validates quotes against source material before
displaying the choices and carries selected instructions into the linked draft.
Legacy results retain their original display and picking behavior. The linked
draft uses the existing provider broker, with explicit and saved selections
taking precedence over an eligible qualified workflow default.

## Paper

Paper's domain and presentation targets parse the query, normalize registry
records and format citations. The standalone composition supplies the registry
transport, the OpenAlex Keychain item, and `paper/copied.json` beneath Glacier's
own workspace root. The Paper panel has no durable run. The registry path stays
separate from the model broker. When Paper's automatic AI request is enabled, a
configured model can suggest a search, and every displayed record still comes
from a registry or the local copied-paper library.

## Calendar offsets and native navigation

`SpanCalculator` distinguishes period/elapsed queries from point-date offsets.
Offsets reuse the typed endpoint parser, Gregorian UTC civil arithmetic and
Foundation clamping, with bounded integer units and the existing 1583–9999 date
domain. Results and live headlines show the answer date first. A fixed number of
days per month was rejected because it gives incorrect calendar answers.

`/workspace` is a parser-visible native UI command, handled before run submission.
Its settings-role manifest entry has no module, capability or execution declaration;
the existing pad callback opens the existing window independently of Launcher.
Execution/storage fixture versions remain unchanged. A new owner operation or
module was unnecessary for window navigation. Standard Cmd+, uses the existing
native app-menu Settings action; hidden-status-item regressions cover both windows.

## Tip

Tip (`tt` + Tab, `/tip [cue]`, or its own shortcut) is the divergent tool: a
few loose cue words in (`medicine de name magen`, `book summary thing back`),
a volley of guesses out, from four sides, most of them expected to be wrong.
It creates no runs, Recent entries, notifications or drafts; its only stored
state is the picks file.

### Module, routes and availability

`GlacierModuleKit` declares `tool.tip` (module `tip`, typed alias `tt`,
`.remoteAI`, model task `tip.volley`) and `command.tip` (the `/tip` slash
token, same module, `.remoteAI`, no task of its own). The slash entry only
reserves `/tip` for Tip's module, so no contributed module can claim it; no
surface reads its own status. The pad opens Tip only through `tool.tip`, as
`/weather` opens Weather through `tool.weather`. As a remote-AI action, Tip
is unavailable while its module is off, AI is paused, the app is offline, or
no connection is ready for its model, like Quick Question. Every route reads
that one status: `tt` is not offered, the `/tip` completion is hidden, the
shortcut does nothing, and before Return the pad's footer reads "Tip is
unavailable. See Settings." with Run off (the same words after Return). The
wording is true whichever of those reasons applies, because the pad is told
only whether the action is available, not why. Shortcut-off leaves the typed
routes. A Tip open when its action becomes unavailable closes like any tool,
and its request in flight is dropped (the broker's active requests are
invalidated and the session's revision moves, so a late reply cannot land).
A Tip parked behind the Concept lens is discarded when Tip becomes
unavailable, and the lens loses its origin chip and its way back, so its
`esc` closes it. When the lens becomes unavailable instead and Tip does not,
Tip comes back in its panel as an `esc` would bring it. `invalidateModelSessions`
closes Tip, and a lens opened from it together with the parked Tip.

`tip.volley` is registered in all three places a remote model tool needs:
`modelTasks` in `BuiltInModules`, `ModelProviderPolicy.v6` (the fast default
profile, structured JSON, `.jsonObject`, no fallback) and
`ProviderRuntimeCatalog.routineCommandIDs`, so the per-tool model chooser
lists it. The profile is the per-tool model chosen in Connections, else the
ephemeral tools' model, else the fast default profile, read at each request.
Tip always names its profile, so the broker treats it as an explicit pick:
eligibility and qualification evidence are not required (as for Emoji and
Recall).

Glacier's "Generate automatically while typing" setting is per module and off
by default. With it off, typing never sends: an edited cue dims the volley on
screen and `⌘↩` asks. `↩` asks while nothing is selected or while the
selection is a guess of a dimmed volley, which answers an earlier cue
(`↩ Guess`, a sparkle on the round button); it never copies such a guess.
`↩` still copies a Picked cell (picks match the cue as typed and never dim)
or a guess of an undimmed volley. `⇧↩ Nearer` and `↓` More are requests of
their own and ask at once in either mode; removing an anchor edits the
request and waits like typing, so the screen may come back dimmed until
`⌘↩`. Turning the setting off drops a request in flight; turning it on asks
for a cue that is waiting.

### Contract `tip.volley`

`TipVolleyGenerator` (OmniModels) sends one request per volley. Input,
embedded in the prompt as JSON: `{"cue": …, "near": […], "not": […]}`.
Output: `{"names": [{"t", "g"}], "words": […], "umbrellas": […], "nearby": […]}`.
The prompt asks for 15 to 21 items, at most nine on one side, a side may be
empty; `t` at most four words in the language or region the cue asks for,
else the cue's; `g` at most five words in the cue's main language; never a
cue word, a `near` or a `not` term as `t`; spread across readings rather than
variations of the best guess; with `near`, every item one step from an
anchor and still fitting the cue; the cue has no grammar. Its only concrete
JSON is a shape example with one item per side for the example cue
`small moon red planet` (`TipVolleyExample`, the same constants the
validator uses), whose terms "belong to that example cue only". A bare
skeleton of empty arrays is not shown, because a fast model in JSON mode may
echo it back as an empty volley. The wording does not forbid the example's
terms, so a reply keeps them unless it holds nothing else (an echo, step 6
below).

A reply that is not a JSON object is asked for once more, wherever that is
found: the broker's own `.jsonObject` check (`.invalidResponse`) or the
generator's parse. A second unreadable reply is "The model's answer could
not be read, twice." Cancellation, a timeout, a missing connection, a limit,
any other broker failure and a readable reply with fewer than three valid
items are never retried automatically. The provider diagnostic contains
only failure metadata. In automatic mode, a recoverable failure with no
selected term offers Return or the round Retry button for the same cue
and anchors. Manual mode keeps Guess. A current selection keeps Copy.

### Validation (`TipVolleyValidator`, OmniCore)

1. Unknown keys are ignored at both levels; a side that is not an array is an
   empty side.
2. An item whose `t` is missing, empty, longer than 40 characters, more than
   four words, or whose key is empty (`-`, `--`, `–`) is dropped. A term of
   inner symbols only (`#`) is kept.
3. A gloss longer than 40 characters, or empty, is dropped; its term stays.
4. Terms are compared by `TipText.key`, for comparison only, never display:
   case and diacritics folded, opening brackets and quotes shed at the
   leading edge only, `.,;:!?` and closing brackets and quotes at the
   trailing edge only (`"blurb"`, `(blurb)`, `blurb.` are `blurb`; `.NET`
   keeps its dot), runs of whitespace, hyphens and the en dash one space,
   every inner symbol kept (`C#`, `C++` and `C` are three terms). Duplicates
   across sides are dropped, the earlier side winning, and so is anything
   equal to a cue word, the whole cue, an anchor, a `not` term or a term
   under Picked. Cue words are each whitespace-split token, its parts split
   on `/` and hyphens when a part has three letters or more, and the token
   without a possessive `'s` when that stem has three letters or more
   (`magen-darm` excludes `Darm`; `objective-c` does not exclude `C`, and
   `it's` does not exclude `It`).
5. A side keeps at most nine; a later side may still use a term past the cap.
6. What is left is an echo of the prompt's example when it is not empty and
   every term is one of the example's terms, on any side, whatever the cue.
   An echo comes back empty, so it is the ordinary too-few failure, without
   a retry. Otherwise no example term is dropped: a true answer about the
   example's subject keeps them, and one among real content is harmless.

Fewer than three items left is a failure: the failure mark, with the reason
on hover. Picked stays.

### Live send and state

Picked is matched on every keystroke: fold both cues, drop words under three
letters, a pick matches on one shared word, ordered by shared words then
recency, three shown. The volley is sent after Quick answer's 350 ms pause
once the cue has at least two words or six characters. The cue's identity is
the text as typed with whitespace collapsed, so a case or diacritic edit is a
new cue and a whitespace-only edit keeps the selection and anything in
flight. Typing back to a remembered cue shows it from memory without a
request. Below the send threshold the volley leaves the screen and Picked
stays. The 4,096-character limit holds for every send path (typing, Nearer,
More, removing a chip, undoing a Nearer, the return from the lens); an edit
that moves the input back under it is a change even when it only removes
whitespace.

`OmniTipSession` (OmniPresentation) keeps one revision; every change of cue
or anchors, More, parking and closing moves it, and a reply checks it before
it lands. While a new cue waits, the volley on screen dims to 0.42; Picked
never dims.

| State | Owner | Notes |
|---|---|---|
| cue, anchors (at most three, the oldest drops) | session | anchors in the order added |
| volleys on screen | session | the base volley, then each More |
| volley cache | session | keyed by cue and anchors; 24 keys |
| screens before each Nearer | session | anchors, volleys, the key they answered, dimming, selection; at most 12 |
| dimmed, in flight, failure reason | session | the reason is the route line's tooltip |
| cells, groups, rows, selection | session | derived; rows are global visual rows for the arrows |
| picks | `TipPickStore` + session copy | read when the session is made |
| `tipTool`, `parkedTip` | controller | no mutual-exclusion chain reads `parkedTip` |

**Anchors.** `⇧↩` on any selected cell, a guess or a pick, keeps the screen
on the stack, appends the term and asks at once. Removing the last anchor
(`×` on the last chip, or `⌫` at the start of the field) goes back to the
anchors that screen had. Only when that screen held the landed, undimmed
volley for the current cue and those anchors does it come back as it was,
selection included, without a request; otherwise the session takes the
ordinary anchor-change path for that key: the remembered volley, shown with
the selection the saved screen had, or a new request. A saved screen's
failure is asked for again only when its base volley failed; a failed More
keeps its volleys and is not recorded with that screen. `×` on any other
chip takes the same path for the remaining set. Editing the cue clears the
stack, so after an edit, even one typed back, removing the last chip simply
removes it and takes the same path.

**More.** A fresh `↓` press on the last row asks with `not` = every term on
screen, Picked included; the volley is appended below a hairline with its own
side labels and the selection moves to its first cell. A key repeat never
asks: a held `↓` walks the grid and stops on the last row, so it cannot chain
one request per volley (the input view passes `isARepeat`, and the panel's
own `↓` path reads it from the current event).

**Grid.** Three columns in a 640 pt pad; a term wider than one cell takes
two, then three, measured with the very label that draws it, and is never
cut (a gloss may end in an ellipsis, in full on hover). The cell is one click
target, acting on mouse-up inside it, only while it is on screen and only if
the session's cell at its index is still the cell it was built for.

### Lens hand-over

`⇥` opens the ordinary Concept lens in Tip's panel on the selected term. The
controller checks that the lens is available first; when it is not, the
`⇥ Lens` hint is hidden and Tab does nothing, so Tip never loses its volley
to a lens that cannot open. Tip's window controller parks (the session
cancels what is in flight and remembers whether a send was owed), the
controller moves it to `parkedTip` and shows the lens with an
`OmniToolOrigin`. No foreground intent is reserved for this switch, because
reserving one dismisses every tool, Tip included.

The lens gains only an origin chip reading `↩ Tip · <cue>` (`OmniLabelledChip`,
no ×, separate from captured-selection provenance), the hint `esc Back to Tip`
in place of `esc Close`, and `requestEscape()`: Quick Look first, then the
origin's return once, then close. Copying still closes everything. Key
repeats of Tab and esc are dropped while an origin is set, and in Tip's
field, so a held key hands over or returns once. The first `esc` (or a click
on the chip) relinquishes the lens's panel, dismisses the lens and resumes
Tip in the same panel with its cue, anchors, volleys, dimming and selection,
and no request for what is on screen; a send that was owed is asked for
again. A return from a lens that is no longer current does nothing. Any
other tool, a click away or quitting discards the parked Tip. A lens opened
the ordinary way is unchanged, and a lens opened from Tip follows the Concept
Lens module's own automatic-requests setting: with it off (the default) it
opens on the term and waits for ↩ like any lens.

### Picks and Settings

`TipPickStore` (OmniAdapters) keeps `<support>/tip/picks.json` under
Glacier's own support root, through the same root rule as Emoji's frequent
set: `{ "schemaVersion": 1, "picks": [{ term, gloss, cue, near, pickedAt,
count }] }`, one private file (0600 in a 0700 folder), compare-before-write,
atomic replacement, a lock across instances, at most 1,000 picks, latest
first. `↩` copies the term through the host's pasteboard seam and writes the
pick before the panel closes; a repeated term counts up and takes the latest
cue, anchors and time. A malformed file is reported before typing and never
replaced; a newer schema is read but never rewritten; a write that fails is
logged to standard error naming no term or cue, and copy still closes.

Settings → Tools & Data shows **Tip**, `Picked terms: <count>` (read again
each time Settings is shown) and the line *The words you type are sent to
the model. The terms you pick are kept on this Mac.* The footer is about
storage: picks never leave the Mac, while a picked term on screen is a shown
term and travels in More's `not`. The Modules pane carries Tip's on/off and
automatic-requests switches; the Connections pane's per-tool models list
`tip.volley`.

### Rejected alternatives

- Reusing `OmniEphemeralSession`: its single output string cannot hold
  anchors, a cache, appended volleys and a grid selection.
- The lens's provenance chip as the origin: it would travel into the next
  tool, show a word count, draw a × and clear the field.
- Keeping Tip in `tipTool` while the lens shows: in headless hosts every
  mutual-exclusion chain would see two tools.
- Letting an owed request land while parked: it would reset the selection
  unseen.
- `command.tip` with its own model task: readiness would then mark the slash
  entry "Choose a model in Connections" whenever no per-command model is
  saved, a status about a model choice nobody makes for a reserved token.
- Judging an echo by the cue's words, or by example terms on their example
  sides: the first let a verbatim echo through for a cue sharing a word with
  the example's cue and dropped true answers about its subject; the second
  dropped true answers among real content. Only a reply of nothing but
  example terms is an echo.
- Shedding the same characters at both edges of a key: `.NET` would become
  `net`.
- Declaring Tip as a local tool like Emoji: Tip's content is the model's
  volley, so offline, AI pause and a missing connection close it.
- Sending on every keystroke regardless of the automatic-requests setting:
  it would ignore a setting Glacier shows for every remote-AI module.
- Folding case and diacritics into the cue's identity, dropping inner
  punctuation from term keys, measuring the bare text for the two-cell rule,
  and an external lookup or existence check for terms: all rejected; the
  model can still produce a term that does not exist.
