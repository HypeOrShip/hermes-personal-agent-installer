#!/usr/bin/env bash
# Slice: Hindsight memory, the agent's long-term brain.
#
# Hindsight (https://hindsight.vectorize.io) is a Hermes catalog plugin. Before the
# agent answers it recalls what's relevant; after a conversation it retains what
# matters. This step:
#   1. installs the plugin:  hermes plugins install hindsight --yes-deps --enable
#   2. connects it, one of two ways:
#      - a "Hindsight" item in your 1Password vault (field `credential` = your Hindsight
#        Cloud API key) -> an op:// reference is added to op-secrets.env, so no key
#        ever lands on disk (the same rule as every other secret here); or
#      - no item, at a terminal -> runs `hermes memory setup hindsight`, which asks
#        Cloud (API key) or Local Embedded (runs on this box, 0.5-3 GB download).
#   3. restarts the gateway so memory is on.
# config.yaml already says `memory.provider: "hindsight"` (config + codex steps).
#
# Entry: hindsight_install. Re-run anytime with:  sudo ./install.sh --steps hindsight

# Install the plugin into the agent's Hermes (as the agent user, never root).
hindsight_install_plugin() {
  local user="$1" home="$2"
  local hermes="$home/.local/share/hermes-venv/bin/hermes"
  step "Installing the Hindsight memory plugin for '${user}'"
  if [ "${DRY_RUN:-0}" != "1" ] && ! sudo -u "$user" test -x "$hermes"; then
    die "Hermes isn't installed for '${user}' yet: run the runtime step first (--steps runtime)"
  fi
  run sudo -H -u "$user" env HOME="$home" HERMES_HOME="$home/.hermes" "$hermes" plugins install hindsight --yes-deps --enable
}

# Connect it: 1Password reference if the item exists, else the interactive wizard.
hindsight_connect() {
  local user="$1" home="$2"
  local hermes="$home/.local/share/hermes-venv/bin/hermes"
  local vault="${OP_VAULT:-YOUR_VAULT}"
  local envfile="$home/.hermes/op-secrets.env"
  local ref="op://${vault}/Hindsight/credential"
  step "Connecting Hindsight"
  if [ "${DRY_RUN:-0}" = "1" ]; then
    warn "would add HINDSIGHT_API_KEY=\"${ref}\" to ${envfile} if that item resolves,"
    warn "else (at a terminal) run: ${hermes} memory setup hindsight"
    return 0
  fi
  if [ -n "${OP_SERVICE_ACCOUNT_TOKEN:-}" ] && command -v op >/dev/null 2>&1 \
     && op read "$ref" >/dev/null 2>&1; then
    if grep -q '^HINDSIGHT_API_KEY=' "$envfile" 2>/dev/null; then
      log "op-secrets.env already has HINDSIGHT_API_KEY"
    else
      printf '\n# Hindsight Cloud memory (added by the hindsight step)\nHINDSIGHT_MODE="cloud"\nHINDSIGHT_API_KEY="%s"\n' "$ref" \
        | run tee -a "$envfile" >/dev/null
      log "Hindsight Cloud connected from 1Password (${ref}); no key written to disk"
    fi
  elif [ -t 0 ]; then
    log "no Hindsight item in '${vault}': running the Hermes memory wizard (Cloud or Local Embedded)"
    run sudo -H -u "$user" env HOME="$home" HERMES_HOME="$home/.hermes" "$hermes" memory setup hindsight
  else
    warn "Hindsight plugin installed but not connected: add a 'Hindsight' item (field: credential)"
    warn "to your 1Password vault, then re-run: sudo ./install.sh --steps hindsight"
  fi
}

# Restart the gateway so it reconnects with memory on.
hindsight_restart_gateway() {
  if [ "${APPLY_NETWORK:-1}" = "1" ] && [ "${DRY_RUN:-0}" != "1" ] \
     && systemctl list-unit-files hermes-agent.service >/dev/null 2>&1; then
    run systemctl restart hermes-agent.service && log "gateway restarted with memory on"
  fi
}

hindsight_install() {
  local user="${1:?hindsight_install: agent user required}"
  need_root
  local home; home="$(user_home "$user")"
  if [ -z "$home" ]; then
    [ "${DRY_RUN:-0}" = "1" ] || die "could not resolve home dir for '${user}'"
    home="/home/${user}"
  fi
  hindsight_install_plugin "$user" "$home"
  hindsight_connect "$user" "$home"
  hindsight_restart_gateway
  step "Hindsight memory ready: the agent recalls before it answers and retains after."
}
