#!/bin/sh
set -eu

root=$(CDPATH= cd -- "$(dirname -- "$0")" && pwd)
command -v pike >/dev/null 2>&1 || {
    printf '%s\n' 'Pike is required to run the equation solver.' >&2
    exit 1
}
exec pike -M "$root/modules" "$root/modules/LinearEquationsCLI.pike" "$@"
