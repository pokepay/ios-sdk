# Moving the release process off CocoaPods Trunk

Status: agreed; steps 0-2 implemented (this change). The downstream
flutter-sdk work is not started.
Drafted: 2026-12-02
Owner: `@ZweWaiYanHtet`
Scope: **this repository's release process only.** See [Out of scope](#out-of-scope) for
what was deliberately excluded and why.

---

## TL;DR

1. **Nothing is broken and nothing breaks today.** `Pokepay 2.3.0` is already published;
   every existing Podfile, and every new install, keeps resolving it indefinitely.
2. **This repo is already a Swift package.** `Package.swift` is on `master` and at every
   tag. No code migration is needed — only the release process changes.
3. **The real problem is in another repo.** The SDK reaches its users through
   `pokepay/flutter-sdk` → pub.dev. That plugin cannot consume a native version newer
   than 2.3.0 until it gains SwiftPM support. See [The downstream blocker](#the-downstream-blocker).
4. In short: **the deadline is urgent for a repo this document isn't about, and nearly
   irrelevant for the one it is.**

---

## 1. What changed today

CocoaPods trunk became **read-only on 2026-12-02**
([announcement](https://blog.cocoapods.org/CocoaPods-Specs-Repo/), published
2024-11-30, updated May 2025; a test run ran 2026-11-02 to 11-06).

| | After the switch |
|---|---|
| `pod trunk push` — publishing new versions | **Stops working** |
| Existing published versions | Keep resolving — Specs repo on GitHub + jsDelivr CDN |
| `pod install`, including first-time installs | Keeps working |
| Private specs repos, git-backed pods, Carthage | Unaffected |

`Pokepay 2.3.0` was published on 2026-09-29, so no current consumer is affected. We
have lost exactly one capability: publishing 2.4.0 and beyond.

## 2. How the SDK actually reaches users

This was the decisive finding of the investigation, and it inverts the obvious framing.

```
pokepay/ios-sdk  (this repo)
      ↓  published as pod "Pokepay" → CocoaPods trunk
pokepay/flutter-sdk  →  ios/pokepay_sdk.podspec:  s.dependency 'Pokepay', '2.3.0'
      ↓  published as "pokepay_sdk" → pub.dev   (~159 downloads / 30 days)
Flutter apps (ours and third parties')
```

- **`pokepay/flutter-sdk` is the only first-class consumer.** It pins the native SDK
  exactly, and `tool/check_native_links.dart` fails the build if the pin drifts.
- **No repository anywhere consumes this SDK as a remote Swift package.** The two
  SwiftPM "consumers" found are local scratch test apps using a file-path reference.
  The remote SwiftPM path is correct, verified to build, and currently unexercised.
- **Zero Carthage consumers** exist, in the org or publicly, despite the README and
  `pokepay-docs` both advertising it.
- **Third-party CocoaPods consumers cannot be counted.** CocoaPods publishes no
  download statistics, `Pokepay` has 56 public versions, and anyone can consume it from
  a private repo with no visible trace. "None found" means *not visible*, not *none*.

## 3. Current state (verified 2026-12-02)

- `Package.swift` is present on `master` and at every tag. Copied to a scratch directory
  (away from `Pokepay.xcodeproj`, which otherwise shadows the package when `xcodebuild`
  runs in the repo root) and built for `generic/platform=iOS`: **BUILD SUCCEEDED**, no
  unhandled-file warnings. `CommonCrypto` resolves from `import CommonCrypto`; the
  `SwiftAES-Bridging-Header.h` is only needed by the Xcode project and is inert under SwiftPM.
- `origin/master` is clean at 2.3.0 — **nothing is waiting to ship**.
- **Six auto-generated "Mobile SDK 自動生成" PRs are queued** (oldest 2026-06-24),
  mirrored by four on `flutter-sdk`. These are the release pipeline.
- Releases run from `make release` → `pod lib lint` + `pod trunk push`, wrapped in the
  `Scripts/min_ios_15.rb` shim, by hand from a dev machine.
- The podspec already sources from `:tag => "#{s.version}"`, so **the tag already has to
  exist and be pushed before `make release` works**. The tag is, in practice, already the
  release artifact.
- **There is no CI.** No `.github/` directory. PR #16, "Run CI on GitHub Actions", has
  been open since 2020-06-01.
- **`master` is entirely unprotected** — no branch protection, no rulesets, no required
  reviews or checks, force-push allowed. Release PRs get one review by convention and
  are self-merged by their author.
- **All 30 tags are lightweight** (no tagger, date, or message), and since 2.0.24 they
  point at the bump commit on the release branch rather than the merge commit on
  `master`. Still reachable, so nothing breaks — but `git log --first-parent master`
  never shows a tagged commit.
- **GitHub Releases were abandoned after 2.0.18.** The last eleven versions shipped as
  bare tags, which made CocoaPods trunk the de-facto record of what shipped. **That
  record stops updating today.**

---

## 4. The plan

Ordered. Each step is independently landable.

### Step 0 — Fix the APIKit requirement (own PR, first)

`Package.swift` declares `.package(url: ".../APIKit", from: "5.0.0")` while the podspec
pins `~> 5.4.0`. Since d59be61 dropped `Result`, the code requires 5.4.0 — and
`Package.resolved` is **ignored for library consumers**. A fresh resolve picks 5.4.0, so
this is latent rather than broken, but it would bite any consumer whose app pins APIKit
lower.

Change to `from: "5.4.0"`. This is the only defect found that can break a consumer today,
and it deserves its own small, verifiable PR rather than burial in a release-process diff.

### Step 1 — Replace the release target

Delete `pod lib lint`, `pod trunk push`, the `SHIM` variable, and `Scripts/min_ios_15.rb`.
The shim exists only because APIKit's *podspec* declares iOS 9.0 and `pod lib lint`
rejects it under Xcode 27; SwiftPM takes the max of consumer and dependency platform
requirements, so APIKit's `.iOS(.v9)` in its `Package.swift` is a non-issue.

Replace with a guarded tag-and-release target. Both `sed` extractions below were verified
against the current files:

```make
VERSION     := $(shell sed -n 's/.*SDKVersion: String = "\(.*\)".*/\1/p' Sources/Pokepay/SDKVersion.swift)
POD_VERSION := $(shell sed -n 's/^[[:space:]]*s\.version[[:space:]]*=[[:space:]]*"\([^"]*\)".*/\1/p' Pokepay.podspec)

.PHONY: release
release:
	@test "$(VERSION)" = "$(POD_VERSION)" \
	  || { echo "version mismatch: SDKVersion.swift=$(VERSION), podspec=$(POD_VERSION)"; exit 1; }
	@test -z "$$(git status --porcelain)" \
	  || { echo "working tree is dirty"; exit 1; }
	@git fetch origin --tags --quiet
	@! git rev-parse -q --verify "refs/tags/$(VERSION)" >/dev/null \
	  || { echo "tag $(VERSION) already exists — bump the version instead"; exit 1; }
	@test "$$(git rev-parse HEAD)" = "$$(git rev-parse origin/master)" \
	  || { echo "HEAD is not at origin/master"; exit 1; }
	git tag -a "$(VERSION)" -m "Release $(VERSION)"
	git push origin "$(VERSION)"
	gh release create "$(VERSION)" --title "$(VERSION)" --generate-notes
```

Each guard catches something that becomes unrecoverable once a tag is public:
versions disagreeing across files, a dirty tree, a tag that already exists, and tagging
something that is not `origin/master`'s tip. The last guard also produces annotated tags
on the merge commit for free, since `origin/master`'s tip after a release PR *is* the
merge commit.

**Existing tags are never touched.** They are published and consumers resolve them.

### Step 2 — Correct the README

- Lead the Installation section with **SwiftPM**.
- Mark CocoaPods as **frozen at 2.3.0**, and document the override for anyone who needs
  a newer version without migrating:
  ```ruby
  pod 'Pokepay', :git => 'https://github.com/pokepay/ios-sdk.git', :tag => '2.4.0'
  ```
- **Remove the Carthage instructions.** Zero consumers were found. Leave `Cartfile` and
  `Cartfile.resolved` in place — removing build files is cleanup, which is out of scope.
- The `post_install` / `IPHONEOS_DEPLOYMENT_TARGET` workaround does not apply to SwiftPM
  consumers. Keep it in the CocoaPods section only.
- **Fix the "Document" link.** It points at `https://docs.pokepay.jp/guidelines/app-sdk/swift.html`,
  which returns **401** — the public README directs readers to a page they cannot open.

### Timing

**Land all of this now**, while `master` is cold and nothing is queued. It is not a
prerequisite for anything — `flutter-sdk` can migrate independently — which is precisely
why it should go in when it cannot collide with anything. A release process is the worst
thing to rewrite under release pressure. With no CI, the first *real* release afterwards
deserves a careful eye.

## 5. How a release works afterwards

SwiftPM has **no registry and no publish step**. A consumer's
`.package(url:…, from: "2.4.0")` makes SwiftPM clone the repo and read its **git tags**;
any tag parsing as semver *is* a published version, live the instant it is pushed.

```bash
git checkout master && git pull
make release
```

This is why tag immutability matters more than it used to. Previously a bad tag was
caught when `pod trunk push` failed afterwards. Now the tag *is* the release and it is
live immediately. **A botched release gets a new patch version — never a moved tag.**

---

## The downstream blocker

**`pokepay/flutter-sdk` needs SwiftPM support. It is not blocked on this repo, it is
already overdue on its own merits, and it has its own plan.**

Owner: `@ZweWaiYanHtet`.

### Why it is blocking

`flutter-sdk`'s podspec declares `s.dependency 'Pokepay', '2.3.0'`. To ship 2.4.0 to
Flutter users it must name a pod version that will never exist on trunk.

**A podspec's `s.dependency` cannot specify an external source.** Confirmed against
CocoaPods source (`CocoaPods/Core`, `lib/cocoapods-core/specification/dsl.rb`, `def
dependency`): `:git` and `:path` raise explicit errors, and any other hash option falls
through to "Unsupported version requirements." External sources are **Podfile-only**.

So the git-override hatch cannot be used by the plugin on its users' behalf. Using it
would require every Flutter app developer to hand-edit their own `ios/Podfile` — a
breaking change to a published pub.dev package.

### Why it is already overdue, independent of this deadline

- Flutter made SwiftPM **the default in 3.44 (2026-05-18)**. Current stable is 3.50.1.
  It is no longer experimental or opt-in; the docs say disabling it "won't be allowed in
  the future."
- Flutter's [announcement](https://flutter.dev/blog/saying-goodbye-to-cocoapods-swift-package-manager-is-soon-the-default-in-flutter)
  (Jenn Magder, 2026-04-30) tells plugin authors they "must add Swift Package Manager
  support if you haven't already," and notes that **packages without it receive lower
  pub.dev scores**. `pokepay_sdk` has been paying that penalty for months.

### The shape of the fix

`ios-sdk` already publishes a valid `Package.swift` and tags, so the plugin can depend on
`.package(url: "https://github.com/pokepay/ios-sdk.git", from: "…")` — resolved from
GitHub, with no CocoaPods involvement at all.

- Add `ios/pokepay_sdk/Package.swift` (product name `pokepay-sdk`, `platforms: [.iOS(.v15)]`,
  plus the `FlutterFramework` dependency, which sets a Flutter 3.41 floor on the SwiftPM path).
- Move `ios/Classes` → `ios/pokepay_sdk/Sources/pokepay_sdk`; repoint `s.source_files`.
- **Keep the podspec.** Flutter's guidance is that plugins support both until further notice.

`RevenueCat/purchases-flutter` is a public, working example of exactly this shape — an
external native SDK by URL in `ios/purchases_flutter/Package.swift`, shipped alongside a
podspec.

### Impact on Flutter app developers: none

They bump `pokepay_sdk` in `pubspec.yaml` as always. They never touch a Podfile or see a
package URL. The plugin absorbs the change. Apps on Flutter 3.41–3.43 need
`flutter config --enable-swift-package-manager` once.

### ⚠️ Unresolved: native version skew on the CocoaPods path

After the plugin gains a `Package.swift` it will carry **two** declarations of the native
dependency:

| Path | Native version |
|---|---|
| `Package.swift` → `ios-sdk` from GitHub | 2.4.0 ✅ |
| `pokepay_sdk.podspec` → `s.dependency 'Pokepay'` | frozen at 2.3.0 ❌ |

A Flutter app on the SwiftPM path and one on the CocoaPods path would get **different
native versions from the same plugin version**. If the plugin's Dart code calls native
APIs added in 2.4.0, CocoaPods-path apps break at runtime.

Options: vendor the native source into the podspec (the `flutter-sdk-internal` pattern —
it already does this via a git submodule), drop the podspec and require SwiftPM, or
accept the skew and set a minimum Flutter version. **This is a decision for the
`flutter-sdk` plan and it is not yet made.**

---

## Decisions and rationale

Recorded so they are not relitigated.

| # | Decision | Why |
|---|---|---|
| 1 | Scope is "unblock releasing this repo" — not a modernization programme | The deadline creates urgency for one Makefile target, nothing else. Bundling CI, cleanup and docs into it is scope creep wearing a deadline as a disguise |
| 2 | CI is justified on its own merits, **not** as a migration requirement | `pod lib lint` checked that the podspec was well-formed, not that the SDK works. PR #16 sitting open since 2020 is not evidence of a gap this deadline created |
| 3 | APIKit pin ships first, separately | Only defect that can break a consumer today; deserves its own verifiable PR |
| 4 | Source-only distribution; no XCFramework / `binaryTarget` | Adds build-and-sign to every release, can't express the APIKit dependency, buys nothing when the source is already public and MIT |
| 5 | Keep a guarded `make release` rather than documenting raw git commands | Ten lines of make. Not a gate — the release command refusing to do something unrecoverable |
| 6 | Restore GitHub Releases | Not an improvement; replacing the shipped-version record that the migration destroys |
| 7 | Annotated tags on the merge commit, going forward only | Cheap, and the tag is now the sole release artifact. Never retag published history |
| 8 | Keep bumping `Pokepay.podspec`; never push it to trunk | Costs nothing and keeps the `:git` override hatch working for a third party who turns up needing 2.4.0. Deleting it is the only wrong answer — it breaks the hatch for people we cannot contact |
| 9 | SwiftPM is the supported path; CocoaPods gets a sunset notice | Flutter is retiring CocoaPods ecosystem-wide. We would be preserving a channel the platform itself is deleting |
| 10 | `flutter-sdk` gets its own plan, independently triggered | Different repo and toolchain, not blocked on us, and overdue for its own reasons. Gating it on our next release would delay something that was never blocked |
| 11 | Carthage *instructions* removed; Carthage *files* left alone | Zero consumers found, and `pokepay-docs` lists it above the live path. Removing build files is cleanup — deferred |
| 12 | Land it now, on a cold `master` | Rewriting a release process under release pressure is how mistakes get tagged |

---

## Out of scope

Deliberately excluded. Recorded so the next person does not rediscover it.

- **CI.** There is none; the org standardizes on GitHub Actions (12 repos checked, no
  CircleCI or Bitrise anywhere), and `ios-sdk` and `android-sdk` are the only two repos
  without it. In-org prior art exists: `partner-java-sdk`, `pokepay-partner-node-sdk` and
  `pokepay_partner_ruby_sdk` all use a `release-pr.yml` triggered on `release/**`
  branches; `device-sdk` has a release-triggered workflow. **PR #16 has been open since
  2020-06-01.** Worth doing on its own merits.
- **Branch protection.** `master` has none. Any release gate designed here is advisory
  until a ruleset exists. Separate decision with its own politics.
- **`pokepay-docs`.** `src/guidelines/app-sdk/swift.adoc` lists Carthage first, then
  CocoaPods, and omits SwiftPM entirely — so it is now wrong. But the repo is **private,
  last pushed 2026-01-05, its only workflow has no runs, and `docs.pokepay.jp` returns
  401**. Readership could not be verified. **Correct it only if someone confirms partners
  are still directed there.**
- **Carthage build files.** `Cartfile`, `Cartfile.resolved`, `Carthage/`.
- **`Pokepay.xcodeproj`.** It shadows the Swift package when `xcodebuild` runs in the repo
  root, which misleads anyone verifying the SwiftPM build.
- **Branch hygiene.** `delete_branch_on_merge` is off, leaving ~130 refs. `version/2.2.2`
  is an abandoned, unmerged release attempt with no tag.
- **Pre-existing build warnings.** `variable 'dict' was never mutated`, deprecated
  `BankAPI` requests.
- **Swift 6 / strict concurrency.** Not considered.
- **The six queued autogen PRs.** Product work, not release process.

## Open questions

- **The native version skew** on `flutter-sdk`'s CocoaPods path (above) — unresolved, and
  the most consequential open item.
- **Are partners still directed to `docs.pokepay.jp`?** Decides whether `pokepay-docs`
  re-enters scope.
- **Is anyone outside the org consuming the pod?** Unanswerable with available data. The
  sunset notice converts this from an invisible obligation into their decision.

## Sources

- [CocoaPods Trunk Read-only Plan](https://blog.cocoapods.org/CocoaPods-Specs-Repo/) — 2024-11-30, updated May 2025
- [CocoaPods Support & Maintenance Plans](https://blog.cocoapods.org/CocoaPods-Support-Plans/) — 2024-08-13
- [Sunsetting a Package Manager](https://nesbitt.io/2026/06/23/sunsetting-a-package-manager.html) — Andrew Nesbitt, 2026-06-23 (analysis, not official)
- [Saying goodbye to CocoaPods](https://flutter.dev/blog/saying-goodbye-to-cocoapods-swift-package-manager-is-soon-the-default-in-flutter) — Jenn Magder, 2026-04-30
- [Flutter SwiftPM for plugin authors](https://docs.flutter.dev/packages-and-plugins/swift-package-manager/for-plugin-authors)
- [Flutter SwiftPM for app developers](https://docs.flutter.dev/packages-and-plugins/swift-package-manager/for-app-developers) — page updated 2026-08-31

> Note: flutter/flutter#126005 (the umbrella SwiftPM issue) is still open but its body is
> **stale** — it still describes SwiftPM as experimental. Use the docs and blog instead.
