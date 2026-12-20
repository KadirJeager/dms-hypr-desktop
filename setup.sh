#!/usr/bin/env bash
exec "$(cd "$(dirname "$(readlink -f "$0")")" && pwd)/plugin/setup.sh" "$@"
