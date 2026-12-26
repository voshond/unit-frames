# Developing UnitFrames

UnitFrames targets **WoW Forever**, currently TOC Interface `16001`, with
Lua 5.1-compatible code. Forever uses modern Retail/Midnight UI APIs and
secret-value restrictions, despite its classic beta origins.

For the player-facing introduction, see [README.md](README.md).
Detailed in-game options are in [USER_GUIDE.md](USER_GUIDE.md).
Read [AGENTS.md](AGENTS.md) before changing code; it covers configuration,
lifecycle, API verification and regression-sensitive behaviour.

## Local setup

You need LuaJIT, Python 3.10+, Bash and Git to run the offline tests. The release integration
checks also need zip, unzip and jq. Library fetching uses curl, tar and
sha256sum; local installation uses rsync.

The embedded library folders are currently **ignored by Git**, so a fresh
clone or GitHub source ZIP is not a complete, installable addon. The TOCs
expect libraries under `UnitFrames/Libs/` and `UnitFrames_Media/Libs/`.

For a fresh checkout, populate the pinned test dependencies without needing
a game installation:

```sh
bash scripts/setup-test-libs.sh
```

This downloads the existing Ace3, oUF, LibEditMode and LibDataBroker
revisions, LibSharedMedia revision 176 (minor 12000002) and LibDBIcon
revision 168 (minor 57). It refuses to replace existing library folders.
LibSharedMedia and LibDBIcon files are verified with SHA-256 checksums.
The pins live in the script; change them only for an intentional dependency
update. FramesUI is not embedded: it is a separate addon, and
`UnitFrames.toc` declares `## Dependencies: FramesUI`. The Workbench,
ClickGrid and Getting started use it through the core. FramesUI loads at
login with borders, glow and themes; its widgets are the load-on-demand
addon `FramesUI_Widgets`, which loads the first time a context makes a
widget (a window, the group tools). Make widgets only when something shows,
never at login. `scripts/fetch-framesui.sh`, frames-ui-lib's shared fetch
script, fetches both addons at the commit `.framesui-version` pins into the
ignored `.framesui/`. Specs load `.framesui/FramesUI/FramesUI.toc` before
the core and load `FramesUI_Widgets` when FramesUI asks for it through
`C_AddOns.LoadAddOn`; a spec that stubs `LoadAddOn` uses
`Helpers.StubLoadAddOn`. `bash scripts/fetch-framesui.sh --check` fails when
`.framesui` differs from the pin (CI and every `luajit tests/run.lua` run
it). Setup requires curl, tar and sha256sum in addition to Bash.

After a pin change, or when a test run stops at the FramesUI check, refresh
`.framesui`. The script replaces it only when it is stale. Raise
`REQUIRED_MINOR` in `Core/UI.lua` with the pin:

```sh
bash scripts/fetch-framesui.sh
```

For an intentional library update, review and run:

```sh
scripts/fetch-libs.sh
```

This script **replaces existing library copies**. Run it only for initial
setup or an intentional dependency update. It fetches Ace3, oUF,
LibEditMode, LibDataBroker and LibDBIcon, and copies LibSharedMedia from an
installed addon. Set
`LSM_SRC` to an existing LibSharedMedia-3.0 directory if automatic discovery
is unavailable. `WOW_DIR` controls which client it searches.
See the script for `ACE3_REF`, `OUF_REF`, `LEM_REF`, `LDB_REF` and
`DBICON_REV` overrides; generated
library versions are recorded in `UnitFrames/Libs/VERSIONS.md`.

Verify unfamiliar APIs against the actual client or Blizzard's UI/API
documentation. The client build, its Gethe/wow-ui-source commit and the art
refs are pinned by the wow-ui-testing library (`.wut/clientdata/forever.json`,
see [The wow-ui-testing library](#the-wow-ui-testing-library)). Check that
commit out locally with `bash .wut/scripts/update-client-source.sh --sync`; it lands in the ignored
`.wut/.client-source/forever`, where a few specs run Blizzard's own Lua against
our frames (they skip without it; CI syncs it).

## Heals over time client test

This test shows whether a cast can be matched to its member in combat, and how
far off the tick estimate is. Use a priest, druid or shaman in a party.

1. Switch on **Heals over time** for the target or the ClickGrid members.
2. Run `/run UnitFrames.HotTracker:SetTrace(print)`.
3. Outside combat, cast each heal over time on a party member. The trace names
   the member and the estimate, for example `Mendwell: 139 for 5 x 11 every 3.0s`.
4. Compare the estimate with the green combat numbers of the same heal.
5. Repeat steps 3 and 4 in combat, on yourself, a member and a member of the
   same first name when there is one. `target name is secret` means that the
   client hides the name, and the bar shows nothing.
6. Dispel or cancel a heal over time early. Its colour must go at once.
7. Repeat step 5 in a dungeon, because the client restricts more there.

## Forever spell catalogue

`scripts/spell_catalog.py` compiles `UnitFrames/Tracking/DotCatalog.lua`,
`UnitFrames/Tracking/BuffCatalog.lua`, `UnitFrames/Tracking/HotCatalog.lua` and `UnitFrames/Tracking/AuraCatalog.lua` from Blizzard client tables exported by [Wago](https://wago.tools/db2). It uses the
exact Forever build and UI-source commit the wow-ui-testing library pins
(`.wut/clientdata/forever.json`), and verifies the addon's TOC interface
against that build. Interface `16001` alone is insufficient to select spell
data. A new client build arrives as a `.wut-version` bump; then refresh the
spell snapshot for it:

```sh
python3 -B scripts/spell_catalog.py --update
```

`--update` requires the library's UI-source checkout (`bash .wut/scripts/update-client-source.sh --sync`) and requests an
explicit build for every table. It rejects responses whose download filename
does not confirm that build. There is no fallback to the latest build. A missing
build, changed schema or changed classification evidence stops the update for
review.

`data/forever-spells/manifest.json` records the build, UI commit, interface,
URLs, confirmed filenames, row counts and SHA-256 hashes of the uncompressed
tables. Compressed CSV snapshots and the full JSON audit live under ignored
`examples/forever-spells/<build>/`. Only the manifest, generated runtime Lua and
small regression fixtures are committed. Raw tables and the audit are not
shipped in addon ZIPs.

```sh
python3 -B scripts/spell_catalog.py
python3 -B scripts/spell_catalog.py --check
python3 -B scripts/spell_catalog.py --fetch --check
```

The first command regenerates the Lua catalogue, small fixtures and ignored
audit from the verified local cache. The second rejects changed input hashes,
mismatched pins and stale generated output. On a fresh checkout, the third
command downloads the exact pinned exports, checks their committed hashes and
verifies regeneration. It never updates the manifest to accept changed data.
Use `--cache <directory>` to choose a different cache location.

CI runs the full download/regeneration check and uploads the classification
audit as an artifact. Ordinary LuaJIT tests need no raw database or network:
they check the build pins and run classification regressions against small
native-record fixtures, including replacing every spell name with non-English
text without changing the generated Lua.

Classification is our interpretation of the pinned Forever records, with
build-specific regression evidence, rather than imported server-emulator rules.
Direct enemy auras with numeric periodic damage (aura 3) or periodic leech
(aura 53), a positive period and finite duration are candidates. Channels are
excluded using the channel flags in `SpellInterrupts` and the corresponding
`SpellMisc.Attributes_1` bits. Evidence checks compare the actual records for
Shadow Word: Pain, Holy Fire, Devouring Plague, Mind Flay, Blizzard and Health
Funnel; changed evidence requires review. Spell names are only audit labels.

Every default-difficulty effect with a periodic damage, leech, percentage-damage
or periodic-trigger aura receives an included or excluded disposition in the
audit. Exclusions distinguish channels, passive spells, unsupported targeting,
missing metadata, multiple periodic effects and triggered/percentage mechanics.
The audit does not claim to cover arbitrary server-scripted effects.

Skill-line membership identifies potential player abilities, not current
availability: the client also contains old, test, pet and unused spell records.
The tracker checks `C_SpellBook.IsSpellKnown` before processing player casts.
It refuses to start on a different client build or TOC interface and reports
the required build in chat. Unrelated client entries cannot become tracked
merely by existing in the catalogue.

`DotSpells` replaces description parsing with numeric base damage, periods and
resource coefficients. The generator derives combo builders from resource-gain
effects, finishers from combo-point costs in `SpellPower`, rank families from
the class set and full masks in `SpellClassOptions`, and projectile flags from
`SpellMisc`. Active spells use family IDs while learned tick sizes remain keyed
by cast ID and combo points. Names are localized display labels only.

The existing Agony tick ramp is retained as an explicit exception for generated
family ID 980 in `DotSpells`. Base estimates exclude talents, gear, level scaling
and hotfixes; real matched ticks replace them. Use the wait-for-first-tick option
when an unmodified baseline is unsuitable. Trigger-only payloads and effects
requiring special application or stack handling are not fully covered by this
cast-based tracker. Channels remain outside the supported scope.

## Build versions and development previews

The addon reads its version and build channel from TOC metadata. `/uf` prints
the version, and the Workbench title displays it. An unstamped source checkout
uses `dev`; WoW cannot read Git itself.

To stage the current working files with libraries and a version such as
`dev-0123456789ab` (or `dev-0123456789ab-dirty` for local changes), run:

```sh
bash scripts/build-dev.sh
```

The script creates a new directory under ignored `.build/` and prints its
location. You can supply a new output directory as the first argument.
It does not modify source files or install into the game. Deploy the staged
addon folders using the incremental installation guidance below. Rebuild
after changing source or HEAD; the stamped version describes that build.
Direct source symlinks retain the unstamped `dev` version.

Development builds include the Workbench's **Bars** and **Basics** component
gallery. Their settings only affect those demonstrations. Packaged releases,
including alpha/beta tags, omit these entries from navigation and registration;
unit settings, their previews, Theme, Profiles and ClickGrid remain available.
Theme controls shared appearance defaults.

Release packaging stamps the five UnitFrames TOCs with the version tag (without an
optional `v` prefix), the tag's full commit SHA, and the `release` channel.
The existing GitHub workflow selects the tag automatically and uploads that
same stamped ZIP to CurseForge when publishing is enabled. No version bump
in source is needed before tagging.

## Code map

| Folder | Purpose |
|---|---|
| `UnitFrames/Core/` | Bootstrap, classes, schemas, stores, configuration, profiles and sharing strings, theme, media and text formats |
| `UnitFrames/Components/` | Reusable visuals, independent of oUF bindings |
| `UnitFrames/Units/` | Unit definitions, oUF bindings, data elements and preview writers |
| `UnitFrames/Integration/` | Edit Mode and launcher integration |
| `UnitFrames_Workbench/` | Load-on-demand settings, component gallery and static/animated/live previews |
| `UnitFrames_ClickGrid/` | Party/raid panel, member targets, indicators, auras and click-spell bindings |
| `UnitFrames_Onboarding/` | Load-on-demand Getting started guide: preset looks, tweaks, extras and Workbench hand-off |
| `UnitFrames_Media/` | Additional fonts and their licences |
| `UnitFrames_Perf/` | Load-on-demand performance tools and the in-game check; not in releases |
| `tests/` | Regression specs, UnitFrames' mock extensions and UI-proof scenarios |
| `scripts/` | Library fetching, installation, release and the spell catalogue |
| `.wut/` | The fetched [wow-ui-testing](https://github.com/voshond/wow-ui-testing) library (ignored by Git) |

New runtime files belong in the relevant TOC in dependency order; tests
load those TOCs too. Preserve existing worktree changes and avoid editing
embedded libraries as normal implementation targets.

Local research lives in the ignored `docs/` directory. Those notes include
dated investigations and unimplemented plans; current code takes precedence.

## Verification

Run from the repository root:

```sh
bash scripts/run-tests.sh
```

This runs the release packaging check, the complete suite and addon Lua syntax
checks, like CI (which adds `--times -j`). The runner is also usable directly:

```sh
luajit tests/run.lua                  # everything, on arch when it answers
luajit tests/run.lua units/           # one area folder
luajit tests/run.lua shields          # spec paths containing "shields"
luajit tests/run.lua --tag shields    # tests tagged #shields in any area
luajit tests/run.lua clickgrid -t "full-health"   # tests whose name contains the text
luajit tests/run.lua --times          # per-spec durations
WOWTEST_REMOTE= luajit tests/run.lua  # only this machine, 2 workers
```

Every run first asks the host `arch` over ssh. When it answers, 16 workers run
there and one here. When it does not, the run says so and stays here with two
workers, because more run i9arch out of memory. `-j N` sets the workers on this
machine, `WOWTEST_REMOTE=HOST:N` (or `--remote HOST[:N]`) picks another host,
and `WOWTEST_REMOTE=` keeps the run here. CI and `arch` itself use all their
CPUs with `-j`. `tests/workers.lua` holds these defaults; the library's README,
"Workers on another machine", has the details. A run of one spec file stays
on this machine.

Specs live in `tests/spec/<area>/`: `core`, `contract` (API and schema
snapshots), `components`, `auras`, `units`, `workbench`, `editmode` and
`clickgrid`. A feature spec keeps a feature's live and Workbench preview tests
together. Behaviour that also has tests in other areas carries a `#tag` in its
`describe` or `it` name (for example `#shields`) so `--tag` can run all of it.

Path filters combine with "or"; a trailing `/` selects exactly one folder and
a name ending in `.lua` exactly one file. `-t` and `--tag` narrow further. A run
that selects no tests fails. The runner always checks addon Lua syntax. No
external busted installation is needed. To see where a spec spends its time,
use LuaJIT's profiler: `luajit -jp=F tests/run.lua clickgrid_spec.lua`.

### The wow-ui-testing library

The spec runner (`wowtest`), the mocked client and its API snapshot
(`wowmock`), the UI-proof renderer (`wowproof`) and the Blizzard client-data
pins (`clientdata/`: build, wow-ui-source commit, art refs, atlas exports)
come from the shared [wow-ui-testing](https://github.com/voshond/wow-ui-testing)
library, which our other addons use too. `.wut-version` pins one library
commit (full SHA, the version tag after `#`). `scripts/fetch-wut.sh` (a copy
of the library's) downloads that commit into the ignored `.wut/` folder and
does nothing when it is already there; `tests/run.lua`, `scripts/proof.sh`
and CI run it for you, so a fresh checkout needs network once.
`tests/wut.config.lua` tells the runner where specs live and which addon
folders to syntax-check; `tests/run.lua` is a thin shim over the library's
`wowtest/cli.lua`. The library's own specs (including wowproof's) run in its
repository.

To work on the library and this addon together, point `WUT_DIR` at a local
checkout instead of the pin: `WUT_DIR=../wow-ui-testing luajit tests/run.lua -j`.
To move to a new library version, put its commit SHA in `.wut-version` (and
refresh `scripts/fetch-wut.sh` from it when that changed); the next run
fetches it.

### UI proof

The mocked client can render frames to images, for visual proof of a change:

```sh
bash scripts/proof.sh                 # every scenario
bash scripts/proof.sh target clickgrid   # scenario names containing the text
bash scripts/proof.sh player --tree --debug --at 2   # frame tree, anchor overlay, 2 s later
```

`scripts/proof.sh` runs the library's render CLI (`wowproof/cli.lua`, see its
README, "Rendering for agents") with the `proof` section of
`tests/wut.config.lua`. It writes `.proof/<scenario>.png` and, without a name,
a contact sheet `.proof/index.html` (ignored by Git; `UF_PROOF_DIR` or `--out`
picks another folder). Our own `.tga` textures need ImageMagick. Each render
lists the calls the mock did not implement. Scenarios live in
`tests/proof/units.lua`, `tests/proof/workbench.lua` and
`tests/proof/onboarding.lua`: each is a name and a
`build` that loads the addon, feeds sample values and returns the region to
render. `tests/proof/setup.lua` is the only coupling to the renderer: it loads
`wowproof` from the library (see above), hands it an adapter for the mock and
maps our fonts and textures. A spec can also call `Helpers.Snapshot(name, region)`, which renders only with
`UF_PROOF=1`. CI doesn't render proof; agents render it locally and publish it
with `proof-publish.sh` below.

For a pull request body, `bash scripts/proof-publish.sh <filters>` renders the
matching scenarios, commits their PNGs to the orphan `ui-proof` branch under
`<branch>/` and prints Markdown images pinned to that commit (`--dry-run` skips
the push, `--out DIR` keeps the files).

The images show real anchoring, sizes, colours, bar fill, text, clipping,
texture coordinates and paint order. Blizzard textures and icons
(`Interface\...`) are downloaded on demand from the public
[Gethe/wow-ui-textures](https://github.com/Gethe/wow-ui-textures) mirror,
pinned by the library's `clientdata/forever.json`, into the ignored `.proof-art/` folder. Only
the files a render uses are fetched, and the cache is reused offline. Never
commit that art. `UF_PROOF_ART` picks another cache folder, and
`UF_PROOF_ART_FETCH=0` stays offline. Set `GH_TOKEN` or `GITHUB_TOKEN` if
GitHub's API rate limit bites.

Atlases (`SetAtlas`) come from `tests/proof/atlases.lua`, which the library's
`scripts/atlas_catalog.py` generates from Wago's `UiTextureAtlas`,
`UiTextureAtlasMember` and `UiTextureAtlasElement` exports for its pinned
Forever build. It keeps only the atlases the addon and oUF elements name: dashed
string literals in files that mention atlases, plus `"prefix-" .. value`
concatenations. Where an atlas has several members, it takes the 1x one and
prefers Forever's `-c60` variant. The sheets are downloaded by file ID from
Wago for the same build into `.proof-art/casc-<build>/`. Don't edit the
generated table:

```sh
python3 -B .wut/scripts/atlas_catalog.py --fetch --output tests/proof/atlases.lua \
	--scan 'UnitFrames*/*.lua' 'UnitFrames*/[!L]*/**/*.lua' 'UnitFrames/Libs/oUF/elements/*.lua'
```

Add `--check` to verify the committed table instead of writing it. The suite
only checks its build against the library's pin (`atlas_catalog_spec`).

Regenerate after adding a `SetAtlas` call. A name the table lacks draws as a
placeholder.

3D portraits (`PlayerModel`) can't be rendered headlessly, so `Setup.Model`
stands in a picture for the unit the model shows, keeping the model's alpha,
model alpha and dead/ghost desaturation. Proof renders Forever's **Classic**
experience preset (original "SD" character models) by default;
`UF_PROOF_PRESET=enhanced` renders the HD one. For each preset it first looks
for a capture of the default portrait,
`<preset>/<Sex>-<Race>.png` (`Pet`/`Monster` for non-players), in the private
folder `UF_PROOF_PORTRAITS` (default `nas:/volume1/Game/unit-frames/proof-portraits`,
fetched over `ssh` into `.proof-art/portraits/`; also a local folder or an
HTTPS URL; skipped when `CI` is set or `UF_PROOF_ART_FETCH=0`). Captures are
Blizzard art: keep them in that folder, never in the repo. Without a capture
it falls back to Blizzard's static HD portrait
(`Interface\CharacterFrame\TemporaryPortrait-Male-<race>`) from the mirror.

`scripts/portrait-capture` renders the Classic captures: the 1.12 character
model through [classic-wow-model-viewer](https://github.com/JollyGrin/turtle-wow-model-viewer)
(MIT, three.js) in Playwright's headless Chromium shell (SwiftShader). It
replicates the client's `SetPortraitZoom(1)` view rather than inventing one:
the field of view and viewing direction come from the portrait camera (type 0)
of the pinned build's own M2 (`--m2`, human male 119940, fetched from Wago),
frozen at the first frame of Stand. The library's Stand pose leans the head
forward where Forever's doesn't, so the camera aims at the posed head (skinned
vertices) and `TURN`, `HEAD_SHARE` and `CENTER_DROP` in `capture.mjs` are
calibrated against an in-game player frame. The model is bald (hairstyle
geoset 1, as the library's default hair leaves a scalp gap), on a transparent
background matted from a black and a white render. It needs Node, ImageMagick
and a headless shell under
`~/.cache/ms-playwright` (`npx playwright install chromium-headless-shell`,
or `CHROME=<path>`). The model files come from the library's demo CDN
(`--cdn` or `PORTRAIT_CDN` for another), so render once and store the result
with the other captures:

```sh
cd scripts/portrait-capture && npm ci
node capture.mjs human male /tmp/Male-Human.png        # --hair N, --size 256
ssh nas 'cat > /volume1/Game/unit-frames/proof-portraits/classic/Male-Human.png' < /tmp/Male-Human.png
rm -rf ../../.proof-art/portraits                        # re-fetch on the next proof run
```

Previews always show the player's own model (the portrait driver's sample is
`"player"`), so every sample portrait is the mocked Human. `player-dead`,
`focus-portrait` and `pet-portrait` cover the portraits that are off by
default.

Still drawn as dashed placeholders:
- art the mirror lacks, listed in `.proof-art/missing-<commit>.txt`
- atlases the generated table lacks

### Pull request checks

The [Tests workflow](.github/workflows/tests.yml) runs for pull requests and
manual dispatches, not for pushes, so pushing a branch stays fast. It installs
LuaJIT, fetches pinned test libraries and checks out the matching Forever
Blizzard source, so API snapshot freshness is checked as well. The workflow
has read-only repository permissions and does not install anything into a
game client.

Branch protection on `main` requires the **LuaJIT test suite** check to pass
before a pull request can be merged. Run `bash scripts/run-tests.sh` locally
when you want feedback before opening or updating a pull request.

### API snapshot and client verification

The mock is the library's `wowmock`, held to its full API snapshot of the
pinned client build (`.wut/wowmock/snapshots/`). `tests/mock/wow.lua` only
extends it with what UnitFrames needs (`Mock.Extend`: the globals cleared on
every install), `tests/mock/ouf.lua` is the oUF stand-in, and
`tests/helpers.lua` loads TOCs through the library's `wowmock.loader`. A mock
gap or a newer client build is fixed in wow-ui-testing (try it here with
`WUT_DIR`), then picked up with a `.wut-version` bump. The library's own CI
regenerates the snapshot from the Blizzard source and compares it.
`tests/spec/contract/api_contract_spec.lua` still checks our side: event names
the addons register and no mock-only helpers in addon code.

Add regression tests for fixes. Keep mocks faithful to native restrictions;
do not weaken them to make an implementation pass. Offline tests cannot
prove rendering, taint safety or combat behaviour. Verify relevant changes
in game, including repeated toggles, Workbench entry switching and release,
sample/live sources, combat, unit disappearance/replacement, full-health
shields and Edit Mode.

ClickGrid's [reference and validation checklist](UnitFrames_ClickGrid/README.md)
covers its additional group, binding and combat checks.

## Releases and downloads

The [Release workflow](.github/workflows/release.yml) handles version tags and
published GitHub releases. Tags may use either `1.0.0` or `v1.0.0`; prerelease
suffixes such as `1.0.0-beta.1` and `v1.0.0-alpha.1` also work:

```sh
git tag -a v0.1.0 -m 'UnitFrames 0.1.0'
git push origin v0.1.0
```

A tag push runs the full suite with pinned dependencies and the pinned
wow-ui-testing library, builds `UnitFrames-v0.1.0.zip` and its SHA-256 file, and
attaches them to a **draft** GitHub release. Review the notes and publish the
draft when ready. Publishing a release directly also builds and attaches the
ZIP, even if the tag was not previously pushed separately.

For an existing release whose packaging failed, push the repaired tooling to
`main`, then open **Actions > Release > Run workflow**. Select `main`, enter
the existing tag (for example `1.0.0`), and enable **Also upload to CurseForge**
if needed. The rebuild uses current packaging tools but tests and packages
the exact tagged addon files. It replaces the ZIP/checksum assets without
moving the tag or recreating the release. Simply rerunning an older failed
run still uses that run's old scripts.

The ZIP has seven top-level addon folders, ready to extract into
`Interface/AddOns`; no additional containing project directory is used: the
five UnitFrames addons, whose TOC versions come from the tag, and `FramesUI`
and `FramesUI_Widgets` at the commit the tag's `.framesui-version` pins.
Library Lua/XML, fonts, license files and notices are included. Tests,
developer scripts and reference checkouts are excluded. The bundle validator
checks TOC and nested XML references, Lua syntax, versions, font files and
license notices before the archive is created. It also fails without the two
FramesUI addons, on a FramesUI older than `REQUIRED_MINOR` and on a copy
embedded in another addon.

FramesUI has no CurseForge project of its own, so the ZIP is how players get
it. Another addon that ships it writes to the same two folders, and the one
installed last wins. If that leaves an older FramesUI, `Core/UI.lua` says so
in chat and draws the legacy border.

GitHub's generated source archives are not installable release bundles.
Releases in a **private** GitHub repository are visible only to people with
repository access. Make the repository public if GitHub should host public
downloads; CurseForge can host downloads while the GitHub repository stays private.

To package an existing tag locally, first populate the library folders and
run tests, then:

```sh
bash scripts/run-tests.sh
bash scripts/release.sh v0.1.0
```

The default output directory is ignored `.release/`; pass a second argument
to choose another directory. Existing artifacts are not overwritten. The
script packages committed addon files from the requested tag, excluding dirty
or untracked source files, and embeds the current local library copies.
Use a fresh checkout with `scripts/setup-test-libs.sh` for the pinned
dependencies used in CI. Packaging itself does not run the test suite or
install anything into a client.

### Optional CurseForge publishing

Register one WoW addon project for the entire UnitFrames bundle through the
[CurseForge author dashboard](https://authors.curseforge.com/#/projects/create/choose-game).
Use the README's feature description, the repository's
[PolyForm Noncommercial license](LICENSE) and your own project icon. If the
license is not listed, CurseForge's Custom License field can contain the
existing license text. Project creation and file approval are handled by
CurseForge; see [their submission guide](https://support.curseforge.com/support/solutions/articles/9000197241-creating-and-submitting-a-project).

Before enabling uploads, check that CurseForge lists a compatible **Forever**
game version. Interface `16001` is not a CurseForge game-version ID. Do not
choose Retail or Classic versions just to get an upload accepted. If Forever
is not supported yet, keep CurseForge publishing disabled and distribute
through GitHub releases.

In GitHub **Settings > Secrets and variables > Actions**, configure:

| Kind | Name | Value |
|---|---|---|
| Secret | `CF_API_TOKEN` | Upload API token from the [CurseForge API token page](https://authors.curseforge.com/#/api-tokens) |
| Variable | `CF_PROJECT_ID` | Numeric ID of your registered project |
| Variable | `CF_GAME_VERSION_IDS` | Compatible numeric game-version IDs, comma-separated, without spaces |
| Variable | `CF_ENABLED` | `true`, only after the project and version mapping are ready |

The upload API's `/api/game/versions` endpoint lists version IDs; use your
token as the `X-Api-Token` header. The uploader checks that your configured IDs
exist. You must select the correct client flavour yourself. See the official
[upload API documentation](https://support.curseforge.com/support/solutions/articles/9000197321-curseforge-api).

Publishing a GitHub release uploads the same tested ZIP to CurseForge when
`CF_ENABLED` is `true`. Tag pushes only create the draft and do not upload to
CurseForge. Alpha tags upload as alpha, other prerelease tags as beta, and
stable tags as release. A release marked prerelease in GitHub uploads as beta
even without a prerelease suffix. CurseForge receives the GitHub release notes
as its changelog. Missing credentials or invalid configuration fail the upload
job, while the GitHub ZIP remains available.

To inspect upload metadata without a token or network request:

```sh
CF_PROJECT_ID=123 CF_GAME_VERSION_IDS=456,789 \
  bash scripts/publish-curseforge.sh --dry-run .release/UnitFrames-v0.1.0.zip v0.1.0
```

These IDs are examples, not actual project or compatible game-version IDs.
No project registration, release publication or CurseForge upload is done by
running the packaging tests.

## Installing a local build

Validate the actual target directory first. The default client's AddOns path is:

```text
/mnt/data02/Games/Faugus/battlenet/drive_c/Program Files (x86)/World of Warcraft/_forever_/Interface/AddOns/
```

Check symlink targets before copying. For incremental updates, use
`rsync -ai` on each changed addon folder without `--delete`, then verify
with `rsync -anic`. This preserves extra files but does not remove stale ones;
intentional removals need separate handling.

`scripts/install.sh` discovers top-level addon folders from their TOCs. It
supports `WOW_DIR`, named addon arguments, `--link` and `--uninstall`.
**It removes each existing targeted addon directory before copying or linking;
`--uninstall` removes it too.** SavedVariables under `WTF/` remain intact,
but other files in those addon folders are replaced. Installing `UnitFrames`
also puts the pinned `FramesUI` and `FramesUI_Widgets` folders from
`.framesui` beside it, unless the client already has a FramesUI with the same
or a newer MINOR. `--uninstall` leaves FramesUI, since other addons use it.
A client restart is needed the first time FramesUI is installed.

`--host <ssh destination>` does the same on another machine, for a client
that runs elsewhere than the checkout: `scripts/install.sh --host arch
UnitFrames_Onboarding`. It needs key-based SSH login and rsync on both ends;
`WOW_DIR` then names the path on that machine (same default). `--link` is
local only.

Use `/reload` for changed Lua in existing files. Restart the client for new
TOC-listed files or new media/font assets. Keep repository edits and game
installation distinct when reporting changes.

## Component and preview structure

Components own their children explicitly with `Own`; releasing a composition
releases its children and pending work. Theme refresh applies at composition
roots, while runtime bindings manage their own refresh. Keep visual components
independent of oUF and feed sample values through the shared row writers in
`Units/Rows.lua`; non-oUF live previews use its calculator-based live writers.

A unit frame's optional parts (portrait, castbar, auras, raid target) are
declared once in `UnitFrame.PARTS` and reached with `UnitFrame:GetPart(key)`;
edge icons, including companions', join
the frame's `DecorationStack` (`UnitFrame:GetDecorations()`); the Units layer keeps one oUF binding and
one sample feeder per part key, and Edit Mode quick settings read the unit
schema. Derive new definitions with `Units:Derive`, overriding rows by key.

`IconPlacement` shares placement descriptors and adapts the companion's flat
settings without changing saved keys. `ReadyCheck` owns the shared ready-check
timeline (`UnitFrame:GetReadyCheck()`); companions use its `Attach` / `Detach`
to lend an icon while retaining its component ownership. The Units adapter owns live
element rebinding when the attached icon's availability changes.

Settings are written through stores (`Core/Store.lua`): set, replace and reset
in one place with optional validation and one change event, plus a derived
inspector target. Work blocked by combat goes through the ordered
`Core/AfterCombat.lua` queue; casts for unit frames and live previews share
`Units/Cast.lua`.

`BuildSchema` and `UnitFrameLayout.Compute` build settings and measure unit
geometry without creating frames. Decorations use `GetLayoutContext` for
configured portrait bounds rather than reading native artwork dimensions.
`CastbarLayout.Compute` similarly measures icon/bar layout before native
anchors are applied; portrait-only settings visibility belongs to UnitFrame.
Flowing auras and ClickGrid's icon markers share `Components/AuraIcon.lua`, but
retain their separate selection, container and lifecycle policies.

ClickGrid's buff markers are three files under `UnitFrames_ClickGrid/Auras/`:
`Markers.lua` (the settings and the list), `Looks.lua` (one entry per look) and
`Slots.lua` (the native slots and samples of one member). The list is saved as
`slots.slot1` to `slots.slot8`. The first three keys, with their defaults, are
the fixed slots of older profiles, so those need no migration. Containers and
slots are never freed: each cell makes one container with its first marker and
one slot per marker, outside combat, and unused slots are switched off.

To measure four markers per cell, run `/uf perf raidfight` once without markers.
Then place the druid set, which works on every class, and run it again. The
report compares the two runs. The fight cannot send events to native aura
containers, so it shows only what markers cost our own code, not Blizzard's work
per aura change:

```text
/run local c=UnitFrames.ClickGrid;c.Config.settings:Edit("slots",function(s,r)c.BuffPresets.EditSlots(s,r,"heals","markers","DRUID")end)
```

Workbench separates its controller (`Workbench.lua`), presentation (`View.lua`),
settings navigation (`Sections.lua`) and active preview lifetime
(`PreviewSession.lua`). A session owns its data cache, callbacks and teardown;
cached inspector pages dispatch through their current target. Entries declare
the events that restyle them (`refreshOn`) and build handles with
`Workbench.Composite` or `Workbench.ComponentHandle`.

Entries can declare `settingsPages` that refer to existing schema paths; the
inspector retains original defaults, visibility context, override highlighting
and writes. Generated navigation remains the default. Discarded pages release
their controls and callbacks, while cached pages remain reusable.

Text slots compose single-value sources (`Core/TextSources.lua`) through one
composer (`Core/TextTemplate.lua`) used by oUF tags, live previews and samples
alike; format ids are presets over those sources (`Core/Formats.lua`). Fully
available presets bind their shared `[uf:<id>]` tag; custom slots bind a
reusable handle tag (`Units/TextTags.lua`). Sources declare what they need
(player-only values), slots receive what their frame provides as
`textContext`, and both the inspector and the compiled template use that.
`tests/fixtures/formats_golden.lua` records every preset's historical output.
See `docs/todos/04-design-text-slots.md` for the design.
`Units/TextEvents.lua` owns the events of every tag (`TextEvents.Events`, not
`oUF.Tags.Events`): each unit button registers them for its own unit and
queues its own texts, which update once on the next rendered frame.

ClickGrid owns refresh of all its registered previews. Its Workbench watches use
`notifyOnly` for inspector/stage updates, avoiding another style/data refresh.
Preview source transitions clear previous sample effects explicitly; missing
live units and hidden cells disable their native aura subscriptions.

## Performance verification

Run `luajit scripts/performance-probe.lua` for a deterministic mock census of
ClickGrid schemas, widgets, death/ready-check reflows, inactive-layout refreshes
and warmed preview copies. The same script can run from a baseline checkout
using unchanged libraries. Mock counts do not measure WoW CPU, native memory,
rendering or taint. The probe leaves Workbench unloaded during its runtime
census, then explicitly creates a preview for the final workload.

The performance tools are an addon of their own, `UnitFrames_Perf`: the
`/uf perf` and `/uf check` commands and their reports, saved in
`UnitFramesPerfDB`. It is load-on-demand and not in releases, so players load
neither its code nor its reports. The first command of a session loads it. A
login loads it only for an armed startup measurement or an open in-game check.
The core keeps the hooks runtime code calls (`UnitFrames/Core/Perf.lua`):
`Count`, `Startup` and the ones that do nothing until the tools replace them.
`scripts/install.sh` and `scripts/build-dev.sh` include it; the client sees a
new addon folder only after a restart. Without it, the commands say so.
`/uf perf combat` arms a report for the next complete combat, with counter and
profiler threshold changes, and `/uf perf cancel` stops any observation.

`/uf perf` samples coarse Lua memory outside timed operations and reports
recent profiler milliseconds per tick, session peaks and session threshold
counts. `/uf perf watch 60` reports threshold deltas and addon-owned operation
counts over one bounded observation window; it does not report a window peak
or treat ticks as rendered frames. `/uf perf measure units|clickgrid|preview|schema|auras|create`
actively runs one prepared operation outside combat and reports native elapsed
milliseconds and allocated/deallocated bytes. Cancel a watch before measuring.
Optional APIs have capability checks. Reports print separate top-15 rankings by
exclusive time and allocation; phase entries include cache hits and are distinct
from build counters. Resolution and child-config summaries show calls, builds
and shared hits. Cold schema construction, oUF driver/tag binding, native unit
spawning and Edit Mode registration have separate attribution.

Successful active measurements retain their complete phases, counters, timing,
allocations and environment/settings context under
`UnitFramesPerfDB.perfMeasurements["measure units"]` (or the corresponding
operation title). Each title retains only its latest successful measurement.
`/uf perf startup` arms measurements for unit and ClickGrid startup on the next
reload; these use the `"startup units"` and `"startup clickgrid"` titles. New
TOC files require a client restart after installation before using the commands.

`/uf perf edit indicators|titles|spacing|member|target|slots|bindings` measures
one representative ClickGrid edit through the real settings store and its
callbacks, then restores the original store overrides outside the timed call.
The probes toggle the phase indicator or titles, adjust horizontal spacing,
member/target width or first-marker size by one schema step, or switch the first
friendly click action between target and assist. They require prepared ClickGrid,
enabled profiling, no active observation/suite and no combat. Reports are saved
as `"edit indicators"`, etc., including the edited path, previous effective value,
probe value, original overrides and restoration result. These costs include
store validation and synchronous callbacks; compare the same probe before and
after targeted refresh work. Restoration also runs if measurement/reporting
fails. Creating an enabled native feature can retain its widgets after restore;
use fresh reloads when comparing cold creation, independently of warm edit costs.

`/uf perf suite baseline` automates schema, unit and prepared ClickGrid refresh
measurements outside combat. Each operation runs two warmups and ten recorded
calls, at most one per frame with a minimum 0.1-second interval. Creation tests
remain separate because released engine widgets survive until reload. Keep
targets and preview state stable for comparable results. Combat, roster or
configuration changes cancel the run, as does profiler deactivation.

`/uf perf suite report` prints the latest attempt. Its structured data persists
under `UnitFramesPerfDB.perfSuiteReport`, including completion status, raw
samples, timing/allocation summaries, exclusive phases, counters, environment
and settings context, and endpoint snapshots. The context also records selected
ClickGrid layout, target visibility, prepared/active frame counts and preview
count. Active frames belong to enabled layout headers; they may be hidden while
solo. Builds with missing/unknown commit metadata are labelled unidentified;
record the installed revision before comparing them. Local copies currently
retain the repository TOC metadata, so a `dev` version alone identifies no revision.

Each attempt replaces the latest report. Before replacement, an existing completed
report is automatically copied to `UnitFramesPerfDB.perfSuiteBaselineReport`
if no comparison baseline exists. `/uf perf suite save` explicitly replaces that
comparison baseline with the latest completed report; `/uf perf suite saved`
prints it. Partial/failed attempts cannot be explicitly saved as baselines.
`/reload` writes diagnostics to SavedVariables; save an external copy for longer
history. Suite summaries exclude warmups and include synchronous operation costs
only. Capture a fresh baseline after attribution changes so profiler overhead
is consistent across later optimization comparisons.

Every performance command starts with a labelled `============` divider,
including suite report/save, help, acknowledgements and rejected requests.
Asynchronous suite/watch/combat results have their own report divider.

`/uf perf capture` is the combined warm capture: five blank chat lines,
then the normal two-warmup/ten-run baseline, followed by one detailed schema,
units and prepared ClickGrid measurement. The entire capture uses the same
one-operation-per-0.1-second scheduler and combat/configuration/roster cancellation
rules. Detailed calls are excluded from baseline statistics and counters;
their reports use the usual `perfMeasurements` titles. ClickGrid is skipped
when unprepared. Wait for the final combined-capture status, then `/reload`
and tell the agent the reports are saved. Startup, creation probes and
settings-edit probes remain explicitly separate operations.

Every report is also kept as plain text: `UnitFramesPerfDB.perfText[title]`
holds the client build, addon version, time and one line per chat line, and a
read-only box shows the reports of that frame. Its Copy button selects the
text for Ctrl+C. After measuring, `/reload` or log out to flush
SavedVariables, then read the saved diagnostics from the repository root:

```sh
luajit scripts/read-perf.lua '/path/to/WTF/Account/ACCOUNT/SavedVariables/UnitFrames_Perf.lua'
luajit scripts/read-perf.lua '/path/to/UnitFrames.lua' suite
luajit scripts/read-perf.lua '/path/to/UnitFrames.lua' saved
luajit scripts/read-perf.lua '/path/to/UnitFrames.lua' 'measure clickgrid'
```

A `UnitFrames.lua` path reads the `UnitFrames_Perf.lua` next to it; files
from older builds, with the reports in `UnitFramesDB.global`, still read.
The default selection is `all`: the latest suite and all saved active/startup
measurements. `saved` selects the pinned comparison baseline. The reader prints
all measurement phases, reusing the addon's formatting, without writing to the
saved file or printing unrelated profiles/logs. The source chunk loads into an
empty environment; use the client-generated text SavedVariables file. Check
report timestamps to distinguish the latest in-memory measurements from the
last disk flush. This reader works with the existing P0 saved-report format;
no addon update is needed to read reports already written to disk.

### Fake raid fight (`/uf perf raidfight`)

`/uf perf raidfight [seconds]` gives the CPU and memory cost of 40 ClickGrid
cells in a fight. It runs solo and out of combat, for 30 seconds by default
(10 to 300). `/uf perf cancel` stops it. A run needs ClickGrid on and the
native profiler. Combat, a roster change, a loading screen or a changed
setting also ends it, without a result.

The command builds the raid headers as a raid does and shows their 40 real
cells on the player. It then calls the cells' event handlers at these fixed
rates. The rates are for all 40 members together:

| Event | Per second | Source |
| --- | --- | --- |
| `UNIT_AURA` | 215 | Danders Frames 4.2.8: 36,360 events in 338 s with 20 players, 5.38 per member |
| `UNIT_HEALTH` | 120 | assumed, 3 per member |
| `UNIT_POWER_UPDATE` | 60 | assumed, 1.5 per member |
| `UNIT_POWER_FREQUENT` | 60 | assumed, 1.5 per member |
| `UNIT_HEAL_PREDICTION` | 40 | assumed, 1 per member |
| `UNIT_ABSORB_AMOUNT_CHANGED` | 20 | assumed |
| `UNIT_IN_RANGE_UPDATE` | 10 | assumed |
| `UNIT_THREAT_SITUATION_UPDATE` | 8 | assumed |
| `UNIT_FLAGS` | 4 | assumed |

They live in `UnitFrames_Perf/RaidFightReport.lua`. A changed rate makes older
results incomparable. The total number of events does not depend on the frame
rate. Each cell has its own spelling of the `player` token (`Player`,
`pLayer`), because unit tokens ignore case. Code that compares or indexes the
unit then sees 40 members.

To repeat a number:

1. Use a new profile for the default settings. The profile's settings change the cost.
2. Disable other addons. Close the Workbench.
3. `/reload`, leave the group, and stand still in a quiet place with full health and mana.
4. Type `/uf perf raidfight`. Do not touch anything until the report box opens.
5. Click Copy, or click Reload to write the report to SavedVariables.
   `luajit scripts/read-perf.lua <file> raidfight` prints the last five runs.

The report has the milliseconds per second, the average and the longest frame,
the memory per second, and the calls, time and memory of each event type. It
also compares the run with the run before it. How to read it:

- **CPU** is the profiler's time of `UnitFrames`, `UnitFrames_ClickGrid` and
  `FramesUI` for every frame. It includes the delayed text updates, polling
  and timers. The other unit frames count too.
- The profiler may book a handler on the addon that called it. A burst of
  known size before the fight finds out which, and the fight adds the time of
  its calls only when it is missing. Memory works the same way.
- **Shared listeners** are frames that get an event of every member, such as
  oUF's text frame. Zero for `UNIT_HEALTH` means that the tool did not find
  that frame, and the result is too low.
- Garbage collection is off during the fight, so the memory number is all that
  was allocated. The time of the collections is not in the CPU number.
- Blizzard's own work in the native aura containers is not in the number.
  Addon code cannot send them events. An addon that reads auras in Lua has
  that work in its own number, so compare with care.
- The values do not change during the fight. Code that skips an unchanged
  value looks cheaper than in a raid.

Afterwards the panel follows your own roster again. The hidden raid cells stay
until `/reload`, as after leaving a raid.

For a before and after comparison, install the older build and put this
`UnitFrames_Perf` beside it. The oldest build that works is v1.9.0, because
older ones have no loader for the addon:

```sh
git worktree add /tmp/uf-v1.9.0 v1.9.0
(cd /tmp/uf-v1.9.0 && scripts/setup-test-libs.sh && scripts/install.sh)
scripts/install.sh UnitFrames_Perf
```

Restart the client after the first installation: it has new TOC files.

Results:

| Build | CPU per second | Average frame | Longest frame | Memory per second |
| --- | --- | --- | --- | --- |
| v1.9.0 | not measured yet (UNIT-112) | | | |

For comparison: Danders Frames measured 43 ms per second in its own 20-player
fight on retail. HealKit claims about half a percent of one core with 40
players, about 5 ms per second, and gives no method.

### FramesUI migration baseline

`perf/baseline/` holds the numbers from before unit-frames draws its chrome
with FramesUI. `performance-probe.txt` is the offline probe output.
`UnitFrames.lua` holds the in-game reports of `/uf perf raid40`. The command
opens the Workbench's ClickGrid preview with 40 static members and runs the
baseline suite. It saves the suite as the comparison baseline, then measures
units, clickgrid, preview, auras and create once each. When it completes, it
shows a Reload button in the report box; the client reloads only on a click. The file keeps only
`UnitFramesDB.global`'s perf entries, so `read-perf.lua` reads it as is.

Specs set no limit on one-time work: how many calls, textures, frames or
bytes it takes to create a frame, start up or change a setting. Read those
numbers from the reports below when you need them. Specs keep two kinds of
check:

- Unchanged input does no work. A `Box` gets no call when a unit frame
  applies the same settings, an unchanged plain threat writes no colour, a
  scale event with the same pixel unit measures nothing, and dispel textures
  register again only when the border's texture set changes.
- Hot paths have a loose limit that only a real regression reaches:

| Hot path | Limit | Spec |
|---|---|---|
| Resting pulse, every frame | under 10 KB in 500 frames, so no table per frame | `unit_border_framesui_spec` |
| Threat event | 4 colour writes per glow piece, no glow layout write | `threat_spec` |
| Health or power event of one raid member | only that member's texts, each once per rendered frame | `clickgrid_event_cost_spec` |
| Roster event, same leader, assistants and roles | 0 `decorationReflow` | `clickgrid_event_cost_spec` |
| Power amount event | 0 colour writes; group cells follow `UNIT_POWER_UPDATE` | `power_events_spec` |
| ClickGrid raid refresh, same settings | 4 `decorationReflow` per frame; aura artwork built per style, not per cell | `clickgrid_refresh_spec` |

To compare a change, run the probe and diff it with the baseline. Then repeat
`/uf perf raid40` on the same character and read both reports:

```sh
luajit scripts/performance-probe.lua | diff perf/baseline/performance-probe.txt -
luajit scripts/read-perf.lua perf/baseline/UnitFrames.lua saved
luajit scripts/read-perf.lua '/path/to/WTF/Account/ACCOUNT/SavedVariables/UnitFrames.lua' suite
```

A different count is not a failure. Look for a clearly slower suite median, or
a counter such as `glowLayoutWrite`, `auraDispelRegister`, `auraButtonStyle`,
`unitLayout`, `rowLayoutWrite` or `decorationReflow` that grows several times
over in a refresh.

#### In-game check (`/uf check`)

`/uf check` walks the plan's client checks in one window and keeps its place
across reloads (`UnitFramesPerfDB.inGameCheck`; the `inGameCheckOpen` flag in
`UnitFramesDB.global` tells a load to read it). It arms the startup
measurement (the Reload click measures it), takes the `/uf perf` snapshot,
and runs `/uf perf raid40` twice. The first run sets the theme's border style
(`borderTexture`, which frames and aura icons inherit) to Blizzard Tooltip and
the second to FramesUI; the profile's own border style then goes back. After each measured step it copies the new perf reports and the suite
report (text and counters) into `inGameCheck.runs[step]`, since the second raid40 writes the same
titles. The by-eye checks take OK, Problem (with a note) or Skip, also in
combat. At the end the answers go to `perfText["in-game check"]` and the
report box. `/uf check reset` starts again. Read the results with:

```sh
luajit scripts/read-perf.lua '/path/to/UnitFrames.lua' check
```

#### Final 40-raid check (UNIT-68, UNIT-69, 2026-12-20)

`/uf check` on build f4606ef, client 1.60.1 71542, test character Thalaron
Neverwinter (solo, the virtual raid: a 40-member static ClickGrid preview).
The baseline is `perf/baseline/UnitFrames.lua` (FUM-12: client 1.60.1
71427, Aethala Wintersong, same preview). The two runs set the theme's
border style (`borderTexture`, which frames and aura icons inherit) to
Blizzard Tooltip and to FramesUI. An earlier pair on 5b305d3 set
`auras.border.border`, which nothing reads, so both of its runs drew
Blizzard Tooltip; its medians matched these.

Suite medians (`/uf perf suite`):

| Operation | FUM-12 baseline | Blizzard Tooltip | FramesUI |
|---|---|---|---|
| schema | 12.010 ms, 621.8 KB | 7.877 ms, 621.8 KB | 7.943 ms, 621.8 KB |
| units | 42.026 ms, 1767.5 KB | 27.068 ms, 1756.2 KB | 27.674 ms, 1756.2 KB |
| clickgrid | 718.322 ms, 20845.2 KB | 475.207 ms, 21170.8 KB | 468.283 ms, 21181.7 KB |

Detailed reports (one run each) and their dispel registrations:

| Report | FUM-12 baseline | Blizzard Tooltip | FramesUI |
|---|---|---|---|
| measure units | 42.866 ms, 1790.9 KB | 27.511 ms, 1894.9 KB | 41.418 ms, 1784.2 KB |
| measure clickgrid | 718.187 ms, 20866.7 KB | 501.485 ms, 21619.7 KB | 501.178 ms, 21371.3 KB |
| measure preview | 65.270 ms, 1688.5 KB | 45.351 ms, 1824.7 KB | 42.502 ms, 1697.4 KB |
| measure auras | 28.374 ms, 1782.9 KB, 80 reg. | 19.423 ms, 1761.4 KB, 80 reg. | 12.784 ms, 1504.1 KB, 40 reg. |
| measure create | 557.334 ms, 34822.2 KB, 800 reg. | 375.885 ms, 34604.4 KB, 800 reg. | 317.161 ms, 31820.9 KB, 400 reg. |

Every median is faster than the baseline in both styles. The FramesUI style
halves `auraDispelRegister` (4 compact pieces per debuff) and allocates less
for auras and the cold preview. ClickGrid suite allocations are 1.6 percent
above the baseline in both styles; `measure clickgrid` now counts 60
`auraButtonStyle` calls (none before). `unitLayout`, `rowLayoutWrite` and
`decorationReflow` did not rise.

Startup (`/uf perf startup`, then /reload): startup units 215.9 ms, 23.4 MB
allocated; startup clickgrid 2886.0 ms, 275.7 MB allocated, 7200
`auraDispelRegister`; cold preview create 478.1 ms. Snapshot after it:
UnitFrames Lua 65005.2 KB, UnitFrames_ClickGrid Lua 8810.6 KB. FUM-12 has no
startup numbers to compare with.

#### Client checks on the test character (UNIT-72, UNIT-76, 2026-12-20)

Run through Remoter on Thalaron Neverwinter (level 1 priest), client 1.60.1
71542, FramesUI v1.47.0. BugGrabberDB logged no UnitFrames or FramesUI error
in sessions 356 to 370 (session 369 has only the lab's intended blocked
`SetFrameLevel` control probe).

| Check | Result |
|---|---|
| FUM-39 threat glow | Aggro-stage red glow in the FramesUI and Blizzard Tooltip styles; the lower stages need another player holding threat |
| FUM-35 chrome | Hover wash in combat; a size change in combat applied after combat; a UI scale change re-measured the Box at the same pixels |
| UNIT-65 legacy glows | Threat glow with FramesUI art around a Blizzard Tooltip target frame in combat |
| FUM-44 profiles | Saved profiles keep their border; a new profile draws the FramesUI Box |
| FUM-32 click spells | A spell on the cursor bound by click on a grid line and on the Friendly action slot; Clear and the tooltips work (Remoter cannot drag) |
| FUL-17 swatches | A = B measured (#285a76, #2e6077); C was not twice as strong (#295c77), followed up by frames-ui-lib plan task p1-9 (milestone fui-glow-opacity) |
| FUM-30 companion copies | AccountManager, MagicMap, Goldrush and FramesUI_Gallery loaded with UnitFrames: MINOR 47 from UnitFrames won, no chat line, no error. The second load order (OptionalDeps edit) was not tested in the game: the owner accepted it untested (plan decision group-checks-untested) |
| FUL-46, UNIT-70 upgrade | Goldrush (MINOR 37) widgets under MINOR 47: MagicMap map and its tab buttons applied with no error; its quest details window not opened (no quest in the log) |
| UNIT-80 threat glow opacity (FramesUI v1.48.0) | Target glow in combat on a Blizzard Tooltip target: opacity 1 (default) halo #3e1f1a, clearly red; opacity 0.4 halo #291e17, near the background, applied in combat. Opacity now takes effect in the client; the default stays at 1, the strongest it can be. Saved as perfText["threat glow opacity"] |
| UNIT-81 dispel glow opacity 0.3 | Not tested in the game: it needs typed debuffs, accepted untested (plan decision group-checks-untested); specs emulate the one-alpha rule for the ClickGrid dispel glow, the legacy halo and the FramesUI halo |
| FUM-40, FUM-41 debuff tint and halo | Not tested in the game: the owner accepted it untested (plan decision group-checks-untested); it needs typed debuffs |
| FUM-42 panel resize in combat | Not tested in the game: the owner accepted it untested (plan decision group-checks-untested); it needs a real group. Milestone criterion 4 now reads: the agent-run combat checks passed and these four are recorded as accepted untested |

#### Threat, glow and scale handlers in combat (UNIT-86)

`/uf perf combat` and `/uf perf watch` time the event handlers. Each
`handler <key>` line gives the calls, the total and the longest run in
milliseconds: `threat` (unit frames), `threatGrid` (ClickGrid cells) and
`scale` (the one UI scale and screen size watcher, `ns.UI:OnPixelChange`).
Counters: `threatGlowWrite` and `threatGlowSkip` per threat colour written or
skipped, `glowColorWrite` per `Glow.SetColor`, `gridDispelRegister` per
ClickGrid dispel piece registered, `lowHealthWrite` per low health warning
update. `decorationReflow <- File.lua:line < ...`
names the two lines that asked for each reflow. These lines exist only in the
two observation windows, because `debugstack` allocates.

Changes:

- A threat event with a plain status or percent equal to the last one writes
  nothing. Secret values always write, because they cannot be compared.
- A ClickGrid cell colours only the shown presentation (highlight or glow). A
  style switch writes the last colour to the new presentation.
- Border boxes and aura borders re-measure from one watcher, and only when
  UIParent's pixel unit changed. FramesUI's own `RefreshAll` on these events
  is in the pinned library and is not changed here.
- The 75 `decorationReflow` calls in 10 s solo: from the code, the requester
  is `PendingDamage:UpdateLethal`. Every health update and DoT draw on the
  target asked for a reflow. Now only a change of the kill icon's gate asks
  for one. Confirm it in game with the `decorationReflow <-` lines.

Offline numbers (`luajit scripts/threat-probe.lua` under the mock, 45
ClickGrid cells, 10 threat events with an unchanged status per cell; the mock
counts `SetVertexColor`, `SetAlpha`, `Show`, `Hide` and `SetShown`):

| Case | main (d69f2cb) | UNIT-86 |
| --- | --- | --- |
| ClickGrid cells, glow style | 3600 writes (8 per cell and event) | 0 |
| ClickGrid cells, highlight style | 0 counted (the mock does not log the highlight write) | 0 |
| Target frame, 10 events | 80 writes | 0 |
| Scale event with the same pixel unit | 0 counted | 0, both re-measure loops skipped |

In-game numbers: run `/uf perf combat` with the 40-member preview open or in a
group, before and after this change, and add the `handler` lines and the
`decorationReflow` total here.

#### Health updates (UNIT-113)

`Units/HealthUpdate.lua` replaces the update of oUF's Health element through
its `Override` and `UpdateColor` hooks. `UNIT_HEALTH`, `UNIT_MAXHEALTH`,
`UNIT_HEAL_PREDICTION`, `UNIT_ABSORB_AMOUNT_CHANGED` and
`UNIT_HEAL_ABSORB_AMOUNT_CHANGED` only queue the frame (`Core/FrameQueue.lua`).
The next `OnUpdate` runs one update per queued frame. A new unit, a shown
frame, the end of a loading screen, `UNIT_CONNECTION` and a refresh update at
once. The dead and offline look and ClickGrid's death icon queue `UNIT_HEALTH`
the same way.

The bar changes colour on `UNIT_FACTION`, `UNIT_CONNECTION`,
`UNIT_NAME_UPDATE` (the class can arrive with the name) and full updates. In
gradient mode it also changes colour with each health update.

Counters: `healthEvent` per queued value event, `healthUpdate` per update. The
`health` timing in `/uf perf combat` and `/uf perf watch` covers one update
with its overheal and DoT damage work, without the colour.

The bar takes one heal prediction per update. The overheal levels still take
one for the raw amount and one per level, four by default.
`Overheal.SHARE_PREDICTION` (`Components/Overheal.lua`) makes them read the
bar's own prediction, with other clamp options between the reads. It is off
until the client shows that `GetIncomingHeals` follows an option changed after
the prediction. To test it, cast a heal on yourself at full health and run
this before the cast ends:

```
/run local c=CreateUnitHealPredictionCalculator()UnitGetDetailedHealPrediction("player","player",c)for p=3,6 do c:SetIncomingHealClampMode(p<4 and 1 or 0)c:SetIncomingHealOverflowPercent(p/4)print(c:GetIncomingHeals())end
```

It prints the raw amount first, then the amounts for 100, 125 and 150 percent
of maximum health. The switch may go on when these are the whole heal, 0, and
then at most 25 and 50 percent of maximum health. Four equal lines mean that
the client keeps the first result: remove the switch then. Use a heal larger
than a quarter of maximum health to tell the last two apart.

The numbers of the fake raid fight before and after this change are still to
be recorded here.

#### Units without events (UNIT-117)

`targettarget`, `focustarget` and ClickGrid's member targets get no unit
events, so oUF updates them on a timer, by default every 0.5 seconds.

- `Units/TargetFollow.lua` updates the target of target and focus target frames
  at once on `UNIT_TARGET`, `PLAYER_TARGET_CHANGED` and `PLAYER_FOCUS_CHANGED`.
  Between those events a child frame of each (`TargetFollow.pulses`) reads
  health, power and texts every 0.1 seconds. Everything else follows with
  oUF's full update every 0.5 seconds, which also rebuilds the aura icons.
- `Units/PollTurns.lua` updates member targets in turns. Each visible target
  still gets one update per 0.5 seconds. At 60 frames per second, 40 targets
  are one or two updates per rendered frame.

Outside combat the event also shows or hides the frame. In combat an absent
unit makes the frame transparent at once. A new unit on a hidden frame waits
for the game's unit watch, which looks every 0.2 seconds
(`SecureStateDriver.lua`).

Estimated cost, not yet measured in game: one full update takes about 0.05 ms.
That is 90 updates with 3.19 ms in `oUF elements` and 1.21 ms in `oUF tags` in
`perf/baseline/UnitFrames.lua`, with the profiler on.

| Frames | Before | After |
| --- | --- | --- |
| Target of target and focus target | 4 full updates per second, 0.2 ms | 4 full updates and 20 readings of health, power and texts per second, at most 1.2 ms |
| 40 member targets, per second | 80 updates, 4 ms | the same |
| 40 member targets, longest rendered frame at 60 per second | 40 updates, 2 ms | 2 updates, 0.1 ms |

`/uf perf combat` times the event updates as `handler targetFollow`.

#### Aura icon census (FUM-43)

Frames and textures that one aura button makes for its icon frame, border
and halo, counted from `AuraIcon` at the time. No spec pins them. The icon,
cooldown and texts are the same in every style.

| Style | Frames | Border textures | Halo textures | Registrations |
|---|---|---|---|---|
| Before FUM-40, any legacy edge | 5, plus the edge overlay | 8 + 8 on the second backdrop, plus a background: up to 18 | 1 holder (sliced) | after every border apply |
| Legacy edge, buff | 4, plus the edge overlay | 8, plus a background | none | none |
| Legacy edge, debuff | 5, plus the edge overlay | 8 + 8, plus a background | 4 or 8 FramesUI glow pieces on 1 holder (UNIT-65) | when the texture set changes |
| FramesUI, icon up to two border cells | 3 | 4 | 4 glow pieces, no holder | when the texture set changes |
| FramesUI, larger icon | 3 | 8 | 8 glow pieces, no holder | when the texture set changes |

Dispel glow opacity never sits on a piece the engine tints: the client keeps
one alpha per texture, and the tint (a vertex colour with alpha) would replace
it (UNIT-81). A legacy halo and the ClickGrid dispel glow put it on their
holder frame; the FramesUI halo, which has no holder, registers its pieces
with a dispel curve whose alphas carry it (`AuraIcon.DispelCurve(colors,
alpha)`), and an opacity change renews only the glow registrations.

A FramesUI icon with only one side above two cells draws 6 pieces. A
compact border cannot change size: each icon size a button draws keeps its
own pieces, hidden while unused. `auraGlowRegister` counts the halo's share
of `auraDispelRegister`; it stays 0 while the debuff glow is off.

The offline probe (default legacy style) counted 16336 mock frames on
7d41ad5 and 12838 after UNIT-62.

The FUM-43 client check runs `/uf perf raid40` twice on the same character:
once with the aura icon border on a legacy style, once on FramesUI. Compare
`measure auras`, `measure clickgrid` and `auraDispelRegister` with
`perf/baseline/UnitFrames.lua`, which has 80 registrations for 20 buttons.

### Load clock

`/uf perf` cannot see file loading or the time between the first file and the
first drawn frame. `scripts/load-clock.py` measures both on the installed
copies, with no client restart:

```sh
# on the client machine
scripts/load-clock.py '/path/to/Interface/AddOns' apply     # then /reload twice
luajit scripts/read-load-clock.lua '/path/to/WTF/Account/ACCOUNT/SavedVariables/UnitFrames.lua'
scripts/load-clock.py '/path/to/Interface/AddOns' restore   # then /reload
```

It marks every Lua file of the UnitFrames addons, of the FramesUI and
FramesUI_Widgets addons and of every FramesUI copy another addon still
embeds, the `ADDON_LOADED` timeline, both `Perf:Startup` calls and the
first five frames. Each load is one run in `UnitFramesDB.global.loadClockRuns`.
The reader prints the time per addon folder, the slowest files, the timeline
and every loaded addon's profiler metrics and Lua memory.

#### Startup measurement (2026-12-21)

Build d69f2cb, FramesUI v1.48.0, client 1.60.1 71542, Thalaron Neverwinter,
solo, 11 addons loaded. Five reloads, three with the Blizzard Tooltip border
and two with FramesUI. Times are from the first mark to the first frame.

| Part | Blizzard Tooltip | FramesUI |
|---|---|---|
| First mark to first frame | 6.1 to 6.4 s | 5.3 to 5.4 s |
| ClickGrid startup (`CG:Start`) | 3.45 to 3.58 s | 2.69 to 2.75 s |
| Unit frame startup (6 frames) | 251 to 273 ms | 214 to 242 ms |
| UnitFrames files, libraries and `ADDON_LOADED` | 139 to 144 ms | same |
| of that, the embedded FramesUI copy | 62 to 67 ms | same |
| Every other FramesUI copy (4 addons) | 23 to 33 ms each | same |

ClickGrid startup builds all nine headers (135 cells) while solo. The armed
report (`/uf perf startup`, FramesUI border, 2721 ms) counts 2115 aura
buttons created, 1800 styled and 3600 dispel registrations (7200 with the
Blizzard Tooltip border); the aura phases take about 1580 ms of it and it
allocates 255 MB. The UnitFrames copy of FramesUI (MINOR 48) lost to a newer
copy on this client and still cost 62 to 67 ms: the client compiles all 48
files of every copy. Ten seconds of solo combat cost 0.057 ms per profiler
tick with no tick over 5 ms. There is no startup measurement from before the
FramesUI migration to compare with.

#### Cell parts on first use (UNIT-116)

The group bar definitions (member, target, pet) set `lazyParts`. Their
`UnitFrame` creates a part from `UnitFrame.PARTS`, or a row's text, the first
time its `enabled` option is on, and keeps it for later toggles. Texts of a
switched-off row wait for the row. The unit frames themselves still create
every part they offer. `GetPart(key)` and `GetText(key)` return nil for
something never switched on, so callers check. Live cells defer `Apply` in
combat, so a part switched on in combat appears when it ends.

A default member no longer creates its portrait shell, castbar, aura bar or
the texts that are off. The DoT damage holder is also created on first use,
on every health bar. The three overheal levels are on by default and stay.

| One default cell | Before | After |
|---|---|---|
| Time, without auras | about 8 ms (2026-12-21) | not measured yet |
| Lua memory | not measured yet | not measured yet |
| Mock objects per bar (offline probe) | not measured yet | not measured yet |

To fill the table, install c85b984 (before) and then the new build. On each,
with the same profile, solo and without targets, `/reload` and run
`/uf perf measure create` twice. The first run also builds schemas; take the
second. It builds five preview cells, so divide the milliseconds and the
allocated bytes by five. The samples include aura icons, so compare the two
builds with each other, not with the 8 ms. For the object counts, run this
version of `scripts/performance-probe.lua` in both checkouts and compare its
`one default ... bar` lines.

Schemas returned by components are immutable metadata. Definition-created
frames explicitly share schema ownership, including row text contexts;
arbitrary caller specs retain independent dynamic schemas. Derive a definition
before construction to alter its structure. Copy a schema before editing it;
user overrides and resolved configuration remain private per instance.

ClickGrid prepares enabled portrait backends during deferred style application,
before any combat assignment, and reuses them on subsequent toggles. Other
portrait callers retain eager backends. Retained headers absent from the
selected layout disable raid eligibility, oUF elements, native aura feeds and
tags; reactivation reapplies the latest style and bindings before restoring
raid eligibility. Party and selected raid headers stay prepared even when
currently hidden by roster visibility.

Client verification still needs real combat, subgroup/flat/tank switches,
profile changes, missing/reassigned members, ready-check fades and portrait
cast coverage, sample/live/source transitions and release, Edit Mode and
full/damaged-health shields in both placements. Compare warmed S1–S8 runs at
fixed client settings; offline counts establish removed work, not FPS gains.

## Adding fonts

1. Copy a static `.ttf`/`.otf` file (one per weight) and its licence into
   `UnitFrames_Media/Fonts/`.
2. Add `{ "Name in the picker", "File.ttf" }` to the list in
   `UnitFrames_Media/Media.lua`.
3. Deploy the changed media addon using the installation guidance above,
   then restart the client.
