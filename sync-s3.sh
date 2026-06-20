#!/usr/bin/env bash
set -euo pipefail

SCRIPT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
source "${SCRIPT_DIR}/.env.s3-sync"
RCLONE_CONF="${SCRIPT_DIR}/rclone.conf"

usage() {
  echo "Usage: $(basename "$0") [FIN]"
  echo "       $(basename "$0") DEBUT FIN"
  echo "  FIN     Recopie les fichiers jusqu'à cette date (YYYY-MM-DD)"
  echo "  DEBUT   Recopie à partir de cette date"
  echo "  Exemples:"
  echo "    $(basename "$0")               → tout le bucket"
  echo "    $(basename "$0") 2024-06-15    → fichiers ≤ 2024-06-15"
  echo "    $(basename "$0") 2024-01-01 2024-06-15  → fichiers entre les deux dates"
  exit 0
}

[[ "${1:-}" =~ ^-h|--help$ ]] && usage

for var in ONPREM_ACCESS_KEY_ID ONPREM_SECRET_ACCESS_KEY ONPREM_ENDPOINT \
           AWS_ACCESS_KEY_ID AWS_SECRET_ACCESS_KEY AWS_REGION; do
  [[ -z "${!var:-}" ]] && { echo "Erreur: $var est vide dans .env.s3-sync"; exit 1; }
done

# Généralisation min/max pour as-of date
#   --min-age Xd  = fichiers de plus de X jours (skip les plus récents)
#   --max-age Xd  = fichiers de moins de X jours (skip les plus vieux)
AGE=()
if [[ -n "${1:-}" && ! "$1" =~ ^- ]]; then
  for d in "$@"; do
    [[ "$d" =~ ^[0-9]{4}-[0-9]{2}-[0-9]{2}$ ]] || { echo "Format invalide: $d (attendu YYYY-MM-DD)"; exit 1; }
  done

  if [[ $# -eq 1 ]]; then
    # Une seule date = as-of : fichiers jusqu'à cette date
    days=$(( ($(date +%s) - $(date -d "$1" +%s)) / 86400 ))
    AGE=(--min-age "${days}d")
    echo "Filtre: fichiers jusqu'au $1 (≥ ${days} jours)"
  else
    # Deux dates = intervalle : DEBUT FIN
    days_max=$(( ($(date +%s) - $(date -d "$1" +%s)) / 86400 ))  # avant début → max-age
    days_min=$(( ($(date +%s) - $(date -d "$2" +%s)) / 86400 ))  # après fin → min-age
    AGE=(--max-age "${days_max}d" --min-age "${days_min}d")
    echo "Filtre: fichiers du $1 au $2 (âge: ${days_max}j à ${days_min}j)"
  fi
fi

# Transfert direct OnPrem → AWS (même proxy OnPrem pour tout)
RCLONE_CONFIG_ONPREM_ACCESS_KEY_ID="$ONPREM_ACCESS_KEY_ID" \
RCLONE_CONFIG_ONPREM_SECRET_ACCESS_KEY="$ONPREM_SECRET_ACCESS_KEY" \
RCLONE_CONFIG_AWS_ACCESS_KEY_ID="$AWS_ACCESS_KEY_ID" \
RCLONE_CONFIG_AWS_SECRET_ACCESS_KEY="$AWS_SECRET_ACCESS_KEY" \
RCLONE_CONFIG_AWS_SESSION_TOKEN="${AWS_SESSION_TOKEN:-}" \
RCLONE_CONFIG_AWS_REGION="$AWS_REGION" \
HTTP_PROXY="${ONPREM_PROXY}" \
HTTPS_PROXY="${ONPREM_PROXY}" \
NO_PROXY="${ONPREM_NO_PROXY}" \
rclone copy \
  --config "$RCLONE_CONF" \
  "${AGE[@]}" \
  "onprem:${ONPREM_BUCKET}" \
  "aws:${AWS_BUCKET}"

echo "Terminé."
