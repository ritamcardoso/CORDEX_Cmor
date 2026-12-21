# Guide to CMORising WRF Output

[![shellcheck](https://github.com/ritamcardoso/CORDEX_Cmor/actions/workflows/shellcheck.yml/badge.svg)](https://github.com/ritamcardoso/CORDEX_Cmor/actions/workflows/shellcheck.yml)
[![License: MIT](https://img.shields.io/badge/License-MIT-yellow.svg)](LICENSE)

These Fortran programs and accompanying scripts extract and convert WRF
output into CMOR-compliant format on a yearly basis, and archive the result
to ECFS and a remote server.

This used to be two dozen near-duplicate submission scripts, one per
variable group, each with its own hardcoded paths and variable list. It's
now 3 generic job scripts, submitted through `submit.sh` and driven by:

- **`env.site.sh`** — your site settings (Slurm, compiler, modules; §4);
- **`experiments/<name>/`** — one folder per experiment: its grids, paths
  and ini files (§2);
- **`config/varsets_chain.sh`** — the variable sets, time limits and chaining (§5).

§0 is the quick start; §1–§11 go through each part in detail.

## 0. Job Submission Instructions

### First-time setup checklist

1. Check out this repo somewhere permanent — that's `ROOT_DIR` (found
   automatically by `submit.sh`, nothing to export; §9).
2. Fill in your experiment's folder in `experiments/` — its `.sh` file
   and ini files (§2) — and confirm `header/` (§3).
3. `cp env.site.sh.example env.site.sh` and fill it in (§4): at least
   `JOB_ACCOUNT`, `JOB_MAIL_USER`, `JOB_CHDIR`, and `EXPERIMENT` set to
   your experiment folder's name. Nothing to edit in `scripts/`.
4. Check `config/varsets_chain.sh` covers the variables you need (§5), and run
   `bash tools/lint_varsets.sh` (§11) after any change to it.
5. Before the WRF run: append `config/iofields_cordex_fpsurb_lucas.txt`
   to the WRF iofields file (`iofields_filename`, every domain), so that
   wrfout has every field the programs read (§5, "WRF output fields").

### Quick start: `run.sh`

Once the setup above is done, start everything with one command:

```bash
cd $ROOT_DIR                         # the repo (or a symlink to run.sh)
./run.sh fpsurb 2015 2020            # every stream, 2015 to 2020, one year per job
./run.sh fpsurb 2015                 # 2015 only
./run.sh fpsurb 2015 2020 soil fx    # only these varsets, each on its own
./run.sh -n fpsurb 2015 2020         # dry run: check and show, submit nothing
./run.sh -a fpsurb 2015 2020         # afterwards: daily and monthly files (§11)
./run.sh -V varsets_chain_oldwrfout.sh cordex 2015 2020   # another varsets file (old wrfout, §11)
```

`run.sh <experiment> <first year> [<last year>] [<varset> ...]` works out
the dates and `year_lim`, checks the setup and calls `submit.sh` for you.
It checks `env.site.sh`, the experiment folder and its ini files, and the
varset names, and warns if there are no `wrfout` files for the first year,
or if the first wrfout lacks fields the varsets read (`tools/check_wrfout.py`, §11:
wrfout written before an iofields change). It lists every problem and submits
nothing until they are fixed.

* **Without varsets** it submits `run_analysis.sh`: every stream in
  `ORDER`, chained year by year (as in *Standard submission* below).
* **With varsets** each one runs on its own, using
  `config/varsets_single.sh`: it processes a year, submits its archive job
  and resubmits itself for the next year, up to the last year. Add `-c` to
  let them hand over to their stream instead (`config/varsets_chain.sh`).
* Without varsets (or with `-c`) the jobs read `config/varsets_chain.sh`.
  Nothing is copied: the file is passed to every job of the run, so queued
  and running jobs of other runs are not affected.

The time limits, memory and other job settings still come from
`config/varsets_chain.sh` (or `varsets_single.sh`) and `env.site.sh`, as below.
The rest of this section describes what `run.sh` does underneath, and how
to submit by hand (e.g. several years in one job).

### Standard submission

`run_analysis.sh` is the main controller — it submits every varset in
`ORDER` (`config/varsets_chain.sh`), each of which manages its own dependencies
via `NEXT[]`, submitting some archival/follow-up tasks as soon as its own
processing finishes. `year_lim` is the last year to process: each stream
stops after it (§8).

```bash
cd $SCRATCH/Analysis   # anywhere with a symlink to submit.sh (§9), or call it by its path

# Syntax
./submit.sh run_analysis.sh <datebeg> <dateend> <year_lim>

# Example: process 2001, then keep chaining year by year until 2005
./submit.sh run_analysis.sh 20010101 20011231 2005
```

Always submit through `submit.sh` (not plain `sbatch`): it's what applies
the `env.site.sh` job settings (§6).

### Extracting a single variable/varset

Check `config/varsets_chain.sh` to find which varset covers your variable, then
submit it directly:

```bash
# soil for 1990 only (on its own: the single layout)
CMOR_VARSETS=varsets_single.sh ./submit.sh run_out_generic.sh 19900101 19901231 1990 soil
```

`submit.sh` takes the job name, time limit, memory and log files from
`config/varsets_chain.sh`, exactly as for `run_analysis.sh` (§6). To change one
for this submission, add it before the script name, written as
`--option=value`, e.g. `./submit.sh --time=02:00:00 run_out_generic.sh ...`.

With `config/varsets_chain.sh` (the default), most varsets hand over to the next
varset of their stream when they finish (soil → out2, …), so do this with
`CMOR_VARSETS=varsets_single.sh` (see the next section). There, a
varset only resubmits itself, and setting `year_lim` to the same year
makes it stop after that year. `fx` has no `NEXT[]` entry in either file,
so it never chains.

### Extracting several years of one varset

**Take care with `NEXT[]`.** With `config/varsets_chain.sh` (the default), a
finished job hands over to the next varset in its stream (`NEXT[]`, §8),
so submitting one varset on its own starts the other varsets of its
stream too, year by year until `year_lim`.

To run varsets on their own, use **`config/varsets_single.sh`**. It has
the same varsets, time limits and memory, but every varset loops on
itself, like `zlev_uava0` and `zlev_uava1` do: it processes one year,
submits its archive (`cp-*`) job, and resubmits itself for the next year,
stopping after `year_lim`.

`run.sh` does this for you (see *Quick start*). By hand, set
`CMOR_VARSETS=varsets_single.sh` when you submit: `submit.sh` passes it to
the job and the job passes it on to the jobs it submits, so the whole loop
uses that file:

```bash
CMOR_VARSETS=varsets_single.sh ./submit.sh run_out_generic.sh 20010101 20011231 2005 soil
```

Without `CMOR_VARSETS` the scripts read `config/varsets_chain.sh`, the
chained streams (§8). `config/` holds both layouts:

* `varsets_chain.sh` — the normal chained streams (§8), the default;
* `varsets_single.sh` — every varset loops on itself.

(`config/varsets.sh`, which used to be the active file, a copy of
`varsets_chain.sh`, is now in `config/deprecated/`; nothing reads it, and
jobs still queued with `CMOR_VARSETS=varsets.sh` read `varsets_chain.sh`.)

Or process all the years **in one job**: give the end year as `dateend`
and set `year_lim` to that same end year, so the job doesn't resubmit
itself afterwards:

```bash
# soil, 2001 to 2005, all in one job (~5h per year)
CMOR_VARSETS=varsets_single.sh ./submit.sh --time=32:00:00 run_out_generic.sh 20010101 20051231 2005 soil
```

The `TIME[]` limits in `config/varsets_chain.sh` are for **one** year, so give
the job a longer `--time` yourself (about the number of years × the
one-year time, plus a margin), within the queue's maximum walltime — split
long periods into a few jobs. If `year_lim` is later than `dateend`, the
job resubmits itself for the next block of the same length (2006–2010
here, cut off at `year_lim`).

`run_analysis.sh` works with `varsets_single.sh` too, but its `ORDER` is
empty by default: each entry starts its own loop and they all run at
once, so uncomment one of the two batches in the file (10 varsets each,
within the 11-processor limit), or list only the varsets you need.

## 1. Directory Setup

Place all files and subfolders into a single root directory, maintaining
the provided folder structure:

```
f90_src/       <- Fortran source (RCM_sfc_*.f90, RCM_plev_*.f90, RCM_zlev_*.f90, ...) and the five modules every
                  program is built with, compiled in this order: datvar_s.f90 (variables), humidity_subs.f90
                  (moist thermodynamics), shared_io_subs.f90 (configuration, grid incl. read_geog, netCDF
                  output, time), landuse_subs.f90 (land use and urban cells: landuse_field, urban_cell),
                  vert_interp_subs.f90 (pressure and height levels: plev_map, plev_interp, zlev_heights, zlev_map)
f90_src_varcalendar/ <- the same programs for any simulation period (sim_start/sim_end in the grid ini, §2)
header/        <- per-variable namelist headers
experiments/   <- one folder per experiment: <name>.sh (grids, paths) + its ini files (§2, experiments/README.md)
config/        <- the variables/programs/scheduling (§5, config/README.md): varsets_chain.sh, the chained streams
                  (§8, the default); varsets_single.sh, every varset loops on itself (§0); deprecated/varsets.sh (old)
scripts/       <- the 3 generic job scripts (+ load_experiment.sh, which they source; §6)
.github/       <- ShellCheck run on GitHub
run.sh         <- the simple way to start: ./run.sh <experiment> <first year> [<last year>] [<varset> ...] (§0)
submit.sh      <- submits every job (§6, §9)
tools/         <- helper scripts (§11): report_walltimes.sh, lint_varsets.sh, merge_soil_monthly.sh,
                  make_varcalendar.py (remakes f90_src_varcalendar from f90_src),
                  check_and_found_var.sh, check_archive.sh (-b: scripts/run_check_archive.sh), variables.txt (-v);
                  ncrepack-cordex (+ its LICENSE), run on every new file (§6);
                  aggregate.sh + aggregation_table.txt: daily and monthly files (§11)
env.site.sh.example  <- copy to env.site.sh and fill in (§4)
LICENSE, README.md
```

This root directory is referred to as `ROOT_DIR` everywhere below — see
[§9, Where the code lives](#9-where-the-code-lives-root_dir) for how the
scripts find it. It does not need to be, and generally shouldn't be, the
same directory you submit jobs from.

## 2. Experiments (`experiments/<name>/`)

Everything that's specific to one experiment lives in **one folder**,
`experiments/<name>/` — the folder name is the experiment name:

```
experiments/
  fpsurb/
    fpsurb.sh                       <- grids and paths (below)
    fpsurb_EUR-12_d01.ini           <- grid/domain setup, one per grid
    fpsurb_global_EUR-12_d01.ini    <- global attributes, one per grid
    fpsurb_PARIS-3_d02.ini
    fpsurb_global_PARIS-3_d02.ini
  cordex/
    cordex.sh
    cordex_EUR-12_d01.ini
    cordex_global_EUR-12_d01.ini
```

`EXPERIMENT` in `env.site.sh` (§4) picks the folder.

### The experiment file (`<name>.sh`)

* **`ROOT_RUN_DIR`** — scratch working directory; each varset works in
  `${ROOT_RUN_DIR}/<varset>`. The experiment file creates it (`mkdir -p`).
* **`run[]`** — the grids to process (`[d01]=1`, `[d02]=1`, ...; only the
  keys matter). Comment a line out to skip that grid.
* Per grid, keyed the same way as `run[]`:
  * **`DOMAIN_ID[]`** — CORDEX domain ID (`EUR-12`, `PARIS-3`), which picks
    that grid's two ini files: `<name>_<DOMAIN_ID>_<grid>.ini` and
    `<name>_global_<DOMAIN_ID>_<grid>.ini`.
  * **`OUTPUT_WRF[]`** — raw WRF output location.
  * **`OUTPUT_DIR[]`** — where that grid's CMORised output is written.
    **Each grid needs its own directory**: the archive step sends
    everything in it to that grid's archive paths. The experiment file
    creates the output folder of every grid in `run[]` (`mkdir -p`).
  * **`ECFS_BASE[]`**, **`REMOTE_BASE[]`** — that grid's ECFS and remote
    archive paths.

Every processing job loops over the grids in `run[]` in order (`d01`,
then `d02`, ...), and every archive job archives each grid's output to its
own paths. A grid in `run[]` that's missing any of these entries or one of
its two ini files, or two grids sharing an `OUTPUT_DIR`, stops the job at
the start with a message saying what's wrong.

Enabling a second grid makes **every** job do both, so raise `TIME[]` in
`config/varsets_chain.sh` accordingly, and remember both grids' output stays on
disk — the archive step (§7) copies it but doesn't delete it.

### The ini files (one pair per grid)

See [`experiments/README.md`](experiments/README.md) for the full details.

* **Domain & Geography:** in `<name>_<DOMAIN_ID>_<grid>.ini` (e.g.
  `cordex_EUR-12_d01.ini`), update the domain of the output file (and
  the matching `geog` name).
  * **Directories:** not set in the ini files — they hold
    `_OUTPUT_WRF_`/`_OUTPUT_DIR_` placeholders that `run_out_generic.sh`
    fills in from that grid's `OUTPUT_WRF[]`/`OUTPUT_DIR[]` in `<name>.sh`.
  * **Naming Conventions:** change the general domain and model names used
    for the CMORised variables (`dom`/`outdom`, same file).
  * **WRF buckets:** not set in the ini. `pr`, `prc`, `rad` and `evspsblpot` rebuild the
    accumulated precipitation and radiation as `<field> + I_<field> × bucket`, with the
    bucket sizes read from the global attributes `BUCKET_MM` (mm) and `BUCKET_J` (J m-2)
    of each wrfout file, the `bucket_mm` and `bucket_J` of the run. A run without
    buckets (WRF's default -1) gives 0 (the `I_` counters are then 0).
  * **Sub-daily step:** `wp_step` (same file, default 6) is the number of hours
    between the output times of the programs that write 3-hourly or 6-hourly
    files (pressure levels `RCM_plev_*`, soil layers `RCM_sfc_tsl`/`mrsol`/`mrsfl`):
    `wp_step = 6` gives `6hr` files, `wp_step = 3` gives `3hr` files. The cordex and fpsurb
    ini files have 3 (the 6hr files then come from `tools/aggregate.sh -f 6hr`), lucas 1.
    It must divide 24. The length of the time axis follows from it.
  * **Start of the first year:** `imonth`, `iday`, `ihour` (default 1, 1, 0) are the
    first wrfout file the `f90_src` programs read in `yeari`; later years start on
    1 January. The time axis starts there (`ish = hours_since_ini(yeari, imonth,
    iday, ihour)`) and has the steps up to the end of `nmonths` (`n_time_steps`), so a
    start in the middle of a year gives the right times and no empty steps (the
    interval programs, e.g. `pr`, start with the interval after that file). For a
    period that also ends inside a year, use `sim_start`/`sim_end` below.
  * **Simulation period (optional):** `sim_start` and `sim_end`
    (`'YYYY-MM-DD_HH'`, the first and the last wrfout file). Without them the
    programs of `f90_src` process whole calendar years. If they are set (both,
    explicitly), the programs are built from
    [`f90_src_varcalendar`](f90_src_varcalendar/README.md), which write only the
    time steps inside the period. The period may start and end at any hour,
    e.g. `sim_end = '2100-12-31_18'`, or last only a few days or hours. A day,
    6 hours or month that is not complete in the period is not written, and the
    accumulated fields end at `sim_end`. The years of a job and of the chain are
    limited to those of the period.
* **Global Properties:** edit `<name>_global_<DOMAIN_ID>_<grid>.ini`
  (e.g. `cordex_global_EUR-12_d01.ini`) — the global characteristics of
  the variables, tailored to your experiment. Both files of a grid must
  use the same `<DOMAIN_ID>` as its `DOMAIN_ID[]` entry. The values must
  also match the official CORDEX-CMIP6 controlled vocabulary — see
  [`experiments/README.md`](experiments/README.md) and
  [WCRP-CORDEX/cordex-cmip6-cv](https://github.com/WCRP-CORDEX/cordex-cmip6-cv)
  for the valid values.
  * **`title`** is written automatically from the entries of this file:
    `<institution_id> <source_id> downscaling of <driving_source_id>
    <experiment_id> for <project_id> <domain_id>`, e.g. *IDL-FCUL WRF451Q
    downscaling of MPI-ESM1-2-HR ssp370 for CORDEX-CMIP6 EUR-12*. To use
    your own, add a `title = '...'` line.
  * **`references`**: the page or publication describing the simulation
    (cordex: euro-cordex-cmip6, fpsurb: fps-urb-rcc, lucas: fps-lucas). It is
    left out of the files if the line is missing.

### Switching or adding an experiment

To run a different experiment, change `EXPERIMENT` in `env.site.sh`, or
override it for one run:

```bash
EXPERIMENT=cordex ./submit.sh run_analysis.sh 20010101 20011231 2005
```

`submit.sh` passes the experiment on to every job of that run, so a chain
keeps the experiment it was started with even if you change
`env.site.sh` while it's running.

To add an experiment, copy an existing folder, rename the folder and the
files inside it to the new name (e.g. `cp -r experiments/cordex
experiments/ssp585`, then rename `cordex*` to `ssp585*` inside), and fill
them in.

## 3. Headers (`header` folder)

The `header` folder contains the specific namelist header for each
variable (`header_<var>`). Under normal circumstances you do not need to
modify these files — the scripts assemble a full namelist per run by
concatenating the relevant `header_<var>` onto the experiment's grid ini file
(see `run_out_generic.sh`'s processing loop).

Headers also exist for the requested variables that no program writes yet (the red
rows of `CORDEX_Cmor_variables.xlsx`); their first line says so and lists the WRF
fields a program would need. The 20 and 10 hPa levels (`ua20` … `wa10`) are written
by the existing `RCM_plev_*` programs: the varsets with all the CORDEX-CMIP6 pressure
levels are commented out in `config/varsets*.sh`, next to the active ones, because
the levels above the model top are missing (1e20) unless `p_top` is below 20 hPa.

`header_sftlaf`, `header_sfturf` and the land-cover fractions of
`RCM_fx_landuse` / `RCM_sfc_landuse` (`treeFrac`, `urbanFrac`, …) also set `area_type`
(`'lake_and_inland_sea'`, `'urban'`, `'tree'`, …): it becomes the scalar
coordinate `type` that the CORDEX tables require for these variables (in the
fx and the hourly files). Leave it
out for every other variable.

## 4. Site Environment (`env.site.sh`)

This is the one file that's genuinely different per user/machine. Together
with your experiment's folder (§2), it's all you need to edit:

```bash
cp env.site.sh.example env.site.sh
# then edit it
```

* **Paths** — `PROG_DIR`, `HEADER_DIR` (both derived from `ROOT_DIR`, so
  you don't repeat yourself).
* **Modules** — `MODULES`, built from the versions `intel_v`, `hdf5_v`,
  `netcdf_v`, `hpx_v`. Every job loads it from here (`run_analysis.sh`,
  `run_out_generic.sh`, `run_cp_generic.sh`), so a module change is made
  once. Check the template's list against the modules your site provides
  (`module avail`). The commented `source ~/.bash_compile_wrf` line is the
  IDL-FCUL alternative — a personal file other users don't have.
* **Compiler/library versions** — `FC`, `FFLAGS`, and the NetCDF/HDF5
  include/lib paths. They come from `$NETCDF` / `$HDF5` when those are
  already set (as `~/.bash_compile_wrf` does), otherwise from
  `/usr/local/apps/<lib>/<version>/INTEL/<intel_dir_v>/HPCX/<hpx_dir_v>`.
  `intel_dir_v` and `hpx_dir_v` default to the module versions, but the
  folder names can be written differently (check with
  `ls /usr/local/apps/netcdf4-parallel/<netcdf_v>/INTEL/*/HPCX/`). If there is
  no `netcdf.mod` in the include folder, sourcing `env.site.sh` prints a
  warning (otherwise the compile fails with `error #7002 ... [NETCDF]`).
* **Experiment** — `EXPERIMENT`, the name of the experiment folder to use
  (`experiments/<name>/`, §2). Everything that differs per experiment or
  per domain lives there, not here.
* **Archive step settings** — `ARCHIVE`, `CP_MODULES`, `REMOTE_HOST`
  (see [§7, Archiving](#7-archiving)). The archive *paths* are per grid,
  in the experiment file. **`ARCHIVE` is `"off"` in the template**: the
  archive step (copying to ECMWF's ECFS and `scp` to a remote server) is
  specific to the IDL-FCUL setup, so turn it on only if you use the same
  arrangement. An older `env.site.sh` without an `ARCHIVE` line keeps
  archiving on.
* **Repacking** — `REPACK` (`"on"` by default, also when the line is
  missing): every file is repacked with `tools/ncrepack-cordex` as soon as it
  is written (§6), so no repacking is needed afterwards. Needs `h5repack`,
  `h5stat` and `h5dump` on the `PATH` (from the HDF5 module in `MODULES`);
  if one is missing the job stops at the start. `"off"` leaves the files as
  the programs write them.

* **Slurm job settings** — `JOB_QOS`, `JOB_NODES`, `JOB_NTASKS`,
  `JOB_HINT`, `JOB_ACCOUNT`, `JOB_MAIL_TYPE`, `JOB_MAIL_USER`,
  `JOB_CHDIR`. `submit.sh` passes them to every job as `--qos` /
  `--nodes` / `--ntasks` / `--hint` / `--account` / `--mail-type` /
  `--mail-user` / `--chdir` (see
  [§6](#6-submission-scripts-scripts-folder)). Leave one empty (`""`) to
  not pass that flag. A line missing from `env.site.sh` altogether uses
  the default: `nf`, `1`, `1`, `nomultithread`, no account, `ALL`, no
  mail user, no chdir.

`env.site.sh` is gitignored — it never gets committed. Lines an older
`env.site.sh` may still have for per-experiment settings (`run`,
`DOMAIN_ID`, `OUTPUT_DIR`, `OUTPUT_WRF`, `CP_RUN_DIR`, `ECFS_BASE`,
`REMOTE_BASE`, `HEADER_INI_DIR`) are ignored — the experiment folder's
values are used instead.

## 5. Variable Sets (`config/varsets_chain.sh`)

**Variable list.** [`CORDEX_Cmor_variables.csv`](CORDEX_Cmor_variables.csv) lists the
requested variables of CORDEX-CMIP6 (as in WRF-CMORizer's `CORDEX_CMIP6_variables.csv`,
ordered CORE, TIER 1, TIER 2), FPS-URB-RCC (the urban variables of its data request) and
FPS-LUCAS (phase 2 workbook): project, priority, units, `ag` (`i` instantaneous, `a`
average), requested frequencies (1hr to mon, and fx for time-invariant fields),
metadata, all the WRF fields the variable needs (space-separated), and which program of
this repo writes it. A variable in both the CORDEX and the LUCAS lists is one row
(project `CORDEX-CMIP6, FPS-LUCAS`); a frequency only LUCAS requests is marked `x¹`
(legend at the bottom), and time-invariant variables are taken to be also daily in LUCAS. `CORDEX_Cmor_variables.xlsx` is the same table with the variables this repo
does not write in red.

It's the single place that defines every variable group ("varset"), what Fortran program(s) process it, how
long to schedule it for, and how it chains to other varsets. You will
rarely need to touch anything else once this is set up.

**[`config/README.md`](config/README.md) covers this file in full**,
including the current stream layout, the basis of every time limit, how
to turn chaining off, and how to cut it down to only the variables you
need. Variable names follow the
[CORDEX-CMIP6 data request](https://github.com/WCRP-CORDEX/data-request-table),
and the Fortran programs referenced in each entry correspond to
[CORDEX-WRF-community/WRF-CMORizer](https://github.com/CORDEX-WRF-community/WRF-CMORizer/tree/main) —
see `config/README.md` before adding a variable this repo doesn't have a
program for yet.

**FPS-URB-RCC urban variables (`urban` varset).** The 13 hourly urban variables of the
[FPS-URB-RCC data request](https://github.com/impetus4change/T32-CPRCM/blob/main/data-request-fpsurbrcc.csv)
come from the BEP+BEM output of WRF (`sf_urban_physics = 3`). `RCM_sfc_urb.f90`
writes the urban temperatures `tasroof`, `taspav`, `tasgree`, `tascan`, `tsroof`,
`tspav` and `tsgree` (the WRF field is `wrfvar` of the header);
`RCM_sfc_hurscan.f90`, `RCM_sfc_husscan.f90` and `RCM_sfc_sfcWindcan.f90` the
canyon humidities and wind; `RCM_sfc_tasblue.f90` and `RCM_sfc_tsblue.f90` the
2 m and surface temperatures over water cells (`LANDMASK = 0`); and `tsskin`
(`TSK` everywhere) is written by `RCM_sfc_ts.f90` with `header_tsskin`. Urban cells are those where WRF
runs the urban scheme (`urban_cell` in `landuse_subs.f90`): `FRC_URB2D > 0` and
`LU_INDEX` an urban category of the land-use table of the geo_em file (`MMINLU`):
13 or the LCZ classes 51–61 for MODIS, 1 or 31–41 for USGS. All are
instantaneous (`time: point`), as in the T32 CMOR tables. Only the fpsurb run has
these fields, so `urban` is not in `ORDER`; run it on its own, e.g.
`./run.sh fpsurb 2000 2010 urban`. Its daily and monthly means are in
`tools/aggregation_table.txt`. The field capacity `mrsofc` (fx) is written by
the `fx` varset (`RCM_fx_mrsofc.f90`), from the dominant soil category of the
geo_em file and the STAS field capacities of `SOILPARM.TBL`.

**Noah-MP land-surface variables (`lsm` varset) and land cover (`fx`).**
`RCM_sfc_evspsblsoi.f90`, `RCM_sfc_evspsblveg.f90` and `RCM_sfc_tran.f90` write the hourly
means `evspsblsoi`, `evspsblveg` and `tran` (kg m-2 s-1): the mean of the instantaneous rates `EDIR`, `ECAN` and
`ETRAN` (mm s-1) at the start and end of each hour. `RCM_sfc_lai.f90`, `RCM_sfc_vegFrac.f90` and `RCM_sfc_alb.f90` write the instantaneous `lai`
(`LAI`), `vegFrac` (`FVEG` in %) and `alb` (`ALBEDO`). Sea points are missing,
except for `alb`. These fields must be in the wrfout files (Noah-MP output, as in
LUCAS), so `lsm` is not in `ORDER`; run it on its own, e.g.
`./run.sh lucas 2000 2010 lsm`. The `fx` varset now also writes, with
`RCM_fx_landuse.f90`, `treeFrac`, `shrubFrac`, `grassFrac`, `cropFrac`,
`baresoilFrac`, `urbanFrac` and `cnc` (their vegetated sum, % of the grid cell),
from `LANDUSEF` of the first wrfout file of the job year (of the geo_em file, with a
warning, when the wrfout has no `LANDUSEF`; the same for `landCoverFrac`, `albc` and the
`landuse` varset), and with
`RCM_fx_lcvr.f90` the dominant land-cover class `lcvr` (`LU_INDEX` of the geo_em
file, the LUCAS name). The grouping of the land-use categories (MODIS/IGBP and
USGS weight tables, with the LCZ urban classes) is in `landuse_field`
(`landuse_subs.f90`); edit it there. Like the other fx files, an existing file
is kept, so the fx fractions are those of the first year processed.

**Grid-cell area and root depth (`fx` varset).** `RCM_fx_areacella.f90` writes
`areacella = DX * DY / (MAPFAC_MX * MAPFAC_MY)` from the geo_em file (the cell area WRF
uses). `RCM_fx_rootd.f90` writes `rootd`, the depth of the top `NROOT` soil layers
(`sdepth`) of the dominant land-use class (`LU_INDEX`); `NROOT` is that of WRF's
`VEGPARM.TBL` / Noah-MP's `NoahmpTable.TBL` (`nroot_modis`, `nroot_usgs` in `datvar_s`).

**Further FPS-LUCAS variables.**
- `lsm` varset (Noah-MP, 1hr, instantaneous unless stated). One program each:
  - `tcs` (TV), `tgs` (TGB), `interception` (CANLIQ + CANICE), `rough` (ZNT, every cell; `z0` of the `out2` varset is the same field);
  - `cVeg` (LFMASS + RTMASS + STMASS + WOOD, g m-2 → kg m-2, taken as carbon mass);
  - `npp` (NPP, hourly mean, g → kg).

  `cVeg` and `npp` are meaningful only with dynamic vegetation (`opt_dveg`).
- `rad` varset (the 14 radiation fluxes), `pr` and `prc`: the hourly flux is the change of the accumulated WRF field plus its bucket count (`I_…` × the bucket size, `bucket_rad` or `bucket_pr`), divided by 3600 s. The total since the start and the difference are computed in double precision (`outvar_dbl`, `outvar_dbl_i` in `datvar_s.f90`). The bucket sizes are read from the global attributes `BUCKET_MM` (mm) and `BUCKET_J` (J m-2) of each wrfout file (`set_buckets`; before, `bucket_pr` and `bucket_rad` had to be set in the grid ini and match the run; `RCM_sfc_evspsblpot` uses `bucket_rad` too). Before this, the total was held in single precision (~7 digits), so the hourly values came in steps that grew with the time since the cold start: about 0.3 W m-2 after a year, 2.3 W m-2 after 10 years and 18 W m-2 after 65–85 years for `rlds`. Daily and monthly means were hardly affected (the steps cancel in the sum), but hourly `rad`, `pr` and `prc` written before must be made again.
- `rsdsdir` (`rad` varset, `RCM_sfc_rsdsdir`): the mean of the instantaneous direct shortwave `SWDDIR` at the two ends of each hour, as for `hfss`/`hfls`. WRF has no accumulated direct shortwave, and `SWDDIR` is not in wrfout by default: add it with the iofields file. Before, `rsdsdir` read `ACSWDNBC`, which is the clear-sky downwelling shortwave (the same as `rsdscs`), so `rsdsdir` files written before are a copy of `rsdscs`.
- Rounding of the written values: `prcmax` and `prncmax` (`RCM_sfc_xtrm`, rates in kg m-2 s-1) are rounded to 1e-8 kg m-2 s-1 and `snd` to 1 mm. Before, they were rounded to 1e-4 kg m-2 s-1 (0.36 mm/h: maxima under 0.18 mm/h were 0) and 1 cm (snow under 5 mm deep was 0). Files written before keep the coarse values; rerun these variables from wrfout. The other variables of `RCM_sfc_xtrm` (`tasmax`, `tasmin`, `sfcWindmax`) are unchanged.
- `z0` (`RCM_sfc_z0`): `ZNT`, WRF's roughness length, written as it is (as `rough`); `ZNT` must be in wrfout (it is in the iofields file). Before, z0 was diagnosed as 10 exp(-0.4 U10/UST), rounded to 1 mm: 0 over sea, and NaN or 10 m at calm points (`f90_src/deprecated/RCM_sfc_z0.f90`).
- Snow over sea, as the CORDEX-CMIP6 tables ask: `snw` and `snm` are missing where `LANDMASK` = 0 (`snm` was 0 there), `snd` and `snc` are 0 there (only snow on land; before, WRF's snow on sea ice was written). `sweLut` (`RCM_sfc_snw`) is missing at sea too.
- `rsdsdiff` (`rad` varset, `RCM_sfc_rsdsdiff`, new): the diffuse downwelling shortwave at the surface (CMIP6 3hr table, not in the CORDEX-CMIP6 tables), from the instantaneous `SWDDIF` as `rsdsdir` from `SWDDIR` (mean of the two ends of each hour), written hourly as the other radiation variables. `SWDDIF` is added to wrfout by the iofields file.
- `tools/aggregation_table.txt` has a line for every variable of the varsets that changes in time (the fx ones have no time): the FPS-LUCAS `...Lut` variables, `th`, `rsdsdiff`, `prcmax`/`prncmax` (daily maxima from wrfxtrm, monthly mean of them), `wap*` and `vortmen*` (daily/monthly means of the 3-hourly values) and `lcvr` (the largest class of the day/month) were missing, so `aggregate.sh` skipped them.
- `sweLut` (`RCM_sfc_snw`, factor 0.001): the sea points, missing since the snow variables are over land only, stay 1e20 (the factor turned them into 1e17).
- Radiation, snow and soil written 3-hourly, not 6-hourly: the clear-sky radiation (`rsdscs`, `rldscs`, `rsuscs`, `rluscs`, `rsutcs`, `rlutcs`), `snc`, `snd`, `snm`, `snw`, `mrfso`, `mrsfl` (`outstep = 3`) and, through `wp_step = 3` in the cordex and fpsurb ini files, `mrso`, `mrsol`, `tsl`, `mrro`, `mrros` (lucas keeps `wp_step = 1`). The hourly ones are unchanged. The CORDEX-CMIP6 6hr files are made by `tools/aggregate.sh -f 6hr`.
- Means over several hours (3hr, 6hr, daily outputs of the hourly programs, `resample_time` in `shared_io_subs.f90`) are summed in double precision and rounded once to single precision; before, the sum was kept in single precision (differences up to about 1e-5 W m-2 for the radiation). The radiation is then limited only by WRF itself: the accumulated fields in wrfout are single precision and stay below `bucket_J`, so an hourly value can be off by up to about `bucket_J` × 6e-8 / 3600 s (0.018 W m-2 for `bucket_J` = 1e9, 0.002 W m-2 for 1e8). A smaller `bucket_J` in the WRF namelist (with the same `bucket_rad` in the grid ini) makes it smaller.
- `mrro`, `mrros` (and `mrroLut`): missing at sea (`LANDMASK` = 0), as their `area: mean where land`; before, WRF's sea values were written.
- `mrro`, `mrros` (and `mrroLut`): Noah-MP's `RUNSF` and `RUNSB` are the runoff of the last soil time step in mm (WRF 4.5.1, `module_sf_noahmplsm.F`: `RUNSRF = RUNSRF * dt_soil`), not mm/s as the Registry and wrfout say; they were read as kg m-2 s-1, so `mrro` and `mrros` were `dt` times too large (15 for `dt` = 15 s). The rate is now computed by `runoff_rate` (`shared_io_subs.f90`), set by `noahmp_acc_dt` in the grid ini (the `noahmp_acc_dt` of the run's `&noah_mp`, minutes):
  - `0` (default): (`RUNSF` + `RUNSB`) / `DT`, `DT` the time step from the global attribute of each wrfout file; the hourly value is the mean of the two ends of the hour, as before. It needs `soil_timestep = 0` in the run (soil time step = model time step). It is the runoff of one time step at each end of the hour, so single hours are noisy; daily and monthly means are fine. (The accumulated `SFROFF`, `UDROFF` are not used: they have no bucket, and in single precision the small per-step runoff is lost once the total since the cold start is large, from a few years on.)
  - `60`: for runs with `noahmp_output = 3` and `noahmp_acc_dt = 60`, where Noah-MP's `ACRUNSF` and `ACRUNSB` restart every hour: the hourly mean is (`ACRUNSF` + `ACRUNSB`) / 3600 s of each file, the runoff of the hour before it. Keep `ACRUNSF`, `ACRUNSB` in wrfout. The program stops if they are 0 at every land point (a run with `noahmp_output = 1`).
  Files written before can be corrected by dividing them by `dt` (sea points, 1e20, excluded), or made again.
- `prc`: the convective precipitation includes the shallow cumulus (`RAINSH`), as in CORDEX (all convective precipitation): `RAINC` + `I_RAINC` × bucket + `RAINSH` (before: `RAINC` only). It differs only in runs whose cumulus schemes write shallow cumulus rain to `RAINSH` (it is 0 otherwise, e.g. with `cu_physics = 0` and `shcu_physics = 0`).
- `pr`, `prc`, `prsn` and `snm`: from runs with hourly accumulations, the value of each hour is WRF's own accumulation over that hour, instead of the change of the totals since the cold start. In single precision a total can only grow in steps of about 6e-8 times its size, so the small amounts of one time step are rounded off once it is large: `SNOWNC` and `ACSNOM` have no bucket (after decades of snow in the Alps or Scandinavia, light snowfall and melt are lost), `RAINC`/`RAINNC` restart at `bucket_mm` (drizzle of a few thousandths of a mm per hour is still lost near the top of the bucket).
  - `pr`, `prc`, `prsn`: when the run had `prec_acc_dt = 60` (`&physics`), which WRF writes as the global attribute `PREC_ACC_DT` (read from each file, nothing to set): `pr` = `PREC_ACC_C` + `PREC_ACC_NC` (+ the change of `RAINSH`, the shallow cumulus, not in them), `prc` = `PREC_ACC_C` (+ the change of `RAINSH`), `prsn` = `SNOW_ACC_NC`, each / 3600 s. `SNOW_ACC_NC` also counts the convective precipitation where `T2` < 0 C (`SNOWNC` is the grid-scale snow only); with `cu_physics = 0` they are the same. Any other `PREC_ACC_DT`: the totals, as before.
  - `snm`: with `noahmp_acc_dt = 60` in the grid ini (`noahmp_output = 3`, `noahmp_acc_dt = 60` in the run): (`ACSNMELT` + `ACPONDING`) / 3600 s, the increment of `ACSNOM` over the hour (Noah-MP adds `QMELT*DT` + the ponding to `ACSNOM`). Keep `ACSNMELT`, `ACPONDING` in wrfout; the program stops if they are never > 0 where `ACSNOM` grew (a run with `noahmp_output = 1`).
- `sund` (`RCM_sfc_sund`): the time with the direct normal irradiance at or above 120 W m-2 (WMO), DNI = `SWDDIR` / cos z, linear between the two ends of the hour. cos z is not read from wrfout (`COSZEN` is not needed): `calc_coszen` (`shared_io_subs.f90`) computes it at every grid point with NOAA's Solar Calculator (Meeus 1991, *Astronomical Algorithms*: the sun's position from its orbit, any year; within ~0.015° of the NREL SPA from 1850 to 2100, where Spencer's 1971 series is up to ~0.7° off and WRF's own formula ~1.2°), in double precision, at the middle of WRF's last radiation call before the output time (t − `radt`/2; `radt`, minutes, is the global attribute `RADT` that WRF writes in wrfout; without it, the output time, with a warning). Without the shift (sun at the output time), with `radt` = 12 and hourly output, daily `sund` under clear sky is ~5–6 min (~0.8%) off on average, up to ~30 min, in the sunrise and sunset hours. DNI is 0 with the sun below the horizon and cos z is taken as at least 0.01. `SWDDIR` is added to wrfout by the iofields file. Before, it used the global `SWDOWN`, which counts bright cloudy hours, so `sund` written before is too high.
- `irrLut` (`RCM_sfc_irrLut`): the three accumulated irrigation fields (IRSIVOL + IRMIVOL + IRFIVOL) are added and differenced in double precision, as `pr` and the radiation. In single precision the sum rounded to the resolution of the total (0.002 mm at 20000 mm), so each hourly value could be off by about that much.
- `irr` varset: `irrLut` is the hourly change of the accumulated irrigation water IRSIVOL + IRMIVOL + IRFIVOL, divided by 3600 s. It needs `opt_irr` > 0 and the three fields added to wrfout (`iofields_filename`: `+:h:0:IRSIVOL,IRMIVOL,IRFIVOL`, in `config/iofields_cordex_fpsurb_lucas.txt`).
- `lut` varset: WRF has no land-use tiles, so the twelve `…Lut` variables are the grid-cell values. Each is written by the program of the corresponding variable with its own Lut header: `hflsLut`, `hfssLut`, `hussLut`, `tasLut`, `tslsiLut`, `laiLut`, `mrroLut`, `mrsoLut`, `mrsosLut`, `rlusLut`, `rsusLut`, and `sweLut` (snw × 0.001, m).
- `fx` varset:
  - `slthick` (`RCM_fx_slthick`: DZS on the soil layers, with depth and depth_bnds);
  - `landCoverFrac` (`RCM_fx_landCoverFrac`: LANDUSEF of every category, with a `vegtype` string coordinate naming the MODIS or USGS classes).
- `fx` and `landuse` varsets: `treeFracBdlDcd`, `treeFracBdlEvg`, `treeFracNdlDcd` (the pure forest classes) and `residualFrac` (urban, including LCZ, plus snow/ice). These are new groups in `landuse_field`.

- `plev_vortmen0` and `plev_vortmen1` varsets: `RCM_plev_vortmen` writes the relative vorticity `vortmen<p>` (s-1, every `wp_step` hours) on the same pressure levels as the other pressure-level variables. It is computed on the model levels as in wrf-python, m² [∂(v/m_v)/∂x − ∂(u/m_u)/∂y] from U, V and the map factors, with centred differences (one extra row and column read around the output window). It is then interpolated in log(p) as for `wap`. LUCAS asks for 3hr: set `wp_step = 3` in the grid's ini for that.

- `lsm` varset: `albc` (`RCM_sfc_albc`, 1hr) is the surface albedo ALBEDO times the vegetated fraction of the cell. That fraction comes from the LANDUSEF classes of `cnc` (tree, shrub, grass and crop), read from the same wrfout file, so it follows the land-use maps.
- `fx` and `landuse` varsets: `pastureFrac` is the grassland class (MODIS 10, USGS 7). The WRF land-use tables have no pasture class, so grassland is taken as pasture; it is also counted in `grassFrac`.

**Wind gust (`gust` varset).** `wsgsmax` (daily maximum near-surface wind speed of
gust) is the maximum of the hourly gusts of each day, from `RCM_sfc_wsgsmax.f90`. If the
wrfout files have `QKE` (twice the MYNN TKE), it follows Brasseur (2001) as the CORDEX-WRF
module (CDXWRF, Fita et al. 2019): the fastest boundary-layer level whose mean TKE
(`QKE`/2) exceeds the buoyancy between it and the surface. Without `QKE` it uses the UPP
formula of the old `RCM_50km_sfc_gust_era.f90`: the wind of the highest model level inside
the boundary layer mixed down to 10 m, `max(ws10, ws10 + (ws_pbl - ws10) (1 - min(0.5,
PBLH/2000)))`. The method is chosen from the first wrfout file and written to the job log.
It is not in `ORDER`: `./run.sh <experiment> 2000 2010 gust`.
The graupel and hail paths `clgvi`, `clhvi` are in the `wpth4` varset (not in `ORDER`).

**Clouds and water paths from one reading (`clouds`, `wpth` varsets).** `RCM_sfc_clouds.f90`
writes `clt`, `clh`, `clm` and `cll` in one run (one reading of `CLDFRA`, `P`, `PB`, `PSFC` per
wrfout file); `RCM_sfc_wpth.f90` writes `prw`, `clivi` and `clwvi` (one reading of `P`, `PB`,
`PSFC`, `QVAPOR`, `QCLOUD`, `QICE`, `QRAIN`, `QSNOW`). Same formulas as `RCM_sfc_cloud` and
`RCM_sfc_prw`/`clivi`/`clwvi`, so the files are identical (data, attributes and names). On the test month,
the four clouds took 5.7 s instead of 16.0 s for four runs, and the three water paths 5.7 s instead of 12.4 s. The companions
are archived through `clouds_x` and `wpth_x` (`CP_EXTRA`). They replace `cloud1` + `cloud2` and
`wpth1` + `wpth2` + `wpth3`, but are not in `ORDER` yet: `./run.sh <experiment> 2000 2010 clouds`
(or `wpth`). Graupel and hail (`clgvi`, `clhvi`) stay in `wpth4`.

**OpenMP versions (optional).** `f90_src_parallel/` has OpenMP versions of the CAPE, cloud and
water-path programs (the same code with directives that share out the grid columns). They are
used only when `OMP_FLAG` is set in `env.site.sh` and the varset has `CPUS[varset]` > 1 in the
varsets file of the run (`config/varsets_chain.sh` or `varsets_single.sh`); the job
then asks for that many cores. Every other varset is built from `f90_src` and runs serially (the
job log says `Serial: <program> from …` or `OpenMP: <program> from …, N thread(s)`). See
`f90_src_parallel/README.md`; only `cape` gains much, since the other programs mostly read files.

**Convection indices (`cape` varset).** `RCM_sfc_cape.f90` writes, every hour, `cape` and
`cin` (J kg-1) and `li` (K) for a parcel lifted from the lowest model level, through every
model level up to the model top. The LCL is exact (Romps 2017, with the real Lambert W₋₁ branch); below it the parcel
follows the dry adiabat, above it the Bolton (1980, eq. 43) pseudo-adiabat (θe with the Romps
T_LCL, inverted by Newton). Saturation uses the Wexler/ITS-90 formula with the enhancement
factor (as `hurs`); the buoyancy uses the virtual temperature. CAPE and CIN follow
RIP/NCL/wrf-python: the LCL and the zero crossings of the buoyancy are inserted in the
column, the energy is accumulated with the trapezoidal rule, the EL is the highest level of
positive buoyancy and the LFC the level of minimum energy below it;
`cape = E(EL) - E(LFC)` (≥ 0) and `cin = E(LFC)` (≤ 0: negative, as the CORDEX-WRF module
of Fita et al. 2019 and MetPy; RIP/NCL/wrf-python give the opposite sign). Without an EL
`cape = cin = 0` (so `cin` is 0, not missing, where there is no CAPE). The heights are taken
relative to the parcel level, so the terrain height cancels (only differences enter the
integral; `RCM_sfc_lcl` subtracts HGT because it writes a height above the ground). The
version with a positive `cin` is in `deprecated/cin_positive` of `f90_src`,
`f90_src_parallel` and `f90_src_varcalendar`. `li = T(500 hPa) - T_parcel(500 hPa)`, with the
environment interpolated in log(p). `cin` and `li` are archived through the
companion varset `cape_x` (`CP_EXTRA`); `capemax`, `cinmax` and `limax` are the daily maxima
made by `tools/aggregate.sh` from the hourly files (with `cin` ≤ 0, `cinmax` is the weakest
inhibition of the day, as `cinmax` of the CORDEX-WRF module). About 57 µs per column and hour
(EUR-12: ~24 h and ~18 GB per year). Not in `ORDER`: `./run.sh <experiment> 2000 2010 cape`.

*Parcel with ice (`cape_ice = 1` in the grid ini; default 0).* Above the LCL the parcel follows a pseudo-adiabat with ice instead of Bolton's θe, integrated from model level to model level in steps of at most 0.1 in ln p (`t_pseudo_ice` in `humidity_subs.f90`; within 0.31 J/kg of steps of 0.002):
- The new condensate is all liquid at 0 °C and above, all ice at −40 °C and below, and the ice fraction is linear in between.
- The saturation is over that mixture. Ice saturation is e_w / S, with e_w the Wexler formula with the enhancement factor and S the water/ice saturation ratio of Ambaum (2020, QJRMS 146, 4252, eq. 20). The exponential in eq. 20 as printed has the wrong sign; with the corrected sign S = 1.47 at −40 °C, as the paper says. e_i is within 5×10⁻⁴ of Murphy & Koop (2005) from −40 to 0 °C.
- The latent heat is that of the mixture: Lv and Ls varying linearly with T (Ambaum eqs. 15 and 18).
- The default (0) is the liquid-only parcel of RIP, NCL and wrf-python. The results with 0 are identical to before.

On Weisman–Klemp (1982) soundings (CAPE 650–3400 J/kg), the parcel with ice gives:
- CAPE 6–14 % higher (+110 to +190 J/kg). About 85 % of that is the ice; the rest is the integrated pseudo-adiabat, which is 0.05–0.08 K warmer than Bolton's.
- LI 0.1–0.3 K lower.
- CIN at most 1.4 J/kg weaker (closer to 0).

Run time: on the test data the program takes ~1.4 times as long as with `cape_ice = 0` (+15 µs per column and hour, on top of ~35 µs with the reading). For EUR-12, from the ~24 h per year of the liquid parcel, expect ~30–35 h; `TIME[cape]` (40 h) still fits. The output files do not record the option, so keep it the same for a whole experiment and say which one in its documentation.
The LCL height above ground, `lcl` (not a CORDEX variable), is written by `RCM_sfc_lcl.f90`
(`lcl` varset, not in `ORDER`) from the same parcel and the same Romps (2017) solution. It reads
only the lowest model levels. The earlier `RCM_sfc_cape.f90`, which also wrote `lcl`, is in
`f90_src/deprecated` (and its OpenMP copy in `f90_src_parallel/deprecated`).

**Output step of a variable (`outstep` in its header).** Every header of a variable with a time axis has `outstep`, the output step in hours. It is the highest frequency that CORDEX-CMIP6 (CMOR tables) or FPS-LUCAS request:
- `1`: hourly;
- `3`: 3-hourly (the pressure-level variables; and snw, snd, snc, mrfso, snm, mrsfl and the
  clear-sky radiation, which CORDEX-CMIP6 asks for at 6hr: written 3-hourly, the 6hr files are
  made by `tools/aggregate.sh -f 6hr`); clh, clm and cll are hourly (`outstep = 1`;
  CORDEX-CMIP6 asks for 6-hourly means, `outstep = 6`);
- `24`: daily (siconca; the LUCAS daily alb, albc, cVeg, lai, laiLut, npp, rough; and the daily maxima/minima);
- `0`: `wp_step` of the grid ini. This is only for the variables that CORDEX and LUCAS request at different frequencies: mrso, mrro, mrros, mrsol and tsl (CORDEX 6hr, LUCAS 1hr). So `wp_step = 3` for CORDEX and FPS-URB (3-hourly; the 6hr files by `tools/aggregate.sh -f 6hr`) and `1` for LUCAS.

How the step is applied:
- The hourly programs pass their output through `resample_output` (`shared_io_subs.f90`), so a shared program (`rad`, `cloud`) writes each variable at the step of its own header. Instantaneous values ("time: point") are taken at those hours; means become the mean over them (with time bounds); "time: sum" is summed.
- The pressure-level and soil-layer programs read the wrfout files every `outstep` hours.
- In `RCM_sfc_clouds`, clt, clh, clm and cll are hourly (the step of clh, clm and cll is set in
  the program, `vo_i`, and must match their headers).
- sund and z0 are kept hourly.

The earlier versions of the programs changed for this are in `f90_src/deprecated`.

**Interpolation to pressure levels (`RCM_plev_*`).** All the pressure-level programs use `plev_map` and `plev_interp` (`vert_interp_subs.f90`).
- `plev_map` builds, for the pressure level, a map of the model level k with p(k) ≥ p_level > p(k+1) at every point.
  - Pressure is smooth in the horizontal, so the search starts from the level found at the neighbouring point.
  - It moves down while p(k) < p_level and up while p(k+1) ≥ p_level. That is under one step per point on average.
  - It falls back to a scan from the bottom only if a column is not monotonic.
  - The map is kept from one time step to the next: the search at the first point starts from its level at the previous time step.
- The map is built first, from P and PB. The fields to interpolate (T, QVAPOR, U, V, W, PH, PHB …) are then read and computed only on the model levels the map uses, `plev_k1`..`plev_k2`: the lowest bracketing level of all points to the highest + 1. At one pressure level that is a few levels instead of `nz`.
- `plev_interp` interpolates any field linearly in log(p) with that map, so u and v share one map.
- Points where the level is below the ground or above the model top are missing.
- The earlier programs are in `f90_src/deprecated`. The results are the same, except that a level lying between the two top model levels is now interpolated; the old top-down search never tested that pair.
- The versions that read every model level of the fields are in `f90_src/deprecated/plev_fullread` (and `f90_src_varcalendar/deprecated/plev_fullread`). Their results are the same.

**Interpolation to heights above the ground (`RCM_zlev_*`).** The same procedure, with `zlev_map` (`vert_interp_subs.f90`):
- The height above the ground of the mass levels, z, comes from PH, PHB and HGT (as before), in `zlev_heights`. PH and PHB are read only up to the level just above the previous time step's `zlev_k2` (at most level 20). If any point above level 1 might need a higher level (z at the top level read ≤ h), they are read again up to level 20 for that time step, and the log says so. Every point then gets the same bracket as with all 20 levels, so the results do not change.
- `zlev_map` builds, for the height h, a map of the model level k with z(k) < h ≤ z(k+1) at every point. That is the bracket of the earlier search from the bottom.
- The search starts from the level of the neighbouring point; the first point starts from its level at the previous time step.
- The fields (T, P, PB, QVAPOR, U, V) are then read and computed only on the levels the map uses, `zlev_k1`..`zlev_k2`.
- The interpolation of each program is unchanged: linear in z (`hus`, `ta`), or the power law of the winds (`ua`, `va`, `uava`).
- The programs use the lowest 20 model levels (`nz = 20`): enough for 300 m even with a very well resolved boundary layer (FPS-URB). A height not above the lowest model level (z(1) ≥ h) or above level 20 is missing.
- The wind programs (`ua`, `va`, `uava`) used 15 and 14 levels before; they use 20 too.
- The earlier programs are in `f90_src/deprecated` (and `f90_src_varcalendar/deprecated`). The results are identical, except for the winds at heights above level 14 or 15, which were missing before.
- The versions that read PH and PHB on all 20 levels at every time step are in `f90_src/deprecated/zlev_fullph` (and `f90_src_varcalendar/deprecated/zlev_fullph`). Their results are the same.

**Surface wind stress (`tauu`, `tauv`).** `RCM_sfc_tauu` and `RCM_sfc_tauv` write ρ u*² u10/|U10| (and v10), with the 10 m wind rotated to the Earth axes and the moist-air density at 2 m, PSFC / (Rd T2) · ε(1+q)/(ε+q) (q = Q2). u* is `USTM` when it is in wrfout, else `UST` (the log says which):
- `UST` of the revised MM5 surface layer (`sf_sfclay_physics = 1`) includes the convective velocity in the wind speed; `USTM` does not, so ρ USTM² ≈ ρ CD U10² (CD and U10 of the same scheme).
- With YSU the stress applied to the lowest level is ρ USTM²; with BouLac without BEP it is ρ UST². Add `USTM` to wrfout (`+:h:0:USTM` in the iofields file) for the YSU runs.
- In urban cells with BEP or BEP+BEM, part of the stress is the drag on the canopy levels, which neither represents.
- The previous versions (always UST) are in `f90_src/deprecated/tau_ust` (and `f90_src_varcalendar/deprecated/tau_ust`). Without USTM in wrfout the results are identical.

**Omega on pressure levels (`plev_wap` varset).** `RCM_plev_wap.f90` writes the LUCAS
`wap` as `wap1000` … `wap30` (Pa s-1, every `wp_step` hours, instantaneous): omega = -rho g w on
the model levels (from `W`, `T`, `QVAPOR`, `P`, `PB`), interpolated in log(p) to the
level `pres` of the header as `RCM_plev_wa`. It is not in `ORDER`; run it with
`./run.sh lucas 2000 2010 plev_wap`. The line with 20 and 10 hPa is commented, as for
the other pressure-level varsets.

**Hourly land cover for land-use change runs (`landuse` varset).** For LUCAS,
where the land-use maps change during the run, `RCM_sfc_landuse.f90` writes the
seven fractions and `lcvr` every hour (instantaneous, `time: point`), from `LANDUSEF` /
`LU_INDEX` of each wrfout file, so they follow the maps whenever they change and
can be used as a mask at any time step. It is not in `ORDER`; run it with
`./run.sh lucas 2000 2010 landuse`. Daily and monthly means of the fractions are in
`tools/aggregation_table.txt`.

### WRF output fields (`config/iofields_cordex_fpsurb_lucas.txt`)

The iofields lines that put in wrfout every field the programs of the CORDEX, FPS-URB-RCC and LUCAS experiments read (all varsets, the optional ones included). Several are not on the history stream by default in WRF 4.5.1 and 4.6 (`LANDUSEF`, read from the first wrfout file by `fx` and `landuse`, else from the geo_em file, which does not follow land-use changes during the run; `AOD5502D`; `ZNT`; `TSK_RURAL`; `USTM`; `SWDDIR`, the direct shortwave at the surface, read by `RCM_sfc_rsdsdir` for `rsdsdir`; `SWDDIF`, the diffuse shortwave at the surface, read by `RCM_sfc_rsdsdiff` for `rsdsdiff`; `SWDDIR` also for `sund`, the direct normal irradiance SWDDIR/cos z with cos z computed by `calc_coszen`, NOAA Solar Calculator), and a CORDEX iofields file often removes others (`ACSNOM`, and the Noah-MP fields of the `lsm` varset).

- The file has only `+` lines. Append it at the end of the experiment's iofields file: WRF applies the lines in order, so a field removed above is added back.
- WRF stops reading at the first blank line; a line with `#` anywhere is a comment.
- A field already on the stream, or not in that build (the FPS-URB urban fields, Noah-MP fields, `QKE` without MYNN, `QHAIL`, the `I_` counters without `bucket_J`) only gives a warning, as long as `ignore_iofields_warning = .true.` (the default).
- iofields uses the names in wrfout, which are not always the Registry names (e.g. `TC_URB` for the Registry `TC_URB2D`).
- The daily extremes (`wxtrm`) come from the wrfxtrm file, stream 3 with `output_diagnostics = 1`; the file lists them on `h:3` too.
- Read only from geo_em, so not in the file: `HGT_M`, `CLAT`/`CLONG`, `XLAT_M`/`XLONG_M`, `FRC_URB2D`, `SCT_DOM` and the projection attributes.

When a program starts reading a new wrfout field, add it to the file. wrfout written
before a line was added lacks that field: `tools/check_wrfout.py` (§11) writes a varsets
file for it, with the older programs where there are (`tools/wrfout_fallback.txt`).

### Fortran program naming

Each varset maps to one or more variable "groups", each with its own
program pattern:

```
[out1]="RCM_sfc_VAR:tas,ts,th,..."                # RCM_sfc_tas.f90, RCM_sfc_ts.f90, ...
[cloud1]="RCM_sfc_cloud:clh,clm"                  # always RCM_sfc_cloud.f90
[plev_ta]="RCM_plev_ta:ta1000,ta925,...,ta30"      # always RCM_plev_ta.f90, all 16 levels
[zlev_uava0]="RCM_zlev_uava:va50m,va100m,va150m"   # always RCM_zlev_uava.f90
```

`VAR` in a program pattern gets substituted with the current variable; a
pattern without `VAR` is used as-is for every variable in that group:

- **sfc**: mostly per-variable (`RCM_sfc_<var>`) — `out1`, `out2`, `soil`,
  `snw`, `wpth*`. But `cloud*` → always `RCM_sfc_cloud`, `wxtrm` → always
  `RCM_sfc_xtrm`, and `rad` → always `RCM_sfc_rad`.
- **plev** / **zlev**: one fixed program per family (`RCM_plev_ta.f90`
  handles `ta1000` ... `ta30`).

Either way, `run_out_generic.sh` runs the program **once per variable (or
level)**, and each run is an independent pass over the year's WRF files.
So any varset can be split between variables or levels — a single
variable or level is the smallest unit.

The one name that matters: the varset that runs `RCM_sfc_xtrm` must be
called **`wxtrm`** (or `testex`) — `run_out_generic.sh` reads the
`wrfxtrm` files instead of `wrfout` only for those names.

`plev_uava` and `zlev_uava0`/`zlev_uava1` list only `va*` variables, but
their programs (`RCM_plev_uava` / `RCM_zlev_uava`) write both `ua` and `va`
— see §7 for how the `ua` files are archived.

The fixed (time-independent) fields are the **`fx`** varset,
`[fx]="RCM_fx_VAR:orog,sftlaf,sftlf,sfturf,sftgif"` (one `RCM_fx_<var>`
program each). It isn't in `ORDER` or any stream: submit it once on its
own, as in §0 "Extracting a single variable/varset".

### Scheduling and chaining

Alongside `VARSETS[]`, the same file holds:

* **`TIME[]`** — walltime to request for each varset's processing job.
* **`MEM[]`** / **`DEFAULT_MEM`** — memory for each varset's processing
  job (8G unless listed).
* **`CP_TIME[]`** / **`DEFAULT_CP_TIME`** — walltime for each varset's
  archive job.
* **`ORDER`** — the varsets `run_analysis.sh` submits directly (see
  [§0](#0-job-submission-instructions)).
* **`NEXT[]`** and **`ADVANCE_YEAR[]`** — see
  [§8, Chaining behaviour](#8-chaining-behaviour).
* **`CP_EXTRA[]`** — see [§7, Archiving](#7-archiving).

See [§10, Adding/changing a variable set](#10-addingchanging-a-variable-set)
for how to extend this file.

## 6. Submission Scripts (`scripts` folder)

Only 3 job scripts now, each replacing what used to be a whole family of
per-variable files. Every job is submitted through `submit.sh` (in the repo
root), and the two job scripts that need the experiment load it with
`scripts/load_experiment.sh`.

| Script | Replaces | Role |
|---|---|---|
| `run_out_generic.sh` | all `run_out_*.sh` | processes one varset for a year range, then submits the archive job and (if configured) the next varset in the chain |
| `run_cp_generic.sh` | all `run_cp_*.sh` | archives one varset's output to ECFS + remote |
| `run_analysis.sh` | itself (orchestrator; `--time` from `ANALYSIS_TIME` in `config/varsets_chain.sh`, 45 min) | submits every varset in `ORDER`, 120s apart |
| `run_check_archive.sh` | — (new; `--time` from `CHECK_TIME`, 2 h) | runs `tools/check_archive.sh` on a node (`check_archive.sh -b`, §11) |

**Slurm settings:** all set once in `env.site.sh` (`JOB_QOS`,
`JOB_NODES`, `JOB_NTASKS`, `JOB_HINT`, `JOB_ACCOUNT`, `JOB_MAIL_TYPE`,
`JOB_MAIL_USER`, `JOB_CHDIR` — §4); the scripts have no `#SBATCH` lines.
`#SBATCH` lines are read by `sbatch` before a script starts, so a script
can't load them from a file itself; instead every job is submitted through
`submit.sh`, which reads these values from `env.site.sh` and passes them
on the `sbatch` command line. That includes the jobs the scripts submit
for each other, so **submit your first job through `submit.sh` too**
(§0) — a job started with plain `sbatch` won't get these settings.
Per-job settings come from `config/varsets_chain.sh`, also through
`submit.sh` (step 5 below).

The 3 scripts are fully generic — you should not need to edit them.

**What `submit.sh` does**, for every job:

1. Works out `ROOT_DIR` from its own location (symlinks resolved).
2. Splits its arguments into `sbatch` options (anything starting with
   `-`) and the script name plus that script's arguments.
3. Reads `env.site.sh` in a subshell and keeps only the `JOB_*` values
   and `EXPERIMENT` — so the modules and compiler settings in
   `env.site.sh` don't leak into the job's environment.
4. Checks the experiment folder exists, then passes `ROOT_DIR`, the
   experiment (as `CMOR_EXPERIMENT`, §2) and the varset file (as
   `CMOR_VARSETS`, default `varsets_chain.sh`, a file in `config/`) to the job.
5. For `run_out_generic.sh` and `run_cp_generic.sh`, looks up the varset
   (their 4th argument) in that varset file and adds its per-job flags:

   | Flag | Processing job (`run_out_generic.sh`) | Archive job (`run_cp_generic.sh`) |
   |---|---|---|
   | `--job-name` | `wrf-<varset>` | `cp-<varset>` |
   | `--time` | `TIME[<varset>]` | `CP_TIME[<varset>]`, else `DEFAULT_CP_TIME` |
   | `--mem` | `MEM[<varset>]`, else `DEFAULT_MEM` | — |
   | `--output`, `--error` | `wrf-<varset>.%j.out` | `cp-<varset>.%j.out` |

   An unknown varset stops with an error.
6. Calls `sbatch` with these flags first and your own flags after,
   skipping any flag you already gave, so your flags win. Write your
   flags as `--option=value` (a value after a space would be read as the
   script name).

**What a processing job (`run_out_generic.sh`) does:**

1. Loads `env.site.sh`, the experiment (`scripts/load_experiment.sh`,
   which also checks it — §2) and `config/varsets_chain.sh`.
2. For each year, then each grid, then each group and variable of the
   varset: builds the namelist (the grid's ini file with its placeholders
   filled in, plus `header/header_<var>`), compiles the program and runs it
   in `${ROOT_RUN_DIR}/<varset>`. **If a compile or a program run fails,
   the job stops there** with an error naming the program, variable, grid
   and year: no archive job and no next job are submitted, and the job
   shows as FAILED, so a broken stream stops instead of carrying on with
   missing output.
   **With `REPACK="on"`** (the default) each program's new files are then
   repacked in place with `tools/ncrepack-cordex` — a copy of
   [ncrepack-cordex](https://github.com/WCRP-CORDEX/ncrepack-cordex)
   v0.2 (BSD 3-Clause, `tools/ncrepack-cordex.LICENSE`): `time` and
   `time_bnds` in one chunk, the data variable rechunked (6 time steps for
   `1hr`/`mon`, 4 for `6hr`), shuffle + deflate 1 + Fletcher32, and the
   internal metadata collated at the start of the file. The values and
   attributes are not changed. Only the files written by that run are
   repacked (other jobs write into the same folder at the same time); a
   failed repack stops the job like a failed program, and leaves the file
   as written. The archive job therefore copies repacked files. Check them
   with `ncrepack-cordex-check` (Python; `pip install pyfive packaging`, or
   the conda install in the ncrepack-cordex README).
3. If `ARCHIVE="on"`, submits the archive job (§7), and a second one for
   its `CP_EXTRA[]` companion.
4. Submits the next varset of its stream (§8).

**Arguments:** `run_out_generic.sh` and `run_cp_generic.sh` take
`<datebeg> <dateend> <year_lim> <varset>`; `run_analysis.sh` takes
`<datebeg> <dateend> <year_lim>` and submits every `ORDER` entry, 120 s
apart.

## 7. Archiving

**Archiving is optional.** It copies the CMORised files to ECMWF's tape
archive (ECFS, with `emkdir`/`ecp`) and to a remote server (`scp`) — the
setup used at IDL-FCUL, which other sites may not have. Turn it on or off
with `ARCHIVE` in `env.site.sh` (§4): `"on"` or `"off"` (the template's
default is `"off"`; an `env.site.sh` without the line keeps it on). With it
off, the output simply stays in each grid's `OUTPUT_DIR`, and chaining
(§8) is unaffected.

With `ARCHIVE="on"`, after processing each varset `run_out_generic.sh`
submits `run_cp_generic.sh` for the same varset. It reads the same
`VARSETS[<varset>]` entry, flattens every group into one plain variable
list, and archives **that job's years** of each variable (files
`<var>_..._<yyyy>...`, from `datebeg`/`dateend`; plus time-independent
`<var>_..._fx.nc` files) to ECFS and a remote server — earlier years
aren't sent again. There's nothing varset-specific to write — adding a
new varset to `config/varsets_chain.sh` automatically gets archiving for free.

**Archived files are never deleted** — they stay in `OUTPUT_DIR`, since a
copy can fail or be incomplete. If a variable has no files for those
years, or an `ecp`/`scp` fails, the job reports it, carries on with the
other variables, and ends as FAILED so you can see it and resubmit:

```bash
./submit.sh run_cp_generic.sh <datebeg> <dateend> <year_lim> <varset>
```

The `scp` to `REMOTE_HOST` is retried: up to `COPY_ATTEMPTS` times per
variable (default 3), `COPY_WAIT` seconds apart (default 300), both set in
`env.site.sh`. Only a variable that fails every attempt counts as failed.
If the server is down, each variable can wait
`(COPY_ATTEMPTS-1) × COPY_WAIT` seconds before giving up, so for varsets
with many variables keep `CP_TIME[]` long enough (or lower the two values).

`plev_uava`, `zlev_uava0` and `zlev_uava1` list only their `va*`
variables, but their programs also write the matching `ua*` files, so
their archive step needs two jobs. `CP_EXTRA[]` in `config/varsets_chain.sh`
names the companion varset that lists the `ua*` variables (`plev_ua`,
`zlev_ua0`, `zlev_ua1` respectively). Those are archive-only entries:
never processed, not in `ORDER` or `NEXT[]`. When `CP_EXTRA[$VARSET]` is
set, `run_out_generic.sh` submits a second `run_cp_generic.sh` job for
that companion.

The archive step's modules and remote host (which differ from the
compile/run environment) live in `env.site.sh`: `CP_MODULES`,
`REMOTE_HOST`. The output directory and the ECFS/remote archive paths are
per grid, in the experiment file (`OUTPUT_DIR[]`, `ECFS_BASE[]`,
`REMOTE_BASE[]` — §2): each grid is archived from its own output directory
to its own paths.

## 8. Chaining behaviour

Each varset's year loop resubmits another varset when it finishes (`NEXT[]`
in `config/varsets_chain.sh`). The varsets are arranged in 10 parallel
"streams", balanced on measured run times so each takes about the same
time per model year (~21h) — [`config/README.md`](config/README.md)
has the full table:

- **2-hop chains**: `plev_uava→wxtrm`, `cloud1→wpth1`, `cloud2→wpth3`,
  `plev_zg→snw`, `plev_ta→wpth2`, `rad→out1`
- **3-hop chains**: `plev_wa→zlev_hus→zlev_ta`, `plev_hus→soil→out2`
- **Self-loops** (resubmits itself each year): `zlev_uava0`, `zlev_uava1`

`ORDER` holds the first link of each stream. Exactly one link per stream
advances `yeari`/`yearf` (`ADVANCE_YEAR[]`) — the last one before the
chain returns to its first link — so each stream advances one year per
full round-trip, not per hop.

`year_lim` decides when a stream stops:

- the **advancing** link only resubmits if the last year it processed
  (`yearf`, from `dateend`) is before `year_lim`, so it runs `year_lim`
  once and then stops instead of starting `year_lim + 1`. It resubmits for
  the next block of the same length (one year for normal jobs), cut off at
  `year_lim`;
- the **other** links resubmit while their first year (`yeari`, from
  `datebeg`) is `<= year_lim`, with the same dates, so they always run
  `year_lim` too — the advancing link is the one that ends the stream.

To rebalance (e.g. after run times change), run `report_walltimes.sh` and
move variables between varsets: every program runs once per variable or
level, so any varset can be split.

## 9. Where the code lives (`ROOT_DIR`)

This repo can live anywhere (e.g. `$HPCPERM/CORDEX/scenarios/Analysis`)
— it does **not** need to be checked out into your submission/scratch
directory. There's nothing to export: `submit.sh` works out `ROOT_DIR`
from its own location and passes it to every job it submits (and the
scripts submit their follow-up jobs through it too).

To submit from another directory (e.g. `$SCRATCH/Analysis`), call
`submit.sh` by its path, or put a symlink to it there:

```bash
cd $SCRATCH/Analysis
ln -s $HPCPERM/CORDEX/scenarios/Analysis/submit.sh .
./submit.sh run_analysis.sh 20010101 20011231 2005
```

The symlink is resolved, so `ROOT_DIR` still points at the repo. (The
scripts themselves can't find the repo from `$0`, because Slurm runs a
spooled copy of them — which is why they must be submitted through
`submit.sh` rather than plain `sbatch`.)

This is completely independent of:
- **where you submit from** — anywhere, e.g. `$SCRATCH/Analysis` (set
  `JOB_CHDIR` in `env.site.sh` if you want job logs to land there)
- **`ROOT_RUN_DIR`** (experiment file) — scratch working directory used
  while processing (e.g. `$SCRATCH/ssp370`)
- **`OUTPUT_DIR[]`** (experiment file) — where each grid's finished output
  files land before archiving (e.g. `$SCRATCH/ssp370/output`)

## 10. Adding/changing a variable set

Edit `config/varsets_chain.sh` — and make the same change in
`config/varsets_single.sh`, so the single layout (§0) has it too:

```bash
declare -A VARSETS=(
  ...
  [my_new_set]="RCM_sfc_VAR:varA,varB,varC"          # per-variable program
  # or: [my_new_set]="RCM_sfc_myprog:varA,varB,varC" # one fixed program
)
declare -A TIME=(
  ...
  [my_new_set]="04:00:00"
)
```

Add it to `ORDER` if it should be submitted directly by `run_analysis.sh`,
to `NEXT[]` if some varset should chain into (or from) it, and to
`ADVANCE_YEAR[]=1` if it should advance the year before resubmitting.
If its jobs need more than the default 8G of memory, add a `MEM[]` entry
(e.g. `[my_new_set]="16G"`); otherwise it uses `DEFAULT_MEM`.

## 11. Helper scripts

All in `tools/`; run them from the repository folder (`bash tools/<script>`)
or through a symlink.

### `report_walltimes.sh` — longest run per varset

Pulls real run times from Slurm's accounting (`sacct`) for the jobs this
pipeline has submitted (`wrf-<varset>` / `cp-<varset>`), so you can check
the limits in `config/varsets_chain.sh` against real runs. It only reports; it
never edits anything.

Run it **directly on an HPC login node, not through `sbatch`** (it can be
a symlink, e.g. in `$SCRATCH` — the config is found next to the real file):

```bash
bash tools/report_walltimes.sh --since 2026-08-01
```

| Option | Meaning | Default |
|---|---|---|
| `--since` | `sacct` start time, e.g. `2026-08-01` or `now-30days` | `now-30days` |
| `--margin` | percent added to the longest run for the suggestion | `25` |
| `--clusters` | `sacct -M` value, e.g. `ac` or `ac,ad` | `all` |

It searches **all** clusters by default: ECMWF's Atos HPC is split into
several clusters (aa/ab/ac/ad), and `sacct` otherwise only sees the login
node's own. It uses top-level jobs only (`sacct -X`).

Per job name it prints the number of completed runs, the longest one
(`MaxElapsed`), a suggested limit (longest + margin), the limit set in
`config/varsets_chain.sh` (`TIME[]` for `wrf-*`, `CP_TIME[]`/`DEFAULT_CP_TIME`
for `cp-*`) and the clusters used. Notes flag **LIMIT TOO SHORT** (the
longest run already exceeded the limit), **tight** (less than the margin
to spare), and jobs that only timed out, ran out of memory, failed or were
cancelled. A job that hit its time limit needed *more* than its limit, so
it is flagged rather than measured.

### `lint_varsets.sh` — check `config/varsets_chain.sh` / `varsets_single.sh`

A quick consistency check, no Slurm or compiler needed:

```bash
bash tools/lint_varsets.sh                     # config/varsets_chain.sh; exit status 1 if any error
bash tools/lint_varsets.sh varsets_single.sh   # the single layout
```

It reports an **error** if:

1. a processed varset (in `ORDER` or a `NEXT[]` target) has no `TIME[]`
   entry — archive-only entries are exempt;
2. a `NEXT[]` entry names, or belongs to, a varset that doesn't exist;
3. a `CP_EXTRA[]` entry names a varset that doesn't exist;
4. an `ADVANCE_YEAR[]`, `CP_TIME[]` or `MEM[]` key isn't a varset (typo);
5. an `ORDER` entry isn't a varset;
6. a program has no `f90_src/<program>.f90`, or a variable has no
   `header/header_<var>`;

and a **warning** for every varset without its own `CP_TIME[]` (it uses
`DEFAULT_CP_TIME`).

### `make_varcalendar.py` — keep `f90_src_varcalendar` in step with `f90_src`

The programs of [`f90_src_varcalendar`](f90_src_varcalendar/README.md) (any
simulation period) are made from those of `f90_src` and `f90_src_parallel`.
After changing a program there:

```bash
tools/make_varcalendar.py           # remake f90_src_varcalendar
tools/make_varcalendar.py --check   # exit status 1 if it is out of step with f90_src
```

`RCM_sfc_xtrm` and `RCM_sfc_wsgsmax` were converted by hand: change both copies.

### `check_and_found_var.sh` — which variables were extracted, per year

Checks the output folders for every variable, without reading the
extraction logs. Run it **directly on a login node** (it only lists
files); it can be a symlink, e.g. in `$SCRATCH` — the repository
(`env.site.sh`, `config/`, `scripts/`) is found in the folder above the
real file's `tools/`.

The variables and the experiment are chosen as for `check_archive.sh`
(below): without `-v`, every variable of the chained varsets in
`config/varsets_chain.sh` (`ORDER`, their `NEXT` links and `CP_EXTRA`
companions), plus the varsets of `-s`; with `-v <file>`, those in the file
(one per line, `#` comments allowed; e.g. `tools/variables.txt`, the 172
CORDEX variables). Without `-e` and `-v`, at a terminal, it asks the
experiment (Enter keeps `EXPERIMENT` from `env.site.sh`).

```bash
ln -s $HPCPERM/CORDEX_Cmor/tools/check_and_found_var.sh $SCRATCH/
cd $SCRATCH
./check_and_found_var.sh 2015 2020                    # asks the experiment; the chained varsets
./check_and_found_var.sh -e lucas -s lsm 2015 2020    # another experiment, and lsm
./check_and_found_var.sh -v $HPCPERM/CORDEX_Cmor/tools/variables.txt 2015 2020
```

The output folders come from the experiment: `OUTPUT_DIR` of every grid in
`run[]` (`experiments/<name>/<name>.sh`), each checked on its own. A
variable counts as extracted for a year if any of its files covers that
year — old and new file names, one or several years per file (the old
daily names ending on 1 January of the next year count for their own year
only); fx files are not checked.

Per grid it writes to `${ROOT_RUN_DIR}/check_<grid>/`:

| File | Content |
|---|---|
| `found_<year>.txt` | variables extracted for that year |
| `missing_<year>.txt` | `<varset> <variable>` for every variable not extracted — the varset to resubmit, from `config/varsets_chain.sh` (the running varsets, `ORDER` and their `NEXT` links, are preferred; several are comma-separated) |
| `missing_summary.txt` | each missing variable with the years it is missing |

| Option | Meaning |
|---|---|
| `-e <name>` | experiment (asked for without `-e` and `-v`, at a terminal) |
| `-v <file>` | variables to check (default: those of the chained varsets) |
| `-s <varset,...>` | without `-v`: also these varsets |
| `-o <dir>` | another folder for the reports |
| `-r <dir>` | the repository folder, if the script is kept elsewhere |

### `check_archive.sh` — were the files archived correctly?

Checks, per year, that every variable reached the archive intact: the
remote server (`REMOTE_HOST:REMOTE_BASE/<var>/raw`, default) and/or ECFS
(`ECFS_BASE/<var>`). Like `check_and_found_var.sh`, it takes everything
from the experiment and `env.site.sh` (grids, `OUTPUT_DIR`, `REMOTE_BASE`,
`ECFS_BASE`, `REMOTE_HOST`) and can be a symlink. It runs where you start
it, or with `-b` as a job on a compute node.

**Which variables.** With `-v <file>`, those in the file (e.g.
`tools/variables.txt`). Without `-v`, every variable the chained varsets
extract: the varsets of `ORDER` in `config/varsets_chain.sh` and all their
`NEXT` links, with their `CP_EXTRA` companions (`plev_ua`, `zlev_ua0`,
`cape_x`, …) — so a varset added to a stream is checked with no list to
update. `-s <varset,...>` adds varsets outside the streams (e.g. `-s lsm`).
`fx` files have no years, so `-s fx` always reports them missing.

**Which files.** Only the files of this run: names containing the grid's
`outdom` from its ini (e.g.
`_PARIS-3_ERA5_evaluation_r1i1p1f1_IDL-FCUL_WRF451R-CTRL_v1-r1_`), so copies
left from an older run with another name (e.g. `…_WRF451R_v1-r1_`) are not
counted. `-m <text>` matches another text instead; `-m all` takes every file.

**Which experiment.** `-e <name>`. Without `-e` and `-v`, at a terminal,
it asks, with `EXPERIMENT` from `env.site.sh` as the default (Enter keeps
it). Otherwise (`-v` given, or in a job) it uses `CMOR_EXPERIMENT`,
`EXPERIMENT`, or `EXPERIMENT` from `env.site.sh`.

```bash
ln -s $HPCPERM/CORDEX_Cmor/tools/check_archive.sh $SCRATCH/
cd $SCRATCH
./check_archive.sh 2015 2020                        # asks the experiment; remote server
./check_archive.sh -e fpsurb -d both 2015 2020      # remote server and ECFS
./check_archive.sh -e fpsurb -s lsm 2015 2020       # the streams and lsm
./check_archive.sh -v variables_fpsurb.txt 2015 2020
./check_archive.sh -b -e fpsurb -d both 2015 2020   # as a job (log: check-archive.<jobid>.out)
```

With `-b` it asks the experiment first (if needed), then submits
`scripts/run_check_archive.sh` through `submit.sh` with the same options:
account, qos and mail from `env.site.sh`, `--time` from `CHECK_TIME` in the
varsets file (default 2 h). The options reach the job in
`CHECK_ARCHIVE_ARGS`, not after the script name, where ECMWF's `ecsbatch`
would read `-e`, `-d`, `-t` as its own; so for another time limit:
`CHECK_ARCHIVE_ARGS="-e fpsurb -d both 2015 2020" ./submit.sh --time=04:00:00
run_check_archive.sh`. The reports go to the same folders. On the node the remote check needs `ssh` to `REMOTE_HOST`
without a password, as the archive jobs' `scp`; the ECFS check needs `els`.

The remote folder is listed with one `ssh` (as for `scp`, a key must let
you in without a password); ECFS with `els`. A copy is correct when it has
the same size as the original in `OUTPUT_DIR` (never deleted by the
archive job). If the original is gone (e.g. purged from `$SCRATCH`), the
copy must not be empty and must be within `-t` percent (default 5) of the
previous year's copy.

Per grid and archive it writes to `${ROOT_RUN_DIR}/check_archive_<grid>/<remote|ecfs>/`:

| File | Content |
|---|---|
| `found_<year>.txt` | variables archived correctly |
| `missing_<year>.txt` | `<varset> <variable>` with no archived file for that year |
| `size_mismatch_<year>.txt` | `<varset> <variable>  # <file>: <sizes>` — empty, truncated or suspicious copies |
| `problems_summary.txt` | every year with problems, and its missing and wrong-size lines |
| `found_<year>.sh`, `missing_<year>.sh`, `size_mismatch_<year>.sh` | the same three lists as bash arrays, ready to `source`: `declare -a var=("hfls" "pr" )` |

To redo a varset's copy, resubmit its archive job:
`./submit.sh run_cp_generic.sh <datebeg> <dateend> <year_lim> <varset>`.
The script exits with status 1 if anything is missing or wrong.

| Option | Meaning |
|---|---|
| `-b` | submit the check as a job (`scripts/run_check_archive.sh`) |
| `-e <name>` | experiment (asked for without `-e` and `-v`, at a terminal) |
| `-d remote\|ecfs\|both` | archive(s) to check (default `remote`) |
| `-t <pct>` | size tolerance against the previous year when the original is gone (default 5) |
| `-m <text>` | only archived files whose name contains it (default: the grid's `outdom`; `all`: any name) |
| `-v <file>` | variables to check (default: those of the chained varsets) |
| `-s <varset,...>` | without `-v`: also these varsets |
| `-o <dir>`, `-r <dir>` | as for `check_and_found_var.sh` |

### `tools/aggregate.sh` — daily and monthly files (and 3hr/6hr ones)

Makes the **daily** files from the sub-daily ones (1hr, 3hr or 6hr) and the
**monthly** files from the daily values, for every variable of the CORDEX-CMIP6
`day` and `mon` tables. It writes them next to the other files of each grid
(`OUTPUT_DIR`). Run it as a job:

```bash
./run.sh -a fpsurb 2015 2020                    # every variable that has files
./run.sh -a fpsurb 2015 2020 tas pr             # only these variables
./submit.sh --ntasks=8 --mem=32G run_aggregate.sh 2015 2020   # 8 variables at a time
```

or directly on a login node for a few variables:
`tools/aggregate.sh [-f day|mon|both|3hr|6hr|sub] [-j <n>] [-n] <first year> [<last year>] [<variable> ...]`
(`-n`: dry run, shows the sources and files).

* **How:** with NCO (`ncra`), which keeps the file exactly as the programs
  write it (grid mapping, cell corners, axis bounds, `type`, global
  attributes). The method of each variable is taken from the CMOR tables
  (`tools/aggregation_table.txt`):
  * **Daily:** the mean, maximum, minimum or sum of the 24 (1hr), 8 (3hr) or 4
    (6hr) values of each day. `prhmax` is the daily maximum of the hourly `pr`.
    Only whole days: the incomplete first or last day of a simulation that starts
    or ends during a day (`sim_start`/`sim_end`, §2) is left out.
    Variables already written as daily files (e.g. `tasmax`, `tasmin`,
    `sfcWindmax` from `wrfxtrm`) are taken from those files; `-s` recomputes
    them from the sub-daily files instead.
  * **Monthly:** the mean of the daily values. A plain `time: minimum` /
    `maximum` in the `mon` table means the minimum / maximum of the days.
    Incomplete months (e.g. the last days missing) are left out. The daily values
    are read from the daily files when they exist; with `-f mon`, the years that have
    no daily file yet (only sub-daily ones) get their daily files written first, and
    kept, so the daily step is never lost. Existing daily files are read, not
    rewritten, unless their 5-year file also holds such a year (then it is rebuilt
    with the new years and the old one moved to `superseded/`).
* **Time:** set to the archive specifications, whatever the time stamps of the
  input (instantaneous at 00:00, or interval data at hh:30). Daily values are at
  12:00, with `time_bnds` from 00:00 to 00:00. Monthly values are in the middle
  of the month (e.g. 16 Jan 12:00, 15 Feb 00:00), with bounds at 00:00 of the
  first day of the month and of the next month.
* **Files:** daily files hold **5 years** (years ending in 1–5 and 6–0), and
  monthly files **10 years** (1–0); the first and last files are shorter. The
  file covering a year asked for is (re)built whole, from every year of that
  period that has data. The daily or monthly files it replaces (e.g. the yearly
  `tasmax` files) are moved to `<OUTPUT_DIR>/superseded/`, never deleted.
* **Metadata:** `frequency`, `cell_methods` and `long_name` from the `day`/`mon`
  table, new `tracking_id` and `creation_date`, and a new first `history` line
  (`...found in table CORDEX-CMIP6_day.`) above the lines of the input. Files
  are NetCDF-4 classic, deflate 1 with shuffle, repacked with
  `tools/ncrepack-cordex` (unless `REPACK="off"`).
* **Job settings:** `AGGREGATE_TIME` in `config/varsets_chain.sh` (24 h). NCO comes
  from `MODULES`, else `AGG_MODULES` in `env.site.sh` (default `nco`).
  Temporary files go to the node's `$TMPDIR`. A year of hourly EUR-12 data takes
  about 2 minutes per variable, with little memory.
* **3-hourly and 6-hourly files (`-f 3hr`, `-f 6hr`, or `-f sub` for both):** for the
  3hr and 6hr datasets of the CORDEX-CMIP6 CMOR tables (`tools/subdaily_table.txt`,
  from WCRP-CORDEX/data-request-table `cmor-table/datasets.csv`; since 17 Nov 2026
  every 1hr dataset is also a 6hr one), made from the finer files: 1hr, or for 6hr
  the 3hr files when there are no 1hr ones (e.g. the pressure levels, written every 3 hours).
  One output file for each finer file of the years asked for, with its name
  (frequency and first/last time changed).
  * `time: point` variables: the values at 00, 06, 12, 18 UTC (6hr) or every 3 hours
    (3hr), as written: no averaging.
  * `time: mean` variables: the mean of the 6 (or 3, or 2) finer values of each
    window, windows from 00 UTC; time in the middle of the window and `time_bnds`
    at its ends. Only whole windows (the start or end of a simulation inside a
    window is left out). Missing values (1e20) stay missing.
  * Variables without finer files (written at 6hr by their program, e.g. the soil
    variables written at 6hr) are left alone. The radiation, snow and soil variables that
    CORDEX-CMIP6 asks for at 6hr are written 3-hourly, so their 6hr files come from here. Metadata as for daily files
    (`...found in table CORDEX-CMIP6_6hr.`).
  ```bash
  ./run.sh -a -f 6hr cordex 2015 2020     # 6hr files (-f sub: 3hr and 6hr)
  ./run.sh -a -f 6hr cordex 2015 2020 tas pr ta850   # only these variables
  ```
  The frequency goes to the job in `AGGREGATE_FREQ` (sbatch wrappers such as
  ecsbatch take the options after the script name as their own).
* The daily and monthly files are not archived automatically: resubmit the
  archive jobs (`run_cp_generic.sh`) of the varsets afterwards. The archive
  job picks files by their **first** year, so include the first year of each
  5- or 10-year file (e.g. 2011 for `..._day_20110101-20151231.nc`).

### `tools/check_wrfout.py` — wrfout without some fields (written before an iofields change)

The programs stop when a field they read is not in wrfout. wrfout written before a field was
added to `config/iofields_cordex_fpsurb_lucas.txt` (`SWDDIR`, `SWDDIF`, `ZNT` in
Dec 2026) needs another varsets file. `tools/check_wrfout.py` checks the first wrfout (and
wrfxtrm) file of each grid against the fields every program of the varsets reads (the
header's `wrfvar`, `I_<wrfvar>`, the fields the program opens and needs; not the optional
ones, not `fx`) and, if some are missing, writes `config/<varsets file>_oldwrfout.sh`:

* a variable with a line in `tools/wrfout_fallback.txt` is moved to a group of that folder,
  `deprecated/old_wrfout/RCM_sfc_VAR:<var>`: `run_out_generic.sh` builds the program of
  `f90_src/deprecated/old_wrfout/` (and its `f90_src_varcalendar` copy) and reads the header
  of `header/deprecated/old_wrfout/` where they exist, else the usual ones;
  * `sund` without `SWDDIR`: the earlier program, with the header with `SWDOWN` (global
    shortwave ≥ 120 W m-2, more sunshine than the WMO direct normal ≥ 120 W m-2);
  * `z0` without `ZNT`: z0 = 10 exp(-0.4 U10/UST) (the program before `ZNT`, rounded to
    1e-6 m, missing where U10 or UST is 0);
* any other variable that needs a missing field is left out (`rsdsdir` without `SWDDIR`,
  `rsdsdiff` without `SWDDIF`, `rough` without `ZNT`, the urban variables without the
  urban fields…). A varset left empty is taken out of `ORDER` and of its stream (`NEXT`
  and `ADVANCE_YEAR` pass to the link before it).

The new file is the varsets file it starts from with these changes appended (gitignored;
regenerate it after a change in that file). `run.sh` runs the check on the first wrfout of
the years asked for and warns when fields are missing.

```bash
tools/check_wrfout.py -e cordex                 # from varsets_chain.sh: varsets_chain_oldwrfout.sh
tools/check_wrfout.py -e cordex -s              # from varsets_single.sh
tools/check_wrfout.py -w /path/wrfout_d01_2015-01-01_00_00_00 -n   # one file, report only
./run.sh -V varsets_chain_oldwrfout.sh cordex 2015 2020
./run.sh -V varsets_single_oldwrfout.sh cordex 2015 2020 out2 rad
```
Needs `python3` and `ncdump`. Without a wrfxtrm file the `wxtrm` programs are not checked.

### `tools/ncrepack-cordex` — repack existing files

The jobs repack new files themselves (§6). For files written before that, or
by `merge_soil_monthly.sh`, repack them in place (needs the HDF5 tools):

```bash
module load hdf5            # or the hdf5-parallel module of MODULES
tools/ncrepack-cordex -o $SCRATCH/output_d01/*.nc
```

Without `-o` a new `<file>_ncrepack` is written next to each file instead.

### `merge_soil_monthly.sh` — monthly soil files to one file per year

The soil programs (`RCM_sfc_tsl`, `RCM_sfc_mrsol`, `RCM_sfc_mrsfl`) now write
one 6hr file per year, as CORDEX-CMIP6 wants. The old monthly versions are
kept as `RCM_sfc_<var>_monthly.f90` (use `RCM_sfc_VAR_monthly` as the
program pattern in a varset to run them). This script joins monthly files
that were already produced into yearly ones:

```bash
module load nco
bash tools/merge_soil_monthly.sh -g experiments/cordex/cordex_global_EUR-12_d01.ini \
     -r $SCRATCH/output_d01/orog_<...>_fx.nc \
     -o $SCRATCH/soil_yearly  $SCRATCH/output_d01
```

For each variable and year it needs all 12 monthly files
(`<var>_..._6hr_YYYYMM0100-YYYYMMDDhh.nc`), joins them in time order with
`ncrcat`, and writes `<var>_..._6hr_YYYY01010000-YYYY12311800.nc`. By
default it also brings the metadata up to the current write routines
(values from the global ini given with `-g`): global attributes,
`tracking_id`, `history`, the `rotated_latitude_longitude` grid mapping,
time in days with `calendar = "proleptic_gregorian"` and `units_metadata`
(and no `time_bnds`, as these are instantaneous variables), the soil
coordinate `depth`/`depth_bnds` at the layer middles, NetCDF-4 classic
with deflate level 1. The cell corners (`vertices_lon`/`vertices_lat`)
and axis bounds can't be rebuilt from the monthly files, so they are
copied, with `lon`/`lat`, from a reference file given with `-r`: any file
of the same grid written by the current code, e.g. the orog fx file. The
result is the same as running the new yearly program.

| Option | Meaning |
|---|---|
| `-g <ini>` | experiment global ini (needed unless `-m`) |
| `-r <file>` | reference file of the same grid from the current code (needed unless `-m`) |
| `-o <dir>` | output folder (default: the input folder) |
| `-v "tsl mrsol mrsfl"` | variables to merge |
| `-y "2015 2016"` | only these years |
| `-m` | merge only, metadata kept as in the monthly files |
| `-p` | merge a year with fewer than 12 months |
| `-f` | overwrite an existing yearly file |

The monthly files are never changed or deleted; check the yearly files
and remove the monthly ones yourself.

## Notes / things to double check before first real run

- The compile step (Fortran module + subs + program) still runs once per
  variable, per year, exactly as in the original — including recompiling
  the same fixed program (e.g. `RCM_sfc_rad.f90`, `RCM_plev_ta.f90`)
  repeatedly for each variable/level in its group. Harmless, just matches
  the original's per-variable compile pattern.
- Scripts use `#!/bin/bash` explicitly (not `#!/bin/sh`) since they rely on
  bash associative arrays.
- Several `TIME[]` values are estimates (out1, out2, zlev_uava0/1 and the
  split varsets — see [`config/README.md`](config/README.md)). Run
  `report_walltimes.sh` after the first full year and adjust.
- `CP_TIME[]`: the longest archive job measured is `cp-out1` at 1h31;
  every varset currently uses 20h.
- `plev_ua`, `zlev_ua0`, `zlev_ua1` are archive-only `VARSETS[]` entries
  (§7); `cloud`, `tau`, `zlev_va0`, `zlev_va1` are kept for manual runs
  only.
