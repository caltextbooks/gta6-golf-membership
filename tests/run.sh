#!/usr/bin/env bash
# Joins the fake game, the mod and the tests into one file and runs it with Luau.
set -euo pipefail

here="$(cd "$(dirname "$0")" && pwd)"
work="$(mktemp -d)"
trap 'rm -rf "$work"' EXIT

{
    cat "$here/fake_game.luau"
    echo "do"
    cat "$here/../scripts/golf_membership.luau"
    echo "end"
    cat "$here/tests.luau"
} > "$work/all.luau"

luau "$work/all.luau"
