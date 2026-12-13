# CI, delivery and repository practice

Status: **plan** — nothing below is wired up yet. This is what to build, in what order, and what a
probe run on a GitHub-hosted runner already proved about this repo. Measurements are from
2026-12-12 unless stated.

The short version: the app builds, all thirteen suites pass, and a `.app` bundles correctly on a
free hosted macOS runner — but only on the **Xcode 27 image**, not `macos-latest`. The gate is worth
about four minutes per push. The interesting work is not the workflow file; it is the release path,
the security defaults, and the 46 branches.

## 1. Today

| Thing | State |
|---|---|
| Build | one `xcrun swiftc` invocation over `Sources/*.swift` (22,135 lines, single module) plus a 43-line `Browser/Host/main.swift`. No `.xcodeproj`, no `Package.swift`. |
| Tests | 13 assertion harnesses in `Tests/*.swift`, each compiled and run by `scripts/test-*.sh` + `scripts/test.sh`. No XCTest, no `swift test`, no coverage. |
| Version | `version.env`, single source. `build.sh` stamps `IslandCommit` into the bundle; a dirty tree is stamped `-dirty`. |
| Release | `release.sh` bumps version + README + CHANGELOG, runs all checks, builds to `/private/tmp/island-release`, notarizes if a Developer ID exists. `publish.sh` refuses a bundle whose `IslandCommit` is not the tag's commit, then uploads a `ditto`-made zip plus `SHA256SUMS`. |
| CI | none. `gh run list` was empty before this probe. |
| Repo | public, 1 star; 46 remote branches (34 already merged into `main`), 2 open PRs; no templates, `SECURITY.md`, `CODEOWNERS`, Dependabot, CodeQL, ruleset or required checks. |
| Distribution | arm64 only. README says Intel is untested. |

Two things are already better than most small projects: the version lives in exactly one file, and a
published asset is checked against the tag's commit before upload. Any plan here has to preserve
those, not replace them.

## 2. What the probe proved

Three throwaway runs (`48952539836`, `48952650313`, `48953124193`) on branches, deleted afterwards:

| Fact | Value |
|---|---|
| `macos-26` image (Xcode 26.6, macOS 26 SDK) | **does not compile.** `Sources/FocusAudio.swift:238` calls `AVAudioEngine.connectNode(_:to:format:)`, declared only in the macOS 27 SDK. `if #available(macOS 27, *)` guards *runtime* availability, not whether the SDK declares the symbol. |
| `xcode-27` image | macOS 27.0.1, Xcode 27.1, Swift 6.4, 3 vCPU (M1), 7 GB RAM, `launchctl managername` = `Aqua`. |
| Typecheck (`scripts/test-compile.sh`) | 57 s and 106 s cold across two runs — expect 1–2 min. |
| Suites | 13/13 pass. Slowest: `test-layout.sh` 108 s (it compiles all of `Sources`). Total ≈ 2 m 50 s. |
| `build.sh` (ad-hoc bundle, no keychain identity) | 151 s; `codesign -dv` reports `flags=0x2(adhoc)`, `Mach-O thin (arm64)`, `IslandCommit` stamped. |
| x86_64 slice of the same sources | compiles, 165 s; `lipo -create` produces a working universal binary (`x86_64 arm64`). Nothing in the code is arm64-specific. |
| Whole probe job (typecheck + suites + bundle + Intel slice) | 10 m 14 s. A gate that skips the two full builds is therefore ≈ 4 min. |
| Warnings | shipping typecheck locally: **0 warnings**, so `-warnings-as-errors` is viable. |
| `swift-format` (default rules) | 28,431 findings — mostly `DoNotUseSemicolons` in deliberately dense one-liners. A formatter gate would rewrite the whole codebase for no benefit. |

Two traps worth recording because they bit the probe:

- `scripts/test-*.sh` does **not** match `scripts/test.sh`; the Core suite was silently skipped on
  the first run. The gate must name both patterns (or, better, call one list — see Phase 1).
- Picking `macos-latest` looks safe and is not. Pin the image label that matches the SDK the code
  compiles against.

## 3. What current practice actually asks for

Nine things, checked against what this repo already does:

| Practice | Why | Island today | Action |
|---|---|---|---|
| CI on every push and every PR | [DORA: continuous integration](https://dora.dev/devops-capabilities/technical/continuous-integration/) — feedback before merge, not after release | none | Phase 1 |
| Trunk-based development, small batches | [DORA: trunk-based](https://dora.dev/devops-capabilities/technical/trunk-based-development/), [small batches](https://dora.dev/devops-capabilities/process/working-in-small-batches/) | branches live for weeks; 34 already merged and abandoned | Phase 5 |
| Required checks before merge (rulesets) | a gate nobody enforces is documentation | none | Phase 2 |
| Least-privilege `GITHUB_TOKEN`, actions pinned to a commit SHA, no untrusted input in `run:` | [GitHub secure use reference](https://docs.github.com/en/actions/reference/security/secure-use) | n/a | Phase 1 |
| Dependency + secret + code scanning | public repos get these free; the failure mode is silent | none | Phase 3 |
| Build provenance for released assets | [SLSA v1.0 Build L2/L3](https://slsa.dev/spec/v1.0/levels) — a consumer can verify what built the zip | `SHA256SUMS` only; no attestation | Phase 4 |
| Immutable releases | [tag and assets locked after publish](https://docs.github.com/en/code-security/concepts/supply-chain-security/immutable-releases); auto release attestation | `publish.sh --force` re-uploads assets | Phase 4, decision |
| Fast feedback, cancel superseded runs | 4 min gate; a queue of stale runs is noise | n/a | Phase 1 |
| Repo hygiene: templates, `SECURITY.md`, auto-delete branches | the repo is the interface once someone downloads the app | missing | Phases 2 and 5 |

Deliberately **not** recommended:

- **A formatter/linter gate.** 28k findings against a coherent house style; the compiler is already
  the linter here (0 warnings, `-Werror` available).
- **`release-please` / `semantic-release`.** They derive versions from commit prefixes and own
  `CHANGELOG.md`. This repo has a hand-curated changelog, a single version source, and a notarize
  path `release.sh` already gets right. Automating that away buys a dependency and loses control.
- **Merge queue.** Worth it when several PRs land per hour and overlap; pointless at one merge a day
  with a 4-minute gate ([docs](https://docs.github.com/en/repositories/configuring-branches-and-merges-in-your-repository/configuring-pull-request-merges/managing-a-merge-queue)).
- **Coverage thresholds.** The harnesses are assertion scripts, not instrumented suites; a
  percentage would measure the wrong thing.

## 4. Target pipeline

```
 push / PR ─→ gate (xcode-27, ~4 min)
                ├─ version.env == README badge == CHANGELOG top section
                ├─ test-compile.sh        shipping configuration typechecks
                └─ test-all.sh            13 suites
                    │
              required check on main ──→ merge
                    │
              tag v* ─→ release (xcode-27)
                ├─ tag == v$(version.env), bundle islandCommit == tag commit
                ├─ build.sh + package (zip + SHA256SUMS)
                ├─ attest-build-provenance
                └─ ad-hoc signed, attested, draft release ──→ human publishes
```

## 5. Phases

Each phase is independently shippable and reversible. Phase 1 is the only one that has to exist
before the others make sense.

### Phase 1 — the gate (~1 h)

New: `.github/workflows/ci.yml`, `scripts/test-all.sh`, `scripts/check-version.sh`.

`scripts/test-all.sh` becomes the one list of suites, and `release.sh` stops carrying its own copy of
the fourteen lines — otherwise the local release and the CI gate drift apart, which is how the
Core suite got skipped in the probe.

```yaml
name: CI

on:
  push:
    branches: [main]
  pull_request:
  workflow_dispatch:

permissions:
  contents: read

concurrency:
  group: ci-${{ github.ref }}
  cancel-in-progress: ${{ github.event_name == 'pull_request' }}

jobs:
  gate:
    # Xcode 27: the sources use macOS 27 SDK APIs behind #available. macos-latest (Xcode 26.6)
    # fails to compile them. Pin the image, not the SDK shipped with `latest`.
    runs-on: xcode-27
    timeout-minutes: 20
    steps:
      - uses: actions/checkout@v7
      - uses: actions/cache@v6
        with:
          path: build/ModuleCache
          key: modulecache-${{ runner.os }}-${{ runner.arch }}-${{ hashFiles('Sources/**/*.swift') }}
          restore-keys: modulecache-${{ runner.os }}-${{ runner.arch }}-
      - name: Version, README and CHANGELOG agree
        run: ./scripts/check-version.sh
      - name: Shipping configuration typechecks, every suite passes
        run: ./scripts/test-all.sh
```

Built and green: PR #72, 4 m 10 s on the runner, gate check name `gate` (that is the context to
require in Phase 2). One step runs everything: `test-all.sh` does the shipping typecheck itself and
then every suite, tallying them rather than stopping at the first failure, so a red run reports all
of its reds in one pass. That shape is better than the typecheck-plus-suites pair sketched above —
two steps are two lists again.

The gate earned its keep before it merged: #72's first run caught `test-clipboard-images.sh` dying
with SIGTRAP (a write the pasteboard had not flushed) and a wall-clock flake in the layout suite.
Both are fixed on that branch, which is the argument for a gate that runs the real suites rather
than a smoke test.

Notes that matter:

- On `push: [main]` only, plus every PR. Running every branch as well is what fills the Actions tab
  with dead runs; the PR covers it.
- Actions are pinned to a full commit SHA with the release in a comment; tags are movable
  ([secure use](https://docs.github.com/en/actions/reference/security/secure-use)). #72 landed on
  major tags, #74 pins them (`checkout` v7.0.1, `cache` v6.1.0) and drops the checkout token.
- Cache saves ~30–60 s. Key it on the source hash so a toolchain or source change never restores a
  stale module cache; if a weird compile error appears only in CI, clear the cache first.
- `-warnings-as-errors` is on in the shipping typecheck (#74). The tree was already at zero on both
  the local toolchain and CI's Swift 6.4, so it costs nothing until someone introduces a warning —
  at which point it is a deliberate failure, not a line in a log nobody reads.
- Keep the harnesses' output as-is; they already print `PASS: …` lines, which read fine in the log.

### Phase 2 — governance (~30 min)

1. Ruleset on `main` (Settings → Rules → New branch ruleset, or `POST /repos/{owner}/{repo}/rulesets`):
   block deletion and force-push, require a PR, require the `gate` check, require branches to be up
   to date, **0 required approvals** — solo repo, an approval requirement would just be bypassed.
2. Settings → "Automatically delete head branches" on.
3. `.github/pull_request_template.md`: what changed, why, how verified (`./scripts/test-all.sh`,
   what was tested on a real Mac). This mirrors the shape of the commit messages already in `main`.
4. `.github/ISSUE_TEMPLATE/bug.yml` + `config.yml`: macOS version, Island version (Settings → About
   shows it), whether the build is notarized, and a diagnostics dump (Settings → Diagnostics already
   produces one).
5. `.github/CODEOWNERS`: `* @Rubyherp` — no functional change solo, but it makes review ownership
   explicit and survives a second contributor.
6. README badges: CI status + latest release.

### Phase 3 — security defaults (~1–2 h, mostly clicking)

| Item | How | Note |
|---|---|---|
| Dependabot for Actions | `.github/dependabot.yml`, `package-ecosystem: github-actions`, weekly, `groups: {actions: {patterns: ["*"]}}` | there are no package dependencies; the actions are the dependency surface |
| Secret scanning + push protection | Settings → Code security → enable both | free for public repos; blocks a leaked key before it lands, which matters because `notarytool` credentials end up in shell history on real machines |
| Private vulnerability reporting | Settings → Code security | one toggle, gives a private channel instead of a public issue |
| `SECURITY.md` | short: supported versions, report privately, what Island can reach (EventKit, Apple Events, audio tap) | matches the honest permission copy already in `Info.plist` |
| CodeQL (Swift) | advanced setup, `build-mode: manual`, run the `swiftc` typecheck as the build step | **spike required**: CodeQL's Swift extractor expects a real compiler invocation and macOS runners; there is no `.xcodeproj`/SPM here, and `none` mode is not supported for Swift ([docs](https://docs.github.com/en/code-security/reference/code-scanning/codeql/build-options-for-compiled-languages)). If extraction does not work in 30 minutes, skip it — a zero-dependency single module is the lowest-value CodeQL target there is. |
| OpenSSF Scorecard | `.github/workflows/scorecard.yml`, weekly + on `main` push, SARIF to code scanning | free posture scorecard; it will flag missing branch protection until Phase 2 lands, which is the point |

### Phase 4 — release path (~2–3 h)

Today the tag is built and published by hand on one Mac. That is fine, but nothing proves the tag
builds from a clean checkout, and the asset carries no provenance.

Split it:

1. `scripts/package.sh` extracted from `publish.sh`: bundle → `ditto` zip → `SHA256SUMS`, no upload,
   no tag logic. `publish.sh` calls it, so there is one packaging implementation.
2. `.github/workflows/release.yml` on `push: tags: ['v*']`:
   - fail unless `GITHUB_REF_NAME == v$(. ./version.env; echo $ISLAND_VERSION)`;
   - `./scripts/build.sh`, then prove `IslandCommit` in the bundle equals the tag's commit (the check
     `publish.sh` already does);
   - `scripts/package.sh`;
   - `actions/attest-build-provenance` with `subject-path: dist/Island-*.zip` (`id-token: write`);
   - `gh release create "$TAG" --draft` with notes cut from the `CHANGELOG` section, assets attached.
3. Publishing stays a human act: open the draft, check notes and size, publish. Once the draft path
   has run clean twice, it can publish directly.

**Built and rehearsed** (PR #77). `package.sh` and `release-notes.sh` were extracted first, so the
local path and the runner package and describe the same bytes; `publish.sh` keeps its guards and
gains one thing — uploading into an existing *draft* no longer needs `--force`, since a draft was
never downloadable. Rehearsal was a scratch tag (`v1.15.0` on a throwaway commit, deleted afterwards)
rather than a dispatch against `v1.14.0`, because only a real tag push exercises the draft step:

- release run `48980048291`, green; draft `v1.15.0` with `Island-1.15.0.zip` (5.0 MB) + `SHA256SUMS`;
- downloaded the draft's asset and `shasum -a 256 -c SHA256SUMS` → OK;
- `gh attestation verify` names `githubWorkflowSHA 6ac9236`, `release.yml @ refs/tags/v1.15.0`,
  runner `github-hosted`, predicate `slsa.dev/provenance/v1`;
- the unzipped bundle stamps `IslandCommit 6ac9236` and `Signature=adhoc`, which is the decided
  state: provenance replaces notarization.

Still a human step after every release: download the published zip on a clean account, clear
quarantine, and launch it. An unsigned build is only proven by a first launch.

### Signing: skipped on purpose

No Apple Developer Program, no Developer ID, no notarization. What that costs, stated plainly because
this is the one place the choice is visible to a downloader:

- The shipped zip is **ad-hoc signed** (`codesign --sign -`), which is the minimum Apple Silicon
  requires for a binary to run at all. It is not trusted by Gatekeeper, so the first launch shows
  "Apple could not verify … is free of malware".
- The control-click → Open bypass was [removed in macOS 15](https://support.apple.com/en-us/102445)
  and is still gone in 26, so the user goes to System Settings → Privacy & Security → Open Anyway.
  On 26 that has been reported insufficient for some unsigned bundles, which is why
  `docs/RELEASE.md` keeps `xattr -dr com.apple.quarantine /Applications/Island.app` as the reliable
  path. Put that line in the generated release notes instead of burying it in the docs.
- The update check is unaffected: it reads `releases/latest` and hands over a zip a human installs
  either way.
- What money would buy: the download opens with no workaround, and a Homebrew cask becomes practical.
  Neither matters until there is an audience that will not paste one Terminal command.
- **Not** skippable: the local certificate in `build.sh`. `Island Local Signing` is not distribution
  signing — it keeps TCC grants (Calendar, Reminders, Apple Events) attached across rebuilds on a dev
  Mac, and ad-hoc would silently reset them every build. Keep that path exactly as it is.
  `ISLAND_BUILD_MODE=release` stays in the script as the ready path if a Developer ID ever appears;
  CI never sets it, and no signing secret exists in the repo.

- **Immutable releases.** Enable after CI publishing is boring; it locks the tag and assets, which
  also means `publish.sh --force` stops being a thing ([docs](https://docs.github.com/en/code-security/concepts/supply-chain-security/immutable-releases)).
  Publish from a fully-assembled draft, per the docs' recommended order.

Universal binary is a separate, cheap win: CI already compiles the x86_64 slice in 165 s. Either
build both slices in `build.sh` and `lipo` them (doubles build time, one download), or keep arm64
and add an Intel build to the matrix as a compile check only. README should then say "builds on
Intel, untested there" instead of "untested".

### Phase 5 — hygiene (30 min, one-time)

- 34 of the 46 remote branches are fully merged into `main`: `git push origin --delete` them in one
  loop after a dry run (`git branch -r --merged origin/main`). Two open PRs (#69, #70) are unaffected.
- The 12 unmerged branches are decisions, not cleanup: merge, open a PR, or delete with the commit
  hash recorded in the deletion message.
- `.gitignore` is fine; `build/` is ignored, nothing else leaks.
- Add this file to `docs/` and link it from `docs/RELEASE.md` so the release doc and the pipeline
  cannot disagree.

### Deferred — SwiftPM

A `Package.swift` with one executable target and one test target would give incremental builds,
`swift test`, parallel suites, coverage, and CodeQL `autobuild`. It would also mean rewriting 13
`main()` harnesses as XCTest/swift-testing suites and teaching the bundler about `.build/release`.
Nothing above depends on it; the 4-minute gate is already fast enough. Revisit when a third-party
dependency appears or the suite count doubles.

## 6. Decisions for you

1. ~~Signing.~~ **Decided: skipped.** No Developer ID, no notarization; ad-hoc in the bundle, local
   certificate only for dev builds. Revisit if the app gets an audience that will not clear
   quarantine, or if a Homebrew cask is wanted.
2. **Intel.** Keep arm64-only, or ship universal after CI proves both slices compile.
3. **Immutable releases.** Off while `publish.sh --force` is still wanted; on once releases come from
   CI.
4. **CodeQL.** Spend 30 minutes on the manual-mode spike, or accept compiler-as-linter and skip it.
5. **Ruleset strictness.** Require a PR + `gate` on `main` (recommended), or keep direct pushes with
   CI as advice only.

## 7. Cost

Standard GitHub-hosted runners are free for public repositories, macOS included
([billing](https://docs.github.com/en/billing/concepts/product-billing/github-actions)); a 4-minute
gate per push and per PR is $0 here. Cache storage is capped at 10 GB per repository. Set
`retention-days: 7` on any artifact upload so zips do not accumulate.

If the repo ever goes private: macOS is $0.062/min, so a 4-minute gate ≈ $0.25 per push, and the
$12/month included compute covers roughly 190 pushes.

## 8. How each phase gets verified

- Phase 1: the PR's own run is the test; then a one-line README PR must show `gate` green and be
  mergeable only after it is.
- Phase 2: open a PR that edits `main` and push a commit to it — the merge button must refuse until
  `gate` reports; force-push to `main` must be rejected.
- Phase 3: Dependabot opens its first grouped Actions PR within a week; push protection blocks a
  dummy AWS key in a scratch branch; Scorecard publishes a score.
- Phase 4: done via a scratch tag — draft created, asset checksum verified, attestation verified,
  bundle stamp matched. The part that stays manual is the last one: download the draft on a clean
  account, clear quarantine, launch it, check About names the version.
- Phase 5: `gh api repos/Rubyherp/island/branches --jq length` before and after.

## Appendix — action versions checked 2026-12-12

| Action | Version | SHA |
|---|---|---|
| `actions/checkout` | v7.0.1 | `3d3c42e5aac5ba805825da76410c181273ba90b1` |
| `actions/cache` | v6.1.0 | `55cc8345863c7cc4c66a329aec7e433d2d1c52a9` |
| `actions/upload-artifact` | v7.0.2 | `cf430e030ddbb5b0abf93d22962f4752f3646cd9` |
| `actions/download-artifact` | v8.0.2 | `9000827ccba6bdab643e8b6fd33ac0654aef8333` |
| `actions/attest-build-provenance` | v4.2.2 | `4d101475d8b20a2381f78447822ac1eab6504dd8` |
| `github/codeql-action` | v4.39.6 | `ffc7fcb0bf2af26a8781c331b5da2f3c9cbe7a2e` |
| `ossf/scorecard-action` | v2.6.0 | `56eaeac26fc540dfface1f07f79b9426f1956b4d` |

Re-resolve with `gh api repos/actions/checkout/git/ref/tags/v7.0.1 --jq .object.sha` when wiring a
workflow; these are here so the first pass is copy-pasteable, not as a permanent pin.
