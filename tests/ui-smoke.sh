#!/bin/bash

set -euo pipefail

readonly PLUGIN_ID=vandaimer.text-polish
readonly LAYER_NAMESPACE=vandaimer-text-polish
readonly TEST_TEXT='The group of friends was arguing about where they are going.'

for command_name in omarchy-shell hyprctl wtype; do
  if ! command -v "$command_name" >/dev/null; then
    echo "$command_name is required for the live UI smoke test." >&2
    exit 1
  fi
done

if ! omarchy-shell shell ping >/dev/null; then
  echo "omarchy-shell must be running for the live UI smoke test." >&2
  exit 1
fi

cleanup() {
  omarchy-shell shell hide "$PLUGIN_ID" >/dev/null 2>&1 || true
}
trap cleanup EXIT

layer_is_visible() {
  hyprctl layers -j | grep -Fq "$LAYER_NAMESPACE"
}

wait_for_layer() {
  local expected=$1 attempt
  for ((attempt = 0; attempt < 60; attempt++)); do
    if layer_is_visible; then
      [[ $expected == visible ]] && return 0
    else
      [[ $expected == hidden ]] && return 0
    fi
    sleep 0.05
  done
  return 1
}

cleanup
omarchy-shell shell summon "$PLUGIN_ID" "{\"text\":\"$TEST_TEXT\"}" >/dev/null

if ! wait_for_layer visible; then
  echo "Text Polish did not create its layer." >&2
  exit 1
fi

wtype -k escape

if ! wait_for_layer hidden; then
  echo "Escape did not close the Text Polish layer." >&2
  exit 1
fi

printf 'Live Omarchy UI smoke test passed.\n'
