#!/usr/bin/env bash
# Shared build metadata helpers, sourced by development/release tooling.

dev_build_info() {
	build_commit="$(git -C "$repo_dir" rev-parse HEAD)"
	build_version="dev-$(git -C "$repo_dir" rev-parse --short=12 HEAD)"
	if [[ -n "$(git -C "$repo_dir" status --porcelain --untracked-files=normal)" ]]; then
		build_version+='-dirty'
	fi
}

# Puts the addons FramesUI and FramesUI_Widgets into folder $1, at the commit
# the .framesui-version text $2 names. The copy in .framesui serves when it is
# that commit; another one is fetched.
bundle_framesui() {
	local work
	work="$(mktemp -d)"
	printf '%s\n' "$2" > "$work/.framesui-version"
	if [[ -d "$repo_dir/.framesui" ]]; then cp -a "$repo_dir/.framesui" "$work/.framesui"; fi
	if ! (cd "$work" && bash "$repo_dir/scripts/fetch-framesui.sh"); then rm -rf -- "$work"; return 1; fi
	mv "$work/.framesui/FramesUI" "$work/.framesui/FramesUI_Widgets" "$1/"
	rm -rf -- "$work"
}

stamp_build_info() {
	local root="$1" version="$2" channel="$3" commit="$4" addon toc
	shift 4
	for addon in "$@"; do
		toc="$root/$addon/$addon.toc"
		sed -i -E "/^## X-Build-(Channel|Commit):/d; s/^## Version:.*/## Version: $version/" "$toc"
		# Append metadata as well, so recovery builds can package older tags.
		printf '\n## X-Build-Channel: %s\n## X-Build-Commit: %s\n' "$channel" "$commit" >> "$toc"
	done
}
