#!/usr/bin/env bash
# Slice: Hindsight memory, the agent's long-term brain.
#
# Hindsight (https://hindsight.vectorize.io) is a Hermes catalog plugin. Before the
# agent answers it recalls what's relevant; after a conversation it retains what
# matters. This step:
#   1. installs the plugin:  hermes plugins install hindsight --yes-deps --enable
#   2. connects it, one of two ways:
#      - a "Hindsight" item in your 1Password vault (field `credential` = your Hindsight
#        Cloud API key): the secrets step renders an op:// reference into op-secrets.env,
#        so no key ever lands on disk (the same rule as every other secret here); or
#      - no item, at a terminal: runs `hermes memory setup hindsight`, which asks
#        Cloud (API key) or Local Embedded (runs on this box, 0.5-3 GB download).
#   3. restarts the gateway so memory is on.
# config.yaml already says `memory.provider: "hindsight"` (config + codex steps).
#
# Entry: hindsight_install. Re-run with:
#   sudo env OP_SERVICE_ACCOUNT_TOKEN=... OP_VAULT=... ./install.sh --steps secrets,hindsight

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

# Connect it. The secrets step renders HINDSIGHT_API_KEY (an op:// reference) when your
# vault has a "Hindsight" item, so Cloud memory needs no key on disk. Without one, at a
# terminal, Hermes' own memory wizard runs (Local Embedded keeps memory on this box).
hindsight_connect() {
  local user="$1" home="$2"
  local hermes="$home/.local/share/hermes-venv/bin/hermes"
  local envfile="$home/.hermes/op-secrets.env"
  step "Connecting Hindsight"
  if [ "${DRY_RUN:-0}" = "1" ]; then
    warn "would use HINDSIGHT_API_KEY from ${envfile} (rendered by the secrets step from your 'Hindsight' item);"
    warn "without it, at a terminal: ${hermes} memory setup hindsight"
    return 0
  fi
  if [ -f "$envfile" ] && grep -q '^HINDSIGHT_API_KEY="op://' "$envfile"; then
    log "Hindsight Cloud connected through 1Password (op-secrets.env reference; no key on disk)"
  elif [ -t 0 ]; then
    log "no 'Hindsight' item in your vault, so running Hermes' memory wizard."
    log "Pick Local Embedded to keep memory on this box. For Cloud, a 'Hindsight' 1Password item is"
    log "safer than typing the key here (the wizard saves it in the agent's Hermes .env)."
    run sudo -H -u "$user" env HOME="$home" HERMES_HOME="$home/.hermes" "$hermes" memory setup hindsight
  else
    warn "Hindsight plugin installed but not connected. Add a 'Hindsight' item (field: credential) to"
    warn "your vault, then re-run with your token + vault set:"
    warn "  sudo env OP_SERVICE_ACCOUNT_TOKEN=... OP_VAULT=... ./install.sh --steps secrets,hindsight"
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
