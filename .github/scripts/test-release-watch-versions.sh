#!/usr/bin/env bash
#
# test-release-watch-versions.sh — offline tests for the version ordering used by
# upstream-release-watch.yml. The helpers are taken verbatim from the workflow (between
# its `>>> version-compare` / `<<< version-compare` markers), so the test cannot drift
# from what runs; `git` is stubbed to serve a fixed tag list for latest_tag.
set -euo pipefail

here="$(cd "$(dirname "$0")" && pwd)"
wf="${here}/../workflows/upstream-release-watch.yml"
helpers="$(sed -n '/# >>> version-compare/,/# <<< version-compare/p' "${wf}")"
[ -n "${helpers}" ] || { echo "FAIL - version-compare markers not found in ${wf}"; exit 1; }
eval "${helpers}"

fail=0
check() { # check <description> <command...>
	local desc="$1"
	shift
	if "$@"; then echo "ok   - ${desc}"; else echo "FAIL - ${desc}"; fail=1; fi
}
older() { ! newer "$1" "$2" && [ "$1" != "$2" ]; }

# Plain upstream versions (catapult has four numbers).
check '2.5.3 > 2.5.2' newer 2.5.3 2.5.2
check '2.10.0 > 2.9.9' newer 2.10.0 2.9.9
check '1.0.3.11 > 1.0.3.10' newer 1.0.3.11 1.0.3.10
check 'equal is not newer' bash -c "$(declare -f vkey newer); ! newer 2.5.2 2.5.2"

# NEMTUS re-releases sit between the upstream version and the next one.
check '2.5.2.post1 > 2.5.2' newer 2.5.2.post1 2.5.2
check '2.5.3 > 2.5.2.post1 (next upstream release is detected)' newer 2.5.3 2.5.2.post1
check 'upstream 2.5.2 is not newer than image 2.5.2.post1 (no ACTION)' older 2.5.2 2.5.2.post1
check '2.5.2.post10 > 2.5.2.post2' newer 2.5.2.post10 2.5.2.post2
check '1.0.3.11.post1 > 1.0.3.11' newer 1.0.3.11.post1 1.0.3.11

# Dated pins (versions.env) vs image tags.
check 'image 2.5.2.post1 > pin 2.5.2-20261114 (bump ACTION)' newer 2.5.2.post1 2.5.2-20261114
check 'pin 2.5.2.post1-20261216 > image 2.5.2.post1 (registry check)' newer 2.5.2.post1-20261216 2.5.2.post1
check 'pin 2.5.2-20261201 > image 2.5.2 (rebuild pin, as before)' newer 2.5.2-20261201 2.5.2
check 'image 2.5.3 > pin 2.5.2.post1-20261216' newer 2.5.3 2.5.2.post1-20261216
check 'pin 1.0.3.11-20261118 > image 1.0.3.11' newer 1.0.3.11-20261118 1.0.3.11
check 'image 1.0.3.11 > pin 1.0.3.10-20261201' newer 1.0.3.11 1.0.3.10-20261201

# latest_tag over a stubbed ls-remote.
git() {
	printf '%s\trefs/tags/%s\n' \
		0 rest-image-v2.5.1 0 rest-image-v2.5.2 0 'rest-image-v2.5.2^{}' 0 rest-image-v2.5.2.post1 \
		0 rest-image-v2.5.2.post2 0 rest-image-v2.5.2-rc1 0 rest-image-v2.5.10-20261216
}
check 'latest image tag is the newest .postN' test "$(latest_tag x rest-image-v)" = 2.5.2.post2
git() { printf '0\trefs/tags/%s\n' rest/v2.5.1 rest/v2.5.2 rest/v2.5.3 rest/v2.5.3-beta; }
check 'latest upstream tag' test "$(latest_tag x rest/v)" = 2.5.3
git() { printf '0\trefs/tags/%s\n' client/catapult/v1.0.3.9 client/catapult/v1.0.3.10 client/catapult/v1.0.3.11; }
check 'latest catapult tag (four numbers)' test "$(latest_tag x client/catapult/v)" = 1.0.3.11
git() { :; }
check 'no tags -> empty' test -z "$(latest_tag x rest-image-v)"

exit "${fail}"
