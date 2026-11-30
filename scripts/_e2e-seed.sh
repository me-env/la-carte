#!/usr/bin/env bash
# Sourced by e2e.sh and web-e2e.sh: the owner's seeded deck, one place (spec 034 decision 4).
# seed_deck <api url> <token>: greeting → hello, then gratitude → thank you (creation order = due order; spec 001 #10
# studies them in that order).
seed_deck() {
  local pair
  for pair in "greeting|hello" "gratitude|thank you"; do
    curl -sf -X POST "$1/cards" -H "Authorization: Bearer $2" -H 'Content-Type: application/json' \
      -d "{\"front\":\"${pair%%|*}\",\"back\":\"${pair##*|}\"}" >/dev/null
  done
}
