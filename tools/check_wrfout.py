#!/usr/bin/env python3
"""
tools/check_wrfout.py — check that the wrfout (and wrfxtrm) files of an experiment have every
field the programs of the varsets read, and, when some are missing (wrfout written before a
field was added to config/iofields_cordex_fpsurb_lucas.txt, e.g. SWDDIR, SWDDIF, ZNT),
write a varsets file for those files:
  - a variable with a fallback in tools/wrfout_fallback.txt is moved to a group of its
    folder (e.g. deprecated/old_wrfout/RCM_sfc_VAR:z0): run_out_generic.sh then builds the
    program and/or reads the header of f90_src/<folder>/ and header/<folder>/;
  - any other variable that needs a missing field is left out (a varset left empty is taken
    out of ORDER and of its stream: NEXT and ADVANCE_YEAR are passed on to the link before it).
The new file is the varsets file it starts from (config/varsets_chain.sh, or -s
config/varsets_single.sh) with the changes appended at its end: config/<name>_oldwrfout.sh.
Use it with  ./run.sh -V varsets_chain_oldwrfout.sh <experiment> <years>.

What a variable reads: the wrfvar of its header (and I_<wrfvar> for the bucket programs),
the fields its program opens with nf90_inq_varid('<FIELD>') followed by ncerror (the optional
ones, read only when present, are not counted). LU_INDEX and LANDUSEF of the programs that
call landuse_field are not required: without them in wrfout those programs read them from the
geo_em file (a note is printed). The fx varset (geo_em, wrfrst) is not checked. Programs reading wrfxtrm
(RCM_sfc_xtrm*) are checked against a wrfxtrm file when there is one.

Usage:
  tools/check_wrfout.py [-e <experiment>] [-s | -b <varsets file>] [-w <wrfout>]... [-x <wrfxtrm>]
                        [-o <output name>] [-n]
    -e  experiment (default: $EXPERIMENT or $CMOR_EXPERIMENT); its OUTPUT_WRF folders give
        the first wrfout / wrfxtrm file of each grid when -w / -x are not given
    -s  start from config/varsets_single.sh (default config/varsets_chain.sh)
    -b  start from config/<varsets file>
    -w  wrfout file(s) to check (instead of the first one of each grid)
    -x  wrfxtrm file to check (instead of the first one of each grid)
    -o  name of the new file in config/ (default <varsets file>_oldwrfout.sh)
    -v  check only these varsets (comma-separated; run.sh passes the varsets it was given)
    -n  report only, write nothing
Needs ncdump (netCDF) and bash. Exit code: 0 (all fields there, or the new file written),
1 (error).
"""
import argparse, datetime, glob, os, re, subprocess, sys

ROOT = os.path.dirname(os.path.dirname(os.path.abspath(__file__)))
CONFIG, SRC, HDR = (os.path.join(ROOT, d) for d in ('config', 'f90_src', 'header'))
FALLBACK = os.path.join(ROOT, 'tools', 'wrfout_fallback.txt')
SKIP_VARSETS = {'fx'}


def die(msg):
    print(f'check_wrfout: {msg}', file=sys.stderr)
    sys.exit(1)


def bash(script):
    r = subprocess.run(['bash', '-c', script], capture_output=True, text=True)
    if r.returncode:
        die(f'bash failed: {r.stderr.strip()}')
    return r.stdout


def load_varsets(path):
    """VARSETS, ORDER, NEXT, ADVANCE_YEAR of a varsets file (sourced by bash)."""
    out = bash(f'''source "{path}" >/dev/null 2>&1
for k in "${{!VARSETS[@]}}"; do printf 'V\\t%s\\t%s\\n' "$k" "${{VARSETS[$k]}}"; done
for k in "${{!NEXT[@]}}"; do printf 'N\\t%s\\t%s\\n' "$k" "${{NEXT[$k]}}"; done
for k in "${{!ADVANCE_YEAR[@]}}"; do printf 'A\\t%s\\t%s\\n' "$k" "${{ADVANCE_YEAR[$k]}}"; done
printf 'O\\t%s\\n' "${{ORDER[*]}}"''')
    vs, nxt, adv, order = {}, {}, {}, []
    for line in out.splitlines():
        f = line.split('\t')
        if f[0] == 'V': vs[f[1]] = f[2]
        elif f[0] == 'N': nxt[f[1]] = f[2]
        elif f[0] == 'A': adv[f[1]] = f[2]
        elif f[0] == 'O': order = f[1].split()
    return vs, nxt, adv, order


def experiment_files(exp):
    """First wrfout and wrfxtrm file of each grid of the experiment (OUTPUT_WRF, dom of the ini)."""
    sh = os.path.join(ROOT, 'experiments', exp, f'{exp}.sh')
    if not os.path.isfile(sh):
        die(f'no {sh}')
    out = bash(f'''SCRATCH="${{SCRATCH:-/tmp}}"; mkdir() {{ :; }}; source "{sh}" >/dev/null 2>&1
for g in "${{!OUTPUT_WRF[@]}}"; do printf '%s\\t%s\\t%s\\n' "$g" "${{DOMAIN_ID[$g]}}" "${{OUTPUT_WRF[$g]}}"; done''')
    files = []
    for line in out.splitlines():
        g, dom_id, d = line.split('\t')
        ini = os.path.join(ROOT, 'experiments', exp, f'{exp}_{dom_id}_{g}.ini')
        m = re.search(r"^\s*dom\s*=\s*'(\d+)'", open(ini).read(), re.M) if os.path.isfile(ini) else None
        dom = m.group(1) if m else g[-1]
        wo = sorted(glob.glob(os.path.join(d, f'wrfout_d0{dom}_*')))
        wx = sorted(glob.glob(os.path.join(d, f'wrfxtrm_d0{dom}_*')))
        if not wo:
            print(f'grid {g}: no wrfout_d0{dom}_* in {d}')
        files.append((g, wo[0] if wo else None, wx[0] if wx else None))
    return files


def nc_vars(path):
    r = subprocess.run(['ncdump', '-h', path], capture_output=True, text=True)
    if r.returncode:
        die(f'ncdump -h {path}: {r.stderr.strip()}')
    body = r.stdout.split('variables:', 1)[-1].split('// global attributes', 1)[0]
    return set(re.findall(r'^\s*(?:byte|char|short|int|int64|float|real|double|ubyte|ushort|uint|uint64|string)\s+(\w+)\s*\(',
                          body, re.M))


def header(var, folder=''):
    for p in ([os.path.join(HDR, folder, f'header_{var}')] if folder else []) + [os.path.join(HDR, f'header_{var}')]:
        if os.path.isfile(p):
            m = re.search(r"^\s*wrfvar\s*=\s*'([^']*)'", open(p).read(), re.M)
            return p, (m.group(1).strip() if m else '')
    return None, ''


def program(prog, folder=''):
    for p in ([os.path.join(SRC, folder, f'{prog}.f90')] if folder else []) + [os.path.join(SRC, f'{prog}.f90')]:
        if os.path.isfile(p):
            return p
    return None


def fields_read(prog_path, wrfvar):
    """Fields the program needs: the header's wrfvar (and I_<wrfvar>), required literals."""
    lines = open(prog_path).read().splitlines()
    code = [l.split('!')[0] for l in lines]
    text = '\n'.join(code)
    need = set()
    # wrfvar reassigned from a list of names (RCM_sfc_evspsblpot: fname = trim(rad_Jm(ir)),
    # wrfvar = trim(fname)): the fields are the names of the list, not the header's wrfvar
    m = re.search(r"\bfname\s*=\s*trim\s*\(\s*(\w+)\s*\(\s*\w+\s*\)\s*\)", text, re.I)
    names = []
    if m and re.search(r"\bwrfvar\s*=\s*trim\s*\(\s*fname\s*\)", text, re.I):
        arr = m.group(1)
        for src in (text, open(os.path.join(SRC, 'datvar_s.f90')).read()):
            d = re.search(r"\b" + arr + r"\s*=\s*[\[(]/?(.*?)/?[\])]", src, re.I | re.S)
            if d:
                names = [x.strip() for x in re.findall(r"'([^']*)'", d.group(1))]
                break
    i_pattern = re.search(r"'I_'\s*//\s*trim\s*\(\s*wrfvar\s*\)", text, re.I)
    if names:
        need |= set(names)
        if i_pattern:
            need |= {'I_' + n for n in names}
    elif wrfvar:
        need.add(wrfvar)
        if i_pattern:
            need.add('I_' + wrfvar)
    for i, c in enumerate(code):
        for m in re.finditer(r"nf90_inq_varid\s*\(\s*\w+\s*,\s*'([A-Za-z0-9_]+)'", c, re.I):
            if re.search(r'ncerror', ' '.join(code[i:i + 3]), re.I):
                need.add(m.group(1))
    return need


def uses_landuse_field(prog_path):
    code = '\n'.join(l.split('!')[0] for l in open(prog_path).read().splitlines())
    return re.search(r'call\s+landuse_field', code, re.I) is not None


def load_fallback():
    fb = {}
    for line in open(FALLBACK):
        line = line.strip()
        if not line or line.startswith('#'):
            continue
        f, v, a = (x.strip() for x in line.split('|'))
        fb[(f, v)] = a
    return fb


def main():
    ap = argparse.ArgumentParser(add_help=False)
    ap.add_argument('-e'); ap.add_argument('-s', action='store_true'); ap.add_argument('-b')
    ap.add_argument('-w', action='append', default=[]); ap.add_argument('-x')
    ap.add_argument('-o'); ap.add_argument('-n', action='store_true'); ap.add_argument('-v')
    ap.add_argument('-h', '--help', action='store_true')
    a = ap.parse_args()
    if a.help:
        print(__doc__); return
    base = a.b or ('varsets_single.sh' if a.s else 'varsets_chain.sh')
    base_path = os.path.join(CONFIG, base)
    if not os.path.isfile(base_path):
        die(f'no {base_path}')
    exp = a.e or os.environ.get('EXPERIMENT') or os.environ.get('CMOR_EXPERIMENT')

    # the files to check
    if a.w:
        checks = [('-w', w, a.x) for w in a.w]
    elif exp:
        checks = experiment_files(exp)
        if a.x:
            checks = [(g, w, a.x) for g, w, _ in checks]
    else:
        die('give -e <experiment> or -w <wrfout file>')
    wo_have, wx_have, wx_checked = None, None, False
    for g, w, x in checks:
        if not w:
            continue
        v = nc_vars(w); wo_have = v if wo_have is None else wo_have & v
        print(f'wrfout  ({g}): {w}')
        if x:
            v = nc_vars(x); wx_have = v if wx_have is None else wx_have & v; wx_checked = True
            print(f'wrfxtrm ({g}): {x}')
    if wo_have is None:
        die('no wrfout file to check')
    if not wx_checked:
        print('no wrfxtrm file: the wrfxtrm programs (RCM_sfc_xtrm) are not checked')

    vs, nxt, adv, order = load_varsets(base_path)
    fb = load_fallback()
    new_vs, missing_all, left_out, moved, optional = {}, set(), [], [], []
    only = set(a.v.split(',')) if a.v else None
    lu_note = set()
    for name in vs:
        if name in SKIP_VARSETS or (only is not None and name not in only):
            continue
        groups, changed = [], False
        extra = {}                                       # folder/pattern -> [vars]
        for grp in vs[name].split(';'):
            pat, vlist = grp.split(':', 1)
            folder, ppat = (pat.rsplit('/', 1) if '/' in pat else ('', pat))
            keep = []
            for var in vlist.split(','):
                prog = ppat.replace('VAR', var)
                is_x = 'xtrm' in prog
                have = wx_have if is_x else wo_have
                if is_x and not wx_checked:
                    keep.append(var); continue

                def missing_for(fold):
                    pp = program(prog, fold); _, wv = header(var, fold)
                    if pp is None:
                        return None
                    lu = {'LANDUSEF', 'LU_INDEX'} if uses_landuse_field(pp) else set()
                    return {f for f in fields_read(pp, wv) if f not in have and f not in lu
                            and fb.get((f, var)) != 'optional'}
                miss = missing_for(folder)
                pp0 = program(prog, folder)
                if pp0 and uses_landuse_field(pp0):
                    lu_note |= {f for f in ('LANDUSEF', 'LU_INDEX') if f not in have}
                for (f, v), act in fb.items():
                    if v == var and act == 'optional' and f not in have:
                        optional.append(f'{var} (no {f}: read only when there)')
                if not miss:
                    keep.append(var); continue
                missing_all |= miss
                acts = {fb.get((f, var)) for f in miss}
                if len(acts) == 1 and None not in acts:
                    fold = acts.pop()
                    m2 = missing_for(fold)
                    if m2 is not None and not m2:
                        extra.setdefault(f'{fold}/{ppat}', []).append(var)
                        moved.append(f'{name}: {var} ({", ".join(sorted(miss))} missing) -> {fold}/{ppat}')
                        changed = True
                        continue
                left_out.append(f'{name}: {var} (needs {", ".join(sorted(miss))})')
                changed = True
            if keep:
                groups.append(f'{pat}:{",".join(keep)}')
        for p, vl in extra.items():
            groups.append(f'{p}:{",".join(vl)}')
        if changed:
            new_vs[name] = ';'.join(groups)

    if lu_note:
        optional.append(f'land-use programs: no {", ".join(sorted(lu_note))} in wrfout: read from the '
                        'geo_em file (no land-use change during the run)')
    print()
    if not missing_all:
        print('Every field the varsets read is in the files: use', base, 'as it is.')
        for o in optional:
            print('  note:', o)
        return
    print('Missing fields:', ' '.join(sorted(missing_all)))
    for m in moved:
        print('  fallback   ', m)
    for l in left_out:
        print('  left out   ', l)
    for o in optional:
        print('  note       ', o)

    # emptied varsets: out of ORDER and of their streams
    empty = [k for k, v in new_vs.items() if not v]
    tail = []
    for k in empty:
        tail.append(f"unset 'VARSETS[{k}]'")
        nk, ak = nxt.get(k, ''), adv.get(k, '0')
        for p in [p for p, q in nxt.items() if q == k and p != k]:
            q = nk if nk and nk != k else ''
            if q and q not in empty:
                nxt[p] = q
                tail.append(f'NEXT[{p}]="{q}"')
                if ak == '1' or q == p:
                    adv[p] = '1'; tail.append(f'ADVANCE_YEAR[{p}]=1')
            else:
                nxt.pop(p, None); tail.append(f"unset 'NEXT[{p}]'")
        nxt.pop(k, None); tail.append(f"unset 'NEXT[{k}]'")
        tail += [f"unset '{arr}[{k}]'" for arr in ('ADVANCE_YEAR', 'TIME', 'CP_TIME', 'MEM', 'CPUS', 'CP_EXTRA')]
        if k in order:
            print(f'  varset {k} is empty: out of ORDER and of its stream')
        else:
            print(f'  varset {k} is empty: out of its stream')
    if any(k in order for k in empty):
        order = [k for k in order if k not in empty]
        tail.append(f'ORDER=({" ".join(order)})')

    out_name = a.o or base.replace('.sh', '_oldwrfout.sh')
    out_path = os.path.join(CONFIG, out_name)
    if a.n:
        print(f'\n-n: {out_name} not written.'); return
    now = datetime.datetime.now().strftime('%Y-%m-%d %H:%M')
    files = ', '.join(w for _, w, _ in checks if w)
    block = ['', '#' + '-' * 79,
             f'#--- Written by tools/check_wrfout.py on {now} from config/{base}, for wrfout without',
             f'#    {" ".join(sorted(missing_all))} (checked: {files}).',
             '#    Use: ./run.sh -V ' + out_name + ' <experiment> <years>. Regenerate it after a change',
             f'#    in config/{base} (this block replaces the varsets below).']
    block += [f'#    fallback: {m}' for m in moved] + [f'#    left out: {l}' for l in left_out]
    block += [f'VARSETS[{k}]="{v}"' for k, v in sorted(new_vs.items()) if v] + tail
    open(out_path, 'w').write(open(base_path).read().rstrip('\n') + '\n' + '\n'.join(block) + '\n')
    print(f'\nWrote config/{out_name}. Use:  ./run.sh -V {out_name} <experiment> <years>')
    r = subprocess.run(['bash', os.path.join(ROOT, 'tools', 'lint_varsets.sh'), out_name],
                       capture_output=True, text=True)
    errs = [l for l in (r.stdout + r.stderr).splitlines() if l.startswith('ERROR')]
    print('lint_varsets.sh:', 'no errors' if not errs else '\n  '.join([''] + errs))
    if errs:
        sys.exit(1)


if __name__ == '__main__':
    main()
