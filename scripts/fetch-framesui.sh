#!/usr/bin/env bash
# Fetches FramesUI-1.0's two addons (this repository's FramesUI/ and
# FramesUI_Widgets/ folders) at the commit an addon pins, for its specs, its
# dev client and its release ZIP. The addon depends on them (## Dependencies:
# FramesUI) and loads no file of theirs itself. Addon repos keep a copy of
# this script as scripts/fetch-framesui.sh; run it from the addon's root.
#
#   bash scripts/fetch-framesui.sh           fetch where a copy is missing or stale
#   bash scripts/fetch-framesui.sh --check   fail when a copy differs from the pin
#
# .framesui-version: the first non-comment line starts with the commit's full
# SHA (a release tag may follow as a comment). A further non-comment line
# names the folder that gets FramesUI/ and FramesUI_Widgets/; without one it
# is .framesui. Specs load .framesui/FramesUI/FramesUI.toc first.
#
#   0123...abcd # v1.52.0
#
# Each copy gets .ref (the commit) and .sums (sha256 of every file), which
# --check verifies. The folder is git-ignored. Commits before v1.52.0 have
# no FramesUI.toc: pin them with the older script, which embeds the library.
#
# FRAMES_UI_SRC  a local frames-ui-lib git repository to take the commit from
# GITHUB_TOKEN / GH_TOKEN (or a logged-in gh) are used when set: they lift
# GitHub's anonymous rate limit.
set -euo pipefail

die() { echo "fetch-framesui: $*" >&2; exit 1; }
say() { echo "fetch-framesui: $*" >&2; }

check=0
if [[ "${1:-}" == "--check" ]]; then check=1; shift; fi
[[ $# -eq 0 ]] || die "usage: fetch-framesui.sh [--check]"
[[ -f .framesui-version ]] || die "no .framesui-version in $PWD"

mapfile -t lines < <(grep -v '^[[:space:]]*\(#\|$\)' .framesui-version | sed 's/[[:space:]]*#.*$//')
sha="$(awk '{ print $1 }' <<<"${lines[0]:-}")"
[[ "$sha" =~ ^[0-9a-f]{40}$ ]] || die ".framesui-version must start with a full commit SHA, got '$sha'"
folders=("${lines[@]:1}")
((${#folders[@]} > 0)) || folders=(.framesui)

# 0 when the copy in $1 is the pinned commit and unchanged.
current() {
	[[ "$(cat "$1/.ref" 2>/dev/null || true)" == "$sha" && -f "$1/.sums" ]] || return 1
	(cd "$1" && sha256sum --quiet --check .sums >/dev/null 2>&1) || return 1
	[[ "$(cd "$1" && find . -type f ! -name .ref ! -name .sums | wc -l)" == "$(wc -l <"$1/.sums")" ]]
}

stale=()
for folder in "${folders[@]}"; do
	if current "$folder"; then
		say "FramesUI $sha already in $folder"
	else
		stale+=("$folder")
	fi
done
((${#stale[@]} > 0)) || exit 0
if ((check)); then
	die "FramesUI differs from .framesui-version ($sha) in: ${stale[*]}; run bash scripts/fetch-framesui.sh"
fi

scratch="$(mktemp -d)"
trap 'rm -rf -- "$scratch"' EXIT
mkdir "$scratch/copy"
if [[ -n "${FRAMES_UI_SRC:-}" ]]; then
	git -C "$FRAMES_UI_SRC" archive --format=tar "$sha" FramesUI FramesUI_Widgets | tar -x -C "$scratch/copy"
else
	secret="${GITHUB_TOKEN:-${GH_TOKEN:-}}"
	if [[ -z "$secret" ]] && command -v gh >/dev/null; then secret="$(gh auth token 2>/dev/null || true)"; fi
	url="https://codeload.github.com/voshond/frames-ui-lib/tar.gz/$sha" auth=()
	if [[ -n "$secret" ]]; then
		url="https://api.github.com/repos/voshond/frames-ui-lib/tarball/$sha"
		auth=(-H "Authorization: Bearer $secret")
	fi
	curl --fail --silent --show-error --location --retry 3 --max-time 300 "${auth[@]}" "$url" -o "$scratch/source.tar.gz"
	tar -xzf "$scratch/source.tar.gz" -C "$scratch/copy" --strip-components=1 --wildcards '*/FramesUI' '*/FramesUI_Widgets'
fi
[[ -f "$scratch/copy/FramesUI/FramesUI.toc" ]] || die "commit $sha has no FramesUI/FramesUI.toc (before v1.52.0?)"
(cd "$scratch/copy" && find . -type f -print0 | sort -z | xargs -0 sha256sum >../copy.sums && mv ../copy.sums .sums)
printf '%s\n' "$sha" >"$scratch/copy/.ref"

for folder in "${stale[@]}"; do
	[[ -L "$folder" ]] && die "$folder is a symlink; remove it to fetch the pin"
	rm -rf -- "$folder"
	mkdir -p "$(dirname "$folder")"
	cp -a "$scratch/copy" "$folder"
	say "fetched FramesUI $sha into $folder"
done
