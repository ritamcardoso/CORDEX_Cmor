#!/bin/bash
#
# lint_varsets.sh — consistency check of a varsets file in config/ (no Slurm needed).
# Usage: bash lint_varsets.sh [<file>]    (exit 1 if any error)
#   <file>  a file in config/: varsets_chain.sh (the default) or varsets_single.sh
# See README.md §11.
#----------------------------------------------------------------

set -uo pipefail

#
#--- Load the varsets file ---------------------------------------
# config/<file> of the repo (this script's folder): varsets_chain.sh by default.
#
SCRIPT_DIR="$(cd -- "$(dirname -- "${BASH_SOURCE[0]}")" &>/dev/null && pwd)"
REPO_DIR="$(cd -- "${SCRIPT_DIR}/.." && pwd)"

VARSETS_NAME="${1:-varsets_chain.sh}"
[ -f "${REPO_DIR}/config/${VARSETS_NAME}" ] || { echo "No config/${VARSETS_NAME}." >&2; exit 1; }
echo "Checking config/${VARSETS_NAME}"
# shellcheck source=/dev/null
source "${REPO_DIR}/config/${VARSETS_NAME}"

#
#--- Counters ---------------------------------------------------
# err/warn print a message and count it; errors set the exit status.
#
errors=0
warnings=0

err()  { echo "ERROR: $*" >&2; errors=$((errors + 1)); }
warn() { echo "WARN:  $*" >&2; warnings=$((warnings + 1)); }

#
#--- 1. Processed varsets have a TIME[] entry -------------------
# Every varset in ORDER or reached through NEXT needs a TIME entry,
# since submit.sh uses it as --time.
#
declare -A processed=()
for vs in "${ORDER[@]}"; do processed[$vs]=1; done
for vs in "${!NEXT[@]}"; do processed["${NEXT[$vs]}"]=1; done

for vs in "${!VARSETS[@]}"; do
  if [ -n "${processed[$vs]+x}" ] && [ -z "${TIME[$vs]+x}" ]; then
    err "VARSETS[$vs] is processed (in ORDER or a NEXT[] target) but has no TIME[$vs] entry."
  fi
done

#
#--- 2. NEXT[] entries name real varsets ------------------------
# Each NEXT entry must belong to, and point to, an existing varset.
#
for vs in "${!NEXT[@]}"; do
  target="${NEXT[$vs]}"
  if [ -z "${VARSETS[$target]+x}" ]; then
    err "NEXT[$vs]=\"${target}\" points at an unknown varset (not in VARSETS[])."
  fi
  if [ -z "${VARSETS[$vs]+x}" ]; then
    err "NEXT[$vs] is set but '$vs' itself is not in VARSETS[] (dead entry?)."
  fi
done

#
#--- 3. CP_EXTRA[] entries name real varsets --------------------
# Each CP_EXTRA companion must be an existing varset.
#
for vs in "${!CP_EXTRA[@]}"; do
  target="${CP_EXTRA[$vs]}"
  if [ -z "${VARSETS[$target]+x}" ]; then
    err "CP_EXTRA[$vs]=\"${target}\" points at an unknown varset (not in VARSETS[])."
  fi
done

#
#--- 4. ADVANCE_YEAR[]/CP_TIME[]/MEM[]/CPUS[] keys are real varsets
# Catches typos in the keys of these arrays.
#
for vs in "${!ADVANCE_YEAR[@]}"; do
  if [ -z "${VARSETS[$vs]+x}" ]; then
    err "ADVANCE_YEAR[$vs] is set but '$vs' is not in VARSETS[]."
  fi
done
for vs in "${!CP_TIME[@]}"; do
  if [ -z "${VARSETS[$vs]+x}" ]; then
    err "CP_TIME[$vs] is set but '$vs' is not in VARSETS[]."
  fi
done
for vs in "${!MEM[@]}"; do
  if [ -z "${VARSETS[$vs]+x}" ]; then
    err "MEM[$vs] is set but '$vs' is not in VARSETS[]."
  fi
done
for vs in "${!CPUS[@]}"; do
  if [ -z "${VARSETS[$vs]+x}" ]; then
    err "CPUS[$vs] is set but '$vs' is not in VARSETS[]."
  elif ! [[ "${CPUS[$vs]}" =~ ^[1-9][0-9]*$ ]]; then
    err "CPUS[$vs]=\"${CPUS[$vs]}\" is not a positive integer."
  fi
done

#
#--- 5. ORDER entries are real varsets --------------------------
# Every varset run_analysis.sh would submit must exist.
#
for vs in "${ORDER[@]}"; do
  if [ -z "${VARSETS[$vs]+x}" ]; then
    err "ORDER contains '$vs', which is not in VARSETS[]."
  fi
done

#
#--- 6. Every program has an .f90 file, every variable a header -
# Each program name (after VAR substitution) needs f90_src/<name>.f90,
# and each variable needs header/header_<var>. A pattern with a folder
# (<folder>/RCM_..._VAR, e.g. deprecated/old_wrfout/, from tools/check_wrfout.py) may take
# them from f90_src/<folder>/ and header/<folder>/.
#
for vs in "${!VARSETS[@]}"; do
  IFS=';' read -r -a groups <<< "${VARSETS[$vs]}"
  for group in "${groups[@]}"; do
    prog_pattern="${group%%:*}"
    IFS=',' read -r -a vars <<< "${group#*:}"
    for var in "${vars[@]}"; do
      sub_dir=""; pp="${prog_pattern}"
      if [[ "$pp" == */* ]]; then sub_dir="${pp%/*}/"; pp="${pp##*/}"; fi
      prog_name="${pp/VAR/${var}}"
      if [ ! -f "${REPO_DIR}/f90_src/${sub_dir}${prog_name}.f90" ] && [ ! -f "${REPO_DIR}/f90_src/${prog_name}.f90" ]; then
        err "VARSETS[$vs]: program '${prog_name}' (from pattern '${prog_pattern}', var '${var}') has no f90_src/${sub_dir}${prog_name}.f90."
      fi
      if [ ! -f "${REPO_DIR}/header/${sub_dir}header_${var}" ] && [ ! -f "${REPO_DIR}/header/header_${var}" ]; then
        err "VARSETS[$vs]: variable '${var}' has no header/${sub_dir}header_${var}."
      fi
    done
  done
done

#
#--- 7. Warning: varsets using DEFAULT_CP_TIME ------------------
# Not an error: lists varsets that fall back to DEFAULT_CP_TIME.
#
for vs in "${!VARSETS[@]}"; do
  if [ -z "${CP_TIME[$vs]+x}" ]; then
    warn "VARSETS[$vs] has no CP_TIME[$vs] — archiving will use DEFAULT_CP_TIME=${DEFAULT_CP_TIME:-<unset>}."
  fi
done

#
#--- Summary ----------------------------------------------------
# Prints the totals; exit status 1 if any error was found.
#
echo
echo "lint_varsets.sh: ${errors} error(s), ${warnings} warning(s)."
[ "${errors}" -eq 0 ]
