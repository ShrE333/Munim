#!/usr/bin/env bash
# Starts the soundbox. Options: --test-audio, --list-devices, --say "today sales"
cd "$(dirname "$(readlink -f "$0")")"
exec .venv/bin/python -u munim_box.py "$@"
