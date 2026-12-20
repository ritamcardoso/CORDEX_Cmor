#!/bin/bash
#
# run.sh — the simple way to start the processing.
# Usage: ./run.sh [-n] [-c] <experiment> <first year> [<last year>] [<varset> ...]
#        ./run.sh -a [-n] <experiment> <first year> [<last year>] [<variable> ...]
#   ./run.sh fpsurb 2015 2020            every stream, 2015 to 2020, one year per job
#   ./run.sh fpsurb 2015                 every stream, 2015 only
#   ./run.sh fpsurb 2015 2020 soil fx    only the varsets soil and fx
#   ./run.sh -n fpsurb 2015 2020         dry run: checks and shows what would be submitted
#   ./run.sh -a fpsurb 2015 2020         daily and monthly files from the output (tools/aggregate.sh)
#   ./run.sh -a -f 6hr cordex 2015 2020  6-hourly files from the 1hr/3hr ones (-f 3hr|6hr|sub|day|mon|both)
#   ./run.sh -V varsets_chain_oldwrfout.sh cordex 2015 2020   with another varsets file of config/
#                                        (e.g. the one tools/check_wrfout.py writes for old wrfout)
# It works out the dates and year_lim, checks the setup, and calls submit.sh
# (README.md §0). The job settings still come from env.site.sh and config/.
#----------------------------------------------------------------

set -euo pipefail

usage() {
  cat >&2 <<EOF
Usage: $0 [-n] [-c] <experiment> <first year> [<last year>] [<varset> ...]

  <experiment>  a folder in experiments/ (e.g. cordex, fpsurb, lucas)
  <first year>  first year to process
  <last year>   last year to process (default: the first year)
  <varset> ...  only these varsets (see config/varsets_chain.sh). Each one runs on
                its own (config/varsets_single.sh): it processes a year,
                submits its archive job and resubmits itself for the next
                year. Without varsets: every stream of config/varsets_chain.sh,
                through run_analysis.sh.
  -c            with varsets: let them hand over to the next varset of their
                stream (config/varsets_chain.sh) instead of running on their own
  -a            aggregation job instead (scripts/run_aggregate.sh): daily and
                monthly files from the files already written; the names after
                the years are then variables (e.g. tas pr), not varsets
  -f <freq>     with -a: the frequencies to write (aggregate.sh -f): day, mon or
                both (default), 3hr, 6hr or sub (3hr and 6hr, from the finer files)
  -V <file>     the varsets file of config/ to use instead of varsets_chain.sh /
                varsets_single.sh (e.g. varsets_chain_oldwrfout.sh, written by
                tools/check_wrfout.py for wrfout without some of the fields)
  -n            dry run: do the checks and show the commands, submit nothing

Examples:
  $0 fpsurb 2015 2020
  $0 fpsurb 2015 2015 soil
  $0 -n cordex 2001 2005
EOF
  exit 1
}

DRY=0; CHAIN=0; AGG=0; AGG_FREQ=""; VFILE=""
while getopts "ncaf:V:h" opt; do
  case "$opt" in
    n) DRY=1 ;;
    c) CHAIN=1 ;;
    a) AGG=1 ;;
    f) AGG_FREQ="$OPTARG" ;;
    V) VFILE="${OPTARG##*/}" ;;
    *) usage ;;
  esac
done
shift $((OPTIND - 1))
[ $# -ge 2 ] || usage
if [ -n "$AGG_FREQ" ]; then
  [ "$AGG" = 1 ] || { echo "-f is for the aggregation job (-a)." >&2; exit 1; }
  case "$AGG_FREQ" in day|mon|both|3hr|6hr|sub) ;; *) echo "-f: day, mon, both, 3hr, 6hr or sub." >&2; exit 1 ;; esac
fi

EXP="$1"; Y1="$2"; shift 2
Y2="$Y1"
if [ $# -gt 0 ] && [[ "$1" =~ ^[0-9]{4}$ ]]; then Y2="$1"; shift; fi
VSETS=("$@")

ROOT_DIR="$(cd -- "$(dirname -- "$(realpath -- "${BASH_SOURCE[0]}")")" && pwd)"
SUBMIT="${ROOT_DIR}/submit.sh"
errors=0
err()  { echo "ERROR: $*" >&2; errors=$((errors + 1)); }
warn() { echo "WARNING: $*" >&2; }

#
#--- Checks -----------------------------------------------------
# Years, env.site.sh, the experiment (grids, ini files), the varsets and the
# WRF input of the first year. All problems are listed before stopping.
#
[[ "$Y1" =~ ^[0-9]{4}$ && "$Y2" =~ ^[0-9]{4}$ ]] || { echo "Years must be 4 digits, e.g. 2015 2020." >&2; usage; }
[ "$Y1" -le "$Y2" ] || { echo "The first year ($Y1) is after the last year ($Y2)." >&2; exit 1; }
[ -f "${ROOT_DIR}/env.site.sh" ] || err "no env.site.sh — copy env.site.sh.example to env.site.sh and fill it in (README §4)"
if [ ! -f "${ROOT_DIR}/experiments/${EXP}/${EXP}.sh" ]; then
  avail=("${ROOT_DIR}"/experiments/*/); avail=("${avail[@]%/}")
  echo "No experiment '${EXP}' (experiments/${EXP}/${EXP}.sh). Available: ${avail[*]##*/}" >&2
  exit 1
fi

# layout: every stream (varsets_chain.sh), or the given varsets on their own (varsets_single.sh)
if [ ${#VSETS[@]} -gt 0 ] && [ "$CHAIN" = 0 ] && [ "$AGG" = 0 ]; then LAYOUT=varsets_single.sh; else LAYOUT=varsets_chain.sh; fi
[ -n "$VFILE" ] && LAYOUT="$VFILE"
[ -f "${ROOT_DIR}/config/${LAYOUT}" ] || { echo "No config/${LAYOUT}." >&2; exit 1; }

# experiment: grids and WRF input folders (in a subshell; load_experiment.sh checks the ini files)
exp_info="$(
  set +u
  export ROOT_DIR CMOR_EXPERIMENT="$EXP"
  # shellcheck source=/dev/null
  source "${ROOT_DIR}/scripts/load_experiment.sh" >/dev/null || exit 1
  for g in "${GRIDS[@]}"; do echo "$g ${DOMAIN_ID[$g]} ${OUTPUT_WRF[$g]} ${OUTPUT_DIR[$g]}"; done
)" || { echo "The experiment '${EXP}' has a problem (see the message above)." >&2; exit 1; }

# varsets: known in the layout, and what ORDER holds
vs_info="$(
  set +eu
  # shellcheck source=/dev/null
  source "${ROOT_DIR}/config/${LAYOUT}" >/dev/null 2>&1
  echo "ORDER ${ORDER[*]}"
  echo "ALL ${!VARSETS[*]}"
)"
order=$(sed -n 's/^ORDER //p' <<< "$vs_info"); known=" $(sed -n 's/^ALL //p' <<< "$vs_info") "
[ "$AGG" = 1 ] || for vs in ${VSETS[@]+"${VSETS[@]}"}; do
  [[ "$known" == *" $vs "* ]] || err "unknown varset '$vs' (not in config/${LAYOUT}); known: $(tr ' ' '\n' <<< "$known" | sed '/^$/d' | sort | tr '\n' ' ')"
done
if [ "$AGG" = 0 ] && [ ${#VSETS[@]} -eq 0 ] && [ -z "$order" ]; then
  err "ORDER in config/${LAYOUT} is empty — nothing would be submitted"
fi
if [ ${#VSETS[@]} -gt 10 ] && [ "$CHAIN" = 0 ]; then
  warn "${#VSETS[@]} varsets each run their own loop at the same time — check your queue's limit on running jobs"
fi

# WRF input of the first year, per grid (a warning: the folder may only be visible on the compute nodes)
first_wrf=()
[ "$AGG" = 1 ] || while read -r g dom wrf out; do
  if [ ! -d "$wrf" ]; then
    warn "grid $g: the WRF output folder $wrf does not exist"
  elif ! compgen -G "${wrf}/wrfout_${g}_${Y1}-*" >/dev/null; then
    warn "grid $g: no wrfout_${g}_${Y1}-* files in $wrf"
  else
    # the first file of the year: glob results are sorted (no "| sort | head -1": with a
    # year of hourly files, head closes the pipe early, sort dies of SIGPIPE and, under
    # pipefail and set -e, run.sh stopped there without a message)
    fs=( "${wrf}/wrfout_${g}_${Y1}-"* ); first_wrf+=(-w "${fs[0]}")
    if compgen -G "${wrf}/wrfxtrm_${g}_${Y1}-*" >/dev/null; then
      fs=( "${wrf}/wrfxtrm_${g}_${Y1}-"* ); first_wrf+=(-x "${fs[0]}")
    fi
  fi
done <<< "$exp_info"

# Fields of the first wrfout against those the varsets read (tools/check_wrfout.py; a
# warning: wrfout written before an iofields change needs another varsets file, -V)
if [ ${#first_wrf[@]} -gt 0 ] && command -v python3 >/dev/null && command -v ncdump >/dev/null; then
  only=(); [ ${#VSETS[@]} -gt 0 ] && [ "$AGG" = 0 ] && only=(-v "$(IFS=,; echo "${VSETS[*]}")")
  chk=$(python3 "${ROOT_DIR}/tools/check_wrfout.py" -b "$LAYOUT" -n "${first_wrf[@]}" ${only[@]+"${only[@]}"} 2>&1 || true)
  if grep -q '^Missing fields' <<< "$chk"; then
    warn "the wrfout files lack fields that ${VSETS[*]:-config/${LAYOUT}} read$([ ${#VSETS[@]} -eq 1 ] && echo s) (their programs would stop):"
    sed -n '/^Missing fields/,/^$/p' <<< "$chk" | sed '/^$/d' >&2
    warn "write a varsets file for them with  tools/check_wrfout.py -e ${EXP}$([ "$LAYOUT" = varsets_single.sh ] && echo ' -s')  and run with  -V <that file>"
  fi
  if grep -q 'land-use programs:' <<< "$chk"; then
    warn "$(sed -n 's/^ *note:* *land-use programs: //p' <<< "$chk" | head -1)"
  fi
fi

[ "$errors" -eq 0 ] || { echo "$errors problem(s) — nothing submitted." >&2; exit 1; }

#
#--- What will be submitted --------------------------------------
# One year per job; each job resubmits (or hands over) for the next year,
# up to the last year (year_lim).
#
datebeg="${Y1}0101"; dateend="${Y1}1231"
if [ "$AGG" = 1 ]; then echo "Experiment ${EXP}, years ${Y1}-${Y2}, one aggregation job"
else echo "Experiment ${EXP}, years ${Y1}-${Y2}, one year per job, varsets from config/${LAYOUT}"; fi
while read -r g dom wrf out; do
  echo "  grid ${g} (${dom}): WRF output ${wrf} -> ${out}"
done <<< "$exp_info"

cmds=()
if [ "$AGG" = 1 ]; then
  echo "  aggregation (${AGG_FREQ:-day and mon} files) of ${VSETS[*]:-every variable with files}"
  cmds+=("run_aggregate.sh ${Y1} ${Y2} ${VSETS[*]}")
elif [ ${#VSETS[@]} -eq 0 ]; then
  echo "  every stream in ORDER: ${order}"
  cmds+=("run_analysis.sh ${datebeg} ${dateend} ${Y2}")
else
  if [ "$CHAIN" = 1 ]; then echo "  varsets (handing over to their stream): ${VSETS[*]}"
  else echo "  varsets, each on its own: ${VSETS[*]}"; fi
  for vs in "${VSETS[@]}"; do cmds+=("run_out_generic.sh ${datebeg} ${dateend} ${Y2} ${vs}"); done
fi

for c in "${cmds[@]}"; do
  echo "+ CMOR_EXPERIMENT=${EXP} CMOR_VARSETS=${LAYOUT}${AGG_FREQ:+ AGGREGATE_FREQ=${AGG_FREQ}} ./submit.sh ${c}"
  if [ "$DRY" = 0 ]; then
    # (the frequency goes to the job in AGGREGATE_FREQ, not as an option: sbatch wrappers
    # such as ecsbatch read the options after the script name as their own)
    # shellcheck disable=SC2086
    CMOR_EXPERIMENT="$EXP" EXPERIMENT="$EXP" CMOR_VARSETS="$LAYOUT" AGGREGATE_FREQ="$AGG_FREQ" "$SUBMIT" $c
  fi
done
[ "$DRY" = 1 ] && echo "Dry run: nothing submitted."
exit 0
