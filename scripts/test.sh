#!/bin/sh
cd "$(dirname "$0")/.." || exit 1
exec nvim --headless --noplugin -u tests/minimal_init.lua -c "PlenaryBustedDirectory tests {sequential = true, minimal_init = 'tests/minimal_init.lua'}"
