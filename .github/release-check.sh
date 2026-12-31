#!/usr/bin/env bash
# Check that HEAD can be tagged as a release. Read-only: no tag, push, or edit.
# X.Y.Z is tagged on the tip of release-X.Y, or of main for X.Y.0 without that branch.
#
#   ./.github/release-check.sh 0.4.1
set -euo pipefail

root="$(cd "$(dirname "$0")/.." && pwd)"
cd "$root"

die() {
    echo "release-check: $*" >&2
    exit 1
}

[[ $# -eq 1 ]] || die "usage: ./.github/release-check.sh X.Y.Z"
version="$1"
num='(0|[1-9][0-9]*)'
[[ "$version" =~ ^$num\.$num\.$num$ ]] || die "'$version' is not of the form X.Y.Z"
patch="${BASH_REMATCH[3]}"
release="release-${version%.*}"
tag="v$version"

# One listing of origin's branches and tags; it changes no local ref.
refs="$(git ls-remote origin)" || die "cannot list the branches and tags of origin"
remote_sha() {
    awk -v ref="$1" '$2 == ref { print $1 }' <<< "$refs"
}

branch="$release"
tip="$(remote_sha "refs/heads/$release")"
if [[ -z "$tip" ]]; then
    [[ "$patch" == 0 ]] || die "origin has no branch $release, which the patch $version needs"
    branch=main
    tip="$(remote_sha refs/heads/main)"
    [[ -n "$tip" ]] || die "origin has no branch main"
fi

head="$(git rev-parse --verify HEAD)"
[[ "$head" == "$tip" ]] || die "HEAD is $head but origin/$branch is $tip"

project="$(git show HEAD:Project.toml)" || die "cannot read Project.toml at HEAD"
found="$(sed -n 's/^version *= *"\([^"]*\)".*/\1/p' <<< "$project")"
[[ "$found" == "$version" ]] || die "Project.toml at HEAD has version '$found', not '$version'"

local_tag="$(git tag --list "$tag")" || die "cannot list local tags"
[[ -z "$local_tag" ]] || die "tag $tag already exists locally"
[[ -z "$(remote_sha "refs/tags/$tag")" ]] || die "tag $tag already exists on origin"

echo "release-check: OK, $tag can be tagged at $head ($branch)"
