#!/usr/bin/env bash
# Merging releases/v1.2.0.md publishes v1.2.0 with that text.
#   release.sh check         find the new version, or explain what is wrong
#   release.sh publish TAG   create the release
set -euo pipefail
shopt -s nullglob

fail() { echo "::error::$*"; exit 1; }

case ${1:-} in
check)
    last=$(git tag --list 'v*' --sort=-v:refname | grep -Em1 '^v[0-9]+\.[0-9]+\.[0-9]+$' || true)
    new=
    for file in releases/*.md; do
        tag=$(basename "$file" .md)
        [[ $tag != README ]] || continue
        [[ $tag =~ ^v(0|[1-9][0-9]*)\.(0|[1-9][0-9]*)\.(0|[1-9][0-9]*)$ ]] || fail "$file needs a name like releases/v1.2.0.md."
        if git rev-parse -q --verify "refs/tags/$tag" >/dev/null; then continue; fi
        grep -q '[^[:space:]]' "$file" || fail "$file is empty. Write what changed for users."
        [[ -z $new ]] || fail "Release one version at a time: $new or $tag."
        new=$tag
    done
    [[ -n $new ]] || { echo "Nothing to release. The last version is ${last:-none}."; exit; }
    if [[ -n $last && $(printf '%s\n' "$last" "$new" | sort -V | tail -1) != "$new" ]]; then
        fail "releases/$new.md must be higher than the last version, $last."
    fi
    echo "Merging releases $new. The last version is ${last:-none}."
    [[ -z ${GITHUB_OUTPUT:-} ]] || echo "tag=$new" >>"$GITHUB_OUTPUT"
    ;;
publish)
    {
        cat "releases/$2.md"
    } | gh release create "$2" --repo "$GITHUB_REPOSITORY" --target "$GITHUB_SHA" \
        --title "$2" --notes-file -
    ;;
*) echo 'Usage: release.sh check | publish TAG' >&2; exit 2 ;;
esac
