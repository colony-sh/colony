# An agent-first browser for Colony

Researched 2026-11-16. Release cadences, build requirements and protocol surfaces change quickly, so each such claim carries the date it was checked.

## Summary

Don't fork Chromium yet. Everything Colony needs for a first agent browser can be reached from outside the engine. The plan:

- **The binary.** Run a pinned, unmodified Chrome for Testing or Chromium build inside the agent's Podman container.
- **The driver.** A Rust driver in `colonyd` talks the Chrome DevTools Protocol (CDP) over a pipe.
- **The agent's view.** The agent sees the accessibility tree, and each element has a reference.
- **The network boundary.** Enforcement stays where Colony already put it: the container's network namespace plus the allowlist proxy.
- **The log.** Navigations, downloads and form posts become ordinary events.
- **Sharing a tab.** A human and an agent share a tab through Colony's claims, not through anything inside the browser.

Defer a fork until there is a feature the protocols cannot reach. The likely first one is an in-page "agent is driving" control the human can see and interrupt. Even then, carry it as a small Brave-style set of `chromium_src` overrides, not a broad patch set. Chromium now ships a stable milestone every two weeks, so every patch has a real ongoing cost.

## Options for building on Chromium

| Approach | What you can change | Rebase cadence and cost | Build requirements | Who does this |
|---|---|---|---|---|
| No fork: CDP, WebDriver BiDi, extensions | Only what the protocols and extension APIs expose. No engine or browser UI changes. | No rebase. You pin a binary and track protocol changes. Many useful CDP domains are marked experimental. | None. Download versioned binaries. | Playwright MCP, chrome-devtools-mcp, Stagehand |
| CEF (Chromium Embedded Framework) | Embed a browser in your own native window and handle requests, navigations and downloads through CEF's API. Engine internals need CEF's own patching. | New CEF branch on every other Chromium milestone, about every 4 weeks. Extended and LTS branches live longer. | Prebuilt binaries per branch, or a full Chromium build. | Many desktop apps. Rust bindings exist in `tauri-apps/cef-rs`. |
| Content API embedder (content_shell style) | The whole browser process, including network and navigation hooks and your own UI. You lose everything in `//chrome`: extensions, autofill, Safe Browsing, Chrome's agent framework. | In-tree build that tracks Chromium milestones. `//content/public` is a boundary, not a frozen API. | Full Chromium build. | Electron, CEF, Android WebView |
| Electron | App logic in JS/Node on top of Electron's own Chromium patches | 8-week major cadence. Three majors supported. | None if you consume releases | VS Code and similar |
| Full fork with a patch set | Anything | Rebase on every milestone (now every 2 weeks), or ride Extended Stable (8 weeks). Brave carries thousands of files of changes. | Full Chromium build | Brave, Comet, Dia, Atlas |
| New engine | Everything, but you write it | No upstream to rebase, and no web-compatibility inheritance | Small | Lightpanda |

### Release cadence

Chrome moved from a four-week cycle to a two-week cycle starting with Chrome 153 on September 8, 2026 ([Chrome for Developers, March 3, 2026](https://developer.chrome.com/blog/chrome-two-week-release)). The Chromium release doc now says "Chrome ships a new milestone (major version) to the stable channel every two weeks", with weekly security refreshes. That text was updated 2026-08-26 ([release_cycle.md](https://chromium.googlesource.com/chromium/src/+/main/docs/process/release_cycle.md); commit date read from the GitHub mirror).

Extended Stable keeps an eight-week cycle "for enterprise administrators and Chromium embedders" ([same blog](https://developer.chrome.com/blog/chrome-two-week-release)). The release doc warns that complex security fixes "may not be viable to backport" to Extended Stable. It recommends stable for teams where security is a primary concern ([release_cycle.md](https://chromium.googlesource.com/chromium/src/+/main/docs/process/release_cycle.md)).

For a fork, this is the key cost figure. A fork that rides Extended Stable rebases six or seven times a year. It also lags on security fixes that cannot be backported.

### Full fork: how Brave does it

Brave's guidance ranks the ways to change Chromium from best to worst ([patching_and_chromium_src.md](https://github.com/brave/brave-core/blob/master/docs/patching_and_chromium_src.md)):

1. **Code in `src/brave`.** Put the change in Brave's own code where you can.
2. **`chromium_src` overrides.** The contents of `src/brave/chromium_src` are "prioritized over upstream files during compilation". An `#include` of a Chromium header, or compiling a Chromium `.cc`, picks up the Brave file at the same path if one exists.
3. **Preprocessor tricks inside overrides.** Rename an upstream function with a `#define`, wrap it, inject a macro at the end of a class's `public:` section, or make a method `virtual`. All of this happens without editing the upstream file.
4. **Direct `.patch` files.** These live in `src/brave/patches` and are generated with `pnpm run update_patches`. The aim is for them to be "trivial changes, and not nested logic changes".

The same document warns against copying whole upstream files. It names Electron as the example of how that "makes rebasing much harder". GN and mojom files have their own override conventions too, such as `[BraveExtend]` and `[BraveAdd]` attributes on mojom.

On 2026-11-16, brave-core `master` held 1,376 `.patch` files and 2,037 files under `chromium_src/` (counted from the [brave-core](https://github.com/brave/brave-core) git tree via the GitHub API). That is the scale of a product browser fork.

### Full fork: how Electron carries patches

Electron keeps per-project patch directories (`patches/chromium/`, `patches/node/`, `patches/v8/`). An ordered `.patches` file in each is applied like "a series of git commits", and `git-import-patches` and `git-export-patches` move between the files and a checkout ([Electron patches doc](https://www.electronjs.org/docs/latest/development/patches)). Its rules:

- "Every patch in Electron is a maintenance burden."
- Each patch must state why it exists, in one of three categories: temporary and headed upstream, an Electron-specific build fix, or fundamentally incompatible with upstream.

On 2026-11-16, `patches/chromium/.patches` listed 146 patches, against Chromium 160.0.8165.0 in Electron's `DEPS` ([electron/electron](https://github.com/electron/electron/tree/main/patches/chromium)).

Electron ships a major every 8 weeks, alongside every other Chromium release, and supports the latest three stable majors ([Electron timelines](https://www.electronjs.org/docs/latest/tutorial/electron-timelines)).

### Content API and CEF

`//content` is "the core code needed to render a page using a multi-process sandboxed browser". It deliberately excludes extensions, autofill, Safe Browsing and similar features, which live in `//chrome` ([content/README.md](https://chromium.googlesource.com/chromium/src/+/main/content/README.md)). `content_shell` is the minimal browser built on it.

The embedder interface, `//content/public`, is described as a boundary that "isolate[s] developers working on Chrome from inner workings of content" ([content/public/README.md](https://chromium.googlesource.com/chromium/src/+/main/content/public/README.md)). It makes no cross-version stability promise. Embedders get the hooks an agent browser would want in `ContentBrowserClient`:

- `WillCreateURLLoaderFactory` to intercept subresource loads
- `CreateThrottlesForNavigation` and `CreateURLLoaderThrottles`
- `ConfigureNetworkContextParams`

All are in [content_browser_client.h](https://source.chromium.org/chromium/chromium/src/+/main:content/public/browser/content_browser_client.h). This is the layer where an in-browser network policy would sit.

CEF wraps this layer. As of this date ([CEF branches and building](https://chromiumembedded.github.io/cef/branches_and_building)):

- **Branches.** A branch for "every other Chromium milestone branch starting with M152", with about 2 weeks of fixes each. An Extended branch every fourth milestone, about 8 weeks. An LTS branch every 12th milestone from M160, about 9 months.
- **API.** Frozen within a branch.
- **Builds.** At least 8 GB RAM. Prebuilt binaries are produced per branch.
- **Current branches.** M158 beta, M156 extended and M150 LTS.

### Building Chromium (as of 2026-11-16)

On Linux ([linux/build_instructions.md](https://chromium.googlesource.com/chromium/src/+/main/docs/linux/build_instructions.md)):

- **Hardware.** An x86-64 machine with at least 8 GB RAM; "more than 16GB is highly recommended". At least 100 GB free disk.
- **Toolchain.** Clang is the only supported compiler and libc++ the only supported STL. The build uses Siso and GN.
- **Checkout.** About 30 minutes "on even a fast connection".
- **Speed.** Remote execution over REAPI is the main speedup the docs recommend.

On macOS ([mac_build_instructions.md](https://chromium.googlesource.com/chromium/src/+/main/docs/mac_build_instructions.md)) you also need Xcode with the official macOS SDK version and an APFS volume.

The docs give no headline clean-build time. A fork therefore means a build machine, or remote execution, kept current every milestone.

### No fork

Two facts make the no-fork path workable today.

**Headless is the real browser.** Since Chrome 112, headless mode "creates, but doesn't display, any platform windows". The old separate implementation is now the standalone `chrome-headless-shell` ([Chrome headless](https://developer.chrome.com/docs/chromium/headless)).

**Chrome for Testing exists for automation.** It ships versioned binaries for every release and has no auto-update ([Chrome for Testing](https://developer.chrome.com/blog/chrome-for-testing)). Branded Chrome is closing doors to automation:

- Since Chrome 136, it ignores `--remote-debugging-port` and `--remote-debugging-pipe` on the default profile directory ([Chrome blog, March 17, 2025](https://developer.chrome.com/blog/remote-debugging-port)).
- Since Chrome 137, it ignores `--load-extension` ([chromium-extensions PSA](https://groups.google.com/a/chromium.org/g/chromium-extensions/c/1-g8EFx2BBY/m/S0ET5wPjCAAJ)).

Both still work in Chromium and Chrome for Testing. Colony should ship one of those, not depend on the user's Chrome.

## Agent-first capabilities: source change or not

CDP references are to the protocol JSON at the 2026-11-14 roll ([devtools-protocol](https://github.com/ChromeDevTools/devtools-protocol/blob/master/json/browser_protocol.json); browsable at [chromedevtools.github.io](https://chromedevtools.github.io/devtools-protocol/)). BiDi references are to the [editor's draft](https://w3c.github.io/webdriver-bidi/) fetched 2026-11-16.

| Capability | Without a fork? | How | What source access would add |
|---|---|---|---|
| Accessibility tree as the agent's main view, with stable element refs | Yes | CDP `Accessibility.getFullAXTree`, `queryAXTree` and `nodesUpdated`. Each `AXNode` carries a `backendDOMNodeId`, a DOM id that lives as long as the node. The whole domain is marked experimental. BiDi `browsingContext.locateNodes` accepts an `accessibility` locator by role and name. Playwright MCP already gives models a11y snapshots with refs ([playwright-mcp](https://github.com/microsoft/playwright-mcp)). | Little. Chromium's own agent extractor (below) is already exposed as experimental `Page.getAnnotatedPageContent`. |
| Deterministic page snapshots | Mostly | `DOMSnapshot.captureSnapshot` (DOM, layout, styles), `Page.captureSnapshot` (MHTML), `Emulation.setVirtualTimePolicy`, and `HeadlessExperimental.beginFrame` with `enableBeginFrameControl`. Network can be replayed with `Fetch.fulfillRequest`. | Freezing sources of nondeterminism that virtual time misses. Not needed for a first version. |
| Input that does not depend on window focus or visibility | Yes | `Input.dispatchMouseEvent` and `Input.insertText` go to the page, not the OS. `Emulation.setFocusEmulationEnabled` makes a page act as focused. Turn off background throttling with the switches Puppeteer passes by default: `--disable-background-timer-throttling`, `--disable-renderer-backgrounding`, `--disable-backgrounding-occluded-windows` ([ChromeLauncher.ts](https://github.com/puppeteer/puppeteer/blob/main/packages/puppeteer-core/src/node/ChromeLauncher.ts)). | Routing agent input along its own path, as Chromium's renderer-side actor tools do. Worth it only if CDP input proves unreliable. |
| A human and an agent sharing one live tab, with handoff | Partly | Since Chrome 63, several CDP clients can attach to one tab at once ([DevTools 63](https://developer.chrome.com/blog/new-in-devtools-63)). The human watches through `Page.startScreencast` or BiDi `browsingContext.startScreencast` and types through the same input commands. Nothing in the browser decides who is driving. Colony's claims do that. | UI inside the browser: an agent cursor, blocking human input mid-action, a "take over" button. Chrome builds this in `//chrome` for its own agent. This is the first patch worth carrying if Colony ever shows Chromium's own window. |
| Per-agent profile and storage isolation | Yes | A fresh `--user-data-dir` per run, inside the container layer. Within one browser, CDP `Target.createBrowserContext` ("similar to an incognito profile but you can have more than one") or BiDi `browser.createUserContext`. | Nothing. |
| Network allowlist in the network service versus an outside proxy | Yes, outside | The container's network namespace plus Colony's proxy is the boundary. In-browser options are weaker. CDP `Fetch` interception only works while a client holds it. Playwright MCP says its own `--allowed-origins` "does not serve as a security boundary". Per-context `proxyServer` on `createBrowserContext` is experimental. The `URLBlocklist` policy stops page loads but "does not apply to in-page JavaScript URLs with dynamically loaded data" such as XHR ([URLBlocklist.yaml](https://source.chromium.org/chromium/chromium/src/+/main:components/policy/resources/templates/policy_definitions/Miscellaneous/URLBlocklist.yaml)). | Enforcement through `WillCreateURLLoaderFactory` and `ConfigureNetworkContextParams`, with denials raised as events. Defense in depth only. The container must stay the boundary. |
| Navigations, downloads and form submissions as events | Yes | Navigations: CDP `Page.frameNavigated`, `navigatedWithinDocument`, `frameRequestedNavigation`, and BiDi `navigationStarted`, `navigationCommitted` and `historyUpdated`. Downloads: CDP `Browser.setDownloadBehavior` with `eventsEnabled`, `downloadWillBegin` and `downloadProgress`, and BiDi `downloadWillBegin` and `downloadEnd`. Form posts have no dedicated event. Infer them from `Fetch.requestPaused` (document request, POST), or from a `submit` listener injected into an isolated world with `Page.addScriptToEvaluateOnNewDocument`. | A native form-submission signal. Not needed. |
| Content provenance, so page text cannot pass as instructions | No browser can guarantee this | The browser can only label and filter. `AXNode.frameId` attributes text to a frame and so to an origin. Chromium's in-engine extractor redacts cross-site and cross-origin iframes (`RedactedFrameMetadata` in [ai_page_content.mojom](https://source.chromium.org/chromium/chromium/src/+/main:third_party/blink/public/mojom/content_extraction/ai_page_content.mojom)). The real defense lives in the harness: a data envelope, narrow grants, and approval on consequential actions. | Per-node origin labels in the agent view. The experimental `Page.getAnnotatedPageContent` may already cover this. Check it before patching. |
| Headless and headed against the same session | Yes, across restarts | Since Chrome 112 they are one browser, so the same `--user-data-dir` opens either way. A live headless session can be watched through screencast. | Flipping a running browser between headless and headed. Not documented as supported. Unverified whether it needs source changes. |

## Prior art

**OpenAI ChatGPT Atlas (OWL).** OpenAI's engineering post on OWL ("OpenAI's Web Layer"), at [openai.com/index/building-chatgpt-atlas](https://openai.com/index/building-chatgpt-atlas/), refused automated fetches. The details below come from secondary coverage of that post and are **unverified against the primary source**:

- Chromium's browser process runs outside the Atlas app process, as an OWL "host". The SwiftUI and AppKit client drives it over Mojo, using OpenAI-written Swift bindings.
- Rendering crosses the process boundary by layer hosting.
- OWL ships to most engineers as a prebuilt binary, so they never build Chromium.
- Agent-generated input goes to the renderer, not through the browser layer.
- Logged-out agent sessions get an in-memory, discarded storage partition.

If the post confirms this, Atlas is the strongest argument for treating Chromium as a separate process behind a narrow interface. Its engine patches are kept small, and the product lives above them.

From OpenAI's own help pages (also not fetched directly; seen via search results on 2026-11-16, so also unverified):

- Agent mode cannot download files or install extensions.
- A logged-out mode skips existing cookies ([Atlas release notes](https://help.openai.com/en/articles/12591856-chatgpt-atlas-release-notes); [hardening post](https://openai.com/index/hardening-atlas-against-prompt-injection/)).

**Perplexity Comet.** Perplexity's help center calls Comet "a Chromium-based browser" with "support for most Chrome extensions" ([Getting started with Comet](https://www.perplexity.ai/help-center/en/articles/11172798-getting-started-with-comet)). Its prompt-injection post (October 22, 2025) describes four layers ([Mitigating prompt injection in Comet](https://www.perplexity.ai/hub/blog/mitigating-prompt-injection-in-comet)):

1. Real-time classification of retrieved content, running "in parallel with Comet's reasoning pipeline"
2. Structured prompting in which "external content is demarcated as untrusted"
3. User confirmation for sensitive actions
4. Notifications

Perplexity publishes nothing about engine changes. All of its stated defenses sit above the engine ([Security from day one, February 20, 2026](https://www.perplexity.ai/hub/blog/how-we-built-security-into-comet-from-day-one)).

**The Browser Company, Dia.** The company's letter of May 26, 2025 says "Arc isn't just a Chromium fork. It runs on custom infrastructure we call ADK — the Arc Development Kit". ADK "lets ex-iOS engineers prototype native browser UI quickly, without touching C++", and "ADK is also the foundation of Dia" ([Letter to Arc members](https://browsercompany.substack.com/p/letter-to-arc-members-2025)). Same pattern as Atlas: a native shell over Chromium, with an internal layer that keeps most engineers out of C++. No first-party description of Dia's engine-level changes or agent architecture was found.

**Lightpanda.** A browser written from scratch in Zig: "Not a Chromium fork". It uses V8 for JavaScript, html5ever and libcurl, and has "No graphical rendering engine" ([lightpanda-io/browser](https://github.com/lightpanda-io/browser)). It speaks CDP, so Puppeteer connects unchanged, plus WebDriver BiDi, and it has a built-in MCP server. It claims "16x lighter and 9x faster than Chromium" on its own benchmark. Distribution is nightly builds, the license is AGPL-3.0, and telemetry is on by default. Being CDP-compatible matters for Colony: one driver could target Chromium or Lightpanda.

**Browserbase, Stagehand.** Stagehand gives agents `act`, `extract` and `observe`. It uses "hybrid accessibility-tree trimming" for page context, and `observe()` returns real selectors "so credentials never reach the model" ([browserbase/stagehand](https://github.com/browserbase/stagehand)). It now presents itself as its own driver that "runs as an extension next to the browser", not as a Playwright layer. Nothing changes in the engine.

**Playwright MCP.** The model gets "structured accessibility snapshots, bypassing the need for screenshots". Actions take an element ref from the snapshot, and vision mode with coordinates is opt-in. `--isolated` keeps the profile in memory. Origin allow and block lists exist but are explicitly "not a security boundary", and the README says plainly that "Playwright MCP is **not** a security boundary" ([microsoft/playwright-mcp](https://github.com/microsoft/playwright-mcp)). It can attach to an existing browser over CDP or through an extension. This is the closest existing model for Colony's agent view.

**Chrome's own agent work.** Chromium now carries an in-tree agent framework:

- **`//chrome/browser/actor`.** `ActorKeyedService`, `ActorTask`, `ExecutionEngine` and `ToolController`, wired to the Gemini UI in `//chrome/browser/glic` ([chrome/browser/actor](https://source.chromium.org/chromium/chromium/src/+/main:chrome/browser/actor/)).
- **Renderer-side tools.** Click, type, scroll, select, drag, and a page-stability monitor ([chrome/renderer/actor](https://source.chromium.org/chromium/chromium/src/+/main:chrome/renderer/actor/)).
- **A page extractor in Blink.** `AIPageContentAgent` builds "AnnotatedPageContent" with geometry, interaction info and redaction of cross-site iframes ([content_extraction](https://source.chromium.org/chromium/chromium/src/+/main:third_party/blink/renderer/modules/content_extraction/)).

CDP now exposes experimental `Page.getAnnotatedPageContent` and a `WebMCP` domain. Through that domain a client can list and invoke tools that pages register with WebMCP's `document.modelContext.registerTool` ([webmachinelearning/webmcp](https://github.com/webmachinelearning/webmcp), a draft first published August 13, 2025).

Google's security design (December 8, 2025) describes several layers ([Architecting security for agentic capabilities in Chrome](https://blog.google/security/architecting-security-for-agentic/)):

- **User Alignment Critic.** A separate model that sees "only metadata about the proposed action".
- **Agent Origin Sets.** These split origins into read-only and read-writable. Only the read-writable set is implemented initially.
- **A page-content classifier.**
- **Confirmations.** Required for sensitive sites, password-manager sign-in, and consequential actions.

Chrome's [`chrome.debugger`](https://developer.chrome.com/docs/extensions/reference/api/debugger) gives extensions 26 CDP domains, including Accessibility, Input, Fetch and Target. The [Prompt API](https://developer.chrome.com/docs/ai/prompt-api) runs Gemini Nano on the device (extensions from Chrome 138, the web from Chrome 148). It needs 22 GB free disk and more than 4 GB VRAM, or 16 GB RAM, per that page (updated October 21, 2026). It is Chrome-only and not part of Chromium's open build, so it is not a building block for Colony.

What they changed in the engine versus on top:

- **Chrome** changed the engine: the actor framework and the Blink extractor.
- **Atlas and Dia** appear to keep engine patches small behind a native host layer.
- **Comet** documents only defenses above the engine.
- **Lightpanda** replaced the engine.
- **Stagehand and Playwright MCP** change nothing.

## Recommendation for Colony

**Build first (no fork).**

1. **Ship a pinned browser.** Chrome for Testing or a Chromium snapshot, pinned in Colony's own config. Update it on the Extended Stable rhythm (8 weeks) unless a security fix lands sooner. The Linux build runs inside the agent's container image.
2. **One browser per agent run, inside the run's container.**
   - Launch with `--headless`, `--remote-debugging-pipe`, and a `--user-data-dir` inside the container layer, so discarding the layer discards the profile.
   - Set `--proxy-server` to Colony's allowlist proxy.
   - The container's network namespace reaches only the proxy. That makes `Container.net` the real allowlist, whatever the browser does.
   - This copies Atlas's logged-out agent sessions and Chrome's Agent Origin Sets, using primitives Colony already has.
3. **Write a Rust CDP driver in `colonyd`, not an MCP server bolted on the side.** It offers the agent a small tool set:
   - `snapshot`: the accessibility tree with refs built from `backendDOMNodeId` plus a document generation, so a stale ref fails loudly
   - `act(ref, ...)`
   - `navigate`
   - `extract`
   - `screenshot`, behind a separate capability

   Copy Playwright MCP's snapshot shape so existing agent prompts transfer. Speak BiDi where it covers the need, because Lightpanda and Firefox speak it too, but expect to need CDP for the accessibility tree and downloads.
4. **Give the browser addresses.** For example `colony://buildbox/container/c7/tab/2`. This needs either a `Tab` target under `Scope::Container` or a new `Scope::Browser`.
5. **Map browser activity onto the log as events.**
   - Proposed new kinds: `TabOpened`, `Navigated { tab, url, origin, cause }`, `DownloadStarted` and `DownloadFinished` (the file lands in the container layer and is committed like any other write), and `FormSubmitted { tab, origin, action, method }`. Field contents are never logged, matching `InputProvided`.
   - Proxy denials become `NetworkDenied { host }`.
   - Snapshots are outputs referenced by address, so a report can cite "the page as the agent saw it" as evidence.
6. **Treat consequential browser actions as proposed commands.** A form POST to a new origin, a download, or a navigation outside the run's origin set goes through `CommandProposed` and `ApprovalRequested`. This is Colony's version of the confirmations Chrome, Comet and Atlas all use.
7. **Mark provenance in the harness.** Everything the driver returns from a page goes into a data envelope with its frame's origin and its address. The agent's instructions come only from the brief and the charter. This does not solve prompt injection, and no vendor claims to have. The grants are the backstop, as `rules.md` already says for charters.
8. **Share tabs with claims.** The human watches a tab through screencast in a viewport and takes over by claiming the tab. A human preempts an agent (rule 11), and the agent gets `ClaimPreempted` with a reason. No browser change is needed.

**Defer.**

- A visible, headed Chromium window inside Colony's own UI. On a Mac, containers run in a VM, so the human sees the screencast anyway.
- Live switching between headless and headed.
- Lightpanda as a cheap read-only fetcher. It slots in later behind the same CDP driver.
- Deterministic replay with virtual time.
- Any in-browser network policy.

**Patches worth carrying, if and when Colony embeds a browser the human uses directly.** Use Brave's method (overrides over patches) and Electron's rule (every patch states its reason). In order:

1. An "agent is driving" overlay that blocks human input during an action and offers takeover. Model it on Chrome's actor UI, which lives in `//chrome`, so a CEF or Content-only embedder would have to build its own.
2. Raising network-service denials and form submissions as first-class events through the `ContentBrowserClient` hooks, as defense in depth behind the container.
3. Per-node origin labels in the agent view, if the experimental `Page.getAnnotatedPageContent` does not already cover it.

For embedding, prefer Chromium as a separate process with a narrow interface, as Atlas reportedly does (unverified) and as CEF allows, over linking the engine into the Rust app.

## Open questions

- **Which binary?** Chrome for Testing is built for automation but warns it "should only be used to consume trustworthy content". Chromium snapshots have no such caveat but are not mapped to Chrome releases. Agents will browse untrusted content, so this is a policy choice to make before shipping.
- **Experimental CDP domains.** The Accessibility domain, `getAnnotatedPageContent` and per-context proxies are all marked experimental. How much churn does a two-week cadence bring? Pinning hides it until each update.
- **Moving a profile across operating systems.** Can a profile created in a Linux container be opened by a headed browser on the macOS host? Cookie encryption differs by platform. This decides whether "the same session, headed" is possible at all, or whether the human only ever sees screencast.
- **Lightpanda's license.** Lightpanda is AGPL-3.0. Running it unmodified as a separate process is probably fine, but that needs a check before bundling.
- **Logged-in browsing.** Should an agent ever browse logged in? Atlas and Chrome both treat it as the high-risk mode. A Colony grant for "this run may use these cookies for these origins" would be a new kind of need.
- **The address scheme.** Do tabs live under a container or under the session? A tab outlives no container, but a human might want to keep watching a tab after the run ends.

## Sources

Fetched 2026-11-16 unless noted.

- Chromium: [release_cycle.md](https://chromium.googlesource.com/chromium/src/+/main/docs/process/release_cycle.md), [linux build instructions](https://chromium.googlesource.com/chromium/src/+/main/docs/linux/build_instructions.md), [mac build instructions](https://chromium.googlesource.com/chromium/src/+/main/docs/mac_build_instructions.md), [content/README.md](https://chromium.googlesource.com/chromium/src/+/main/content/README.md), [content/public/README.md](https://chromium.googlesource.com/chromium/src/+/main/content/public/README.md), [content_browser_client.h](https://source.chromium.org/chromium/chromium/src/+/main:content/public/browser/content_browser_client.h), [URLBlocklist.yaml](https://source.chromium.org/chromium/chromium/src/+/main:components/policy/resources/templates/policy_definitions/Miscellaneous/URLBlocklist.yaml), [chrome/browser/actor](https://source.chromium.org/chromium/chromium/src/+/main:chrome/browser/actor/), [chrome/renderer/actor](https://source.chromium.org/chromium/chromium/src/+/main:chrome/renderer/actor/), [ai_page_content.mojom](https://source.chromium.org/chromium/chromium/src/+/main:third_party/blink/public/mojom/content_extraction/ai_page_content.mojom). The googlesource pages returned 503 during research and were read from the [chromium/chromium GitHub mirror](https://github.com/chromium/chromium).
- Chrome for Developers: [two-week release cycle](https://developer.chrome.com/blog/chrome-two-week-release) (March 3, 2026), [headless](https://developer.chrome.com/docs/chromium/headless), [Chrome for Testing](https://developer.chrome.com/blog/chrome-for-testing), [remote debugging port change](https://developer.chrome.com/blog/remote-debugging-port) (March 17, 2025), [DevTools 63 multi-client](https://developer.chrome.com/blog/new-in-devtools-63), [chrome.debugger](https://developer.chrome.com/docs/extensions/reference/api/debugger), [Prompt API](https://developer.chrome.com/docs/ai/prompt-api), [--load-extension PSA](https://groups.google.com/a/chromium.org/g/chromium-extensions/c/1-g8EFx2BBY/m/S0ET5wPjCAAJ)
- Google: [Architecting security for agentic capabilities in Chrome](https://blog.google/security/architecting-security-for-agentic/) (December 8, 2025)
- Protocols: [CDP protocol JSON](https://github.com/ChromeDevTools/devtools-protocol/blob/master/json/browser_protocol.json) (roll of 2026-11-14), [CDP docs](https://chromedevtools.github.io/devtools-protocol/), [WebDriver BiDi editor's draft](https://w3c.github.io/webdriver-bidi/), [WebMCP](https://github.com/webmachinelearning/webmcp)
- Brave: [patching_and_chromium_src.md](https://github.com/brave/brave-core/blob/master/docs/patching_and_chromium_src.md), [brave-core](https://github.com/brave/brave-core)
- Electron: [patches](https://www.electronjs.org/docs/latest/development/patches), [timelines](https://www.electronjs.org/docs/latest/tutorial/electron-timelines), [patches/chromium](https://github.com/electron/electron/tree/main/patches/chromium)
- CEF: [branches and building](https://chromiumembedded.github.io/cef/branches_and_building), [tauri-apps/cef-rs](https://github.com/tauri-apps/cef-rs)
- Puppeteer: [ChromeLauncher.ts](https://github.com/puppeteer/puppeteer/blob/main/packages/puppeteer-core/src/node/ChromeLauncher.ts)
- OpenAI (not fetched; details unverified): [Building ChatGPT Atlas / OWL](https://openai.com/index/building-chatgpt-atlas/), [Hardening Atlas against prompt injection](https://openai.com/index/hardening-atlas-against-prompt-injection/), [Atlas release notes](https://help.openai.com/en/articles/12591856-chatgpt-atlas-release-notes)
- Perplexity: [Mitigating prompt injection in Comet](https://www.perplexity.ai/hub/blog/mitigating-prompt-injection-in-comet) (October 22, 2025), [Security from day one](https://www.perplexity.ai/hub/blog/how-we-built-security-into-comet-from-day-one) (February 20, 2026), [Getting started with Comet](https://www.perplexity.ai/help-center/en/articles/11172798-getting-started-with-comet)
- The Browser Company: [Letter to Arc members 2025](https://browsercompany.substack.com/p/letter-to-arc-members-2025) (May 26, 2025)
- Lightpanda: [lightpanda-io/browser](https://github.com/lightpanda-io/browser)
- Browserbase: [browserbase/stagehand](https://github.com/browserbase/stagehand)
- Microsoft: [playwright-mcp](https://github.com/microsoft/playwright-mcp)
