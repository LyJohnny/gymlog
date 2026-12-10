#!/usr/bin/env python3
"""Build or check the offline exercise media bundle (data/exercise-media/).

Standard library only (plus macOS `sips` for resizing). Run from anywhere:

    python3 -I tools/exercise-media/build_media.py build   # rebuild from mapping.json
    python3 -I tools/exercise-media/build_media.py check   # validate the bundle

`build` downloads the two source datasets (and only the drawings it needs) into a
cache folder outside the repo (default: $TMPDIR/gymlog-exercise-media-cache, or
--cache DIR), then rewrites data/exercise-media/exercises.json and images/.
Downloaded files are treated as data only: nothing from them is executed.

mapping.json is hand-edited. One entry per app exercise name:
    "drawing":  everkinetic id for the two pictures, or null
    "text":     "everkinetic:<id>" or "fedb:<id>" for steps, or null
    "muscles":  optional "everkinetic:<id>" / "fedb:<id>" override for muscle lists
    "note":     free text, ignored
"""
import argparse
import html
import json
import os
import re
import shutil
import subprocess
import sys
import tempfile
import urllib.request

HERE = os.path.dirname(os.path.abspath(__file__))
REPO = os.path.abspath(os.path.join(HERE, '..', '..'))
MAPPING = os.path.join(HERE, 'mapping.json')
OUT_DIR = os.path.join(REPO, 'data', 'exercise-media')
OUT_JSON = os.path.join(OUT_DIR, 'exercises.json')
IMG_DIR = os.path.join(OUT_DIR, 'images')
LIBRARY = os.path.join(REPO, 'Packages', 'GymCore', 'Sources', 'GymCore', 'ExerciseLibrary.swift')

EK_BASE = 'https://raw.githubusercontent.com/everkinetic/data/main/dist/'
FEDB_JSON = 'https://raw.githubusercontent.com/yuhonas/free-exercise-db/main/dist/exercises.json'
MAX_EDGE = 600

# everkinetic uses anatomical names; free-exercise-db uses plain ones. Normalise to plain.
EK_MUSCLES = {
    'pectoralis major': 'chest', 'deltoid': 'shoulders', 'deltoideus (clavicula)': 'shoulders',
    'should': 'shoulders', 'triceps brachii': 'triceps', 'biceps brachii': 'biceps', 'bicpes': 'biceps',
    'latissimus dorsi': 'lats', 'trapezius': 'traps', 'quadriceps': 'quadriceps',
    'ischiocrural muscles': 'hamstrings', 'gastrocnemius': 'calves', 'soleus': 'calves',
    'glutaeus maximus': 'glutes', 'erector spinae': 'lower back', 'abdominals': 'abdominals',
    'core': 'abdominals', 'obliques': 'abdominals', 'forearm': 'forearms', 'forerm': 'forearms',
    'hip abductors': 'abductors', 'upper back': 'middle back', 'back': 'lower back',
}


# ---------------------------------------------------------------- helpers

def library_names():
    src = open(LIBRARY, encoding='utf-8').read()
    m = re.search(r'table\s*=\s*"""\n(.*?)\n\s*"""', src, re.S)
    if not m:
        sys.exit('could not find the exercise table in ExerciseLibrary.swift')
    return [line.split('|')[0].strip() for line in m.group(1).split('\n') if line.strip()]


def slug(name):
    return re.sub(r'[^a-z0-9]+', '-', name.lower()).strip('-')


def fetch(url, dest):
    if os.path.exists(dest) and os.path.getsize(dest) > 0:
        return dest
    os.makedirs(os.path.dirname(dest), exist_ok=True)
    req = urllib.request.Request(url, headers={'User-Agent': 'exercise-media-builder'})
    with urllib.request.urlopen(req, timeout=60) as r, open(dest + '.part', 'wb') as f:
        shutil.copyfileobj(r, f)
    os.replace(dest + '.part', dest)
    return dest


def uniq(items, exclude=()):
    out = []
    for x in items:
        if x and x not in out and x not in exclude:
            out.append(x)
    return out


SENT_SPLIT = re.compile(r'(?<=[.!?])\s+(?=[A-Z])')
INTRO = re.compile(r'\b(this|the) (exercise|version)\b|\bis a (good|great|basic) exercise\b|^(this is|these are|there (is|are)|here is|'
                   r'a great|an? [\w ]+ (uses|is an?)\b|the movements?\b|along with|an exercise)', re.I)


def clean_text(s):
    s = html.unescape(re.sub(r'<[^>]+>', ' ', s or ''))
    s = s.replace(' ', ' ').replace('’', "'").replace('“', '"').replace('”', '"')
    s = re.sub(r'\s+', ' ', s).strip()
    s = re.sub(r'^(step\s*)?\d+\s*[.):-]\s*', '', s, flags=re.I)
    s = re.sub(r'^name:\s*', '', s, flags=re.I)
    s = re.sub(r'\s+([.,;:])', r'\1', s)
    return s


def finish(sentence):
    sentence = sentence.strip()
    if sentence and sentence[-1] not in '.!?':
        sentence += '.'
    return sentence[:1].upper() + sentence[1:]


def clean_steps(raw_steps, raw_tips=(), primer='', drop_intro=False):
    """Returns (steps, tips) as plain sentences, no numbering, no HTML.

    drop_intro: everkinetic often opens step 1 with a description ("This exercise ..."); drop it."""
    primer_n = re.sub(r'\W+', ' ', clean_text(primer)).strip().lower()
    steps, tips = [], [clean_text(t) for t in raw_tips]
    in_tips = False  # after a bare "Tip:" line, the remaining lines are tips
    for i, raw in enumerate(raw_steps):
        s = clean_text(raw)
        if not s:
            continue
        if re.fullmatch(r'(tips?|notes?)\s*[:.]?', s, re.I):
            in_tips = True
            continue
        if in_tips:
            tips.append(s)
            continue
        sentences = SENT_SPLIT.split(s)
        kept = []
        for sent in sentences:
            sn = re.sub(r'\W+', ' ', sent).strip().lower()
            if re.match(r'^(tip|note)\s*:', sent, re.I):
                tips.append(re.sub(r'^(tip|note)\s*:\s*', '', sent, flags=re.I))
                continue
            if (drop_intro and i == 0 and 'starting position' not in sn and not sn.startswith('for this exercise')
                    and (INTRO.search(sent) or (primer_n and sn and sn in primer_n))):
                continue
            kept.append(sent)
        if not kept:
            continue
        joined = ' '.join(kept)
        if len(joined) > 200 and len(kept) > 1:
            steps.extend(kept)
        else:
            steps.append(joined)
    steps = [finish(x) for x in steps if re.search(r'[A-Za-z]', x)]
    tips = uniq([finish(t) for t in tips if re.search(r'[A-Za-z]', t)])
    return steps, tips


def image_size(path):
    out = subprocess.run(['sips', '-g', 'pixelWidth', '-g', 'pixelHeight', path],
                         capture_output=True, text=True, check=True).stdout
    w = int(re.search(r'pixelWidth: (\d+)', out).group(1))
    h = int(re.search(r'pixelHeight: (\d+)', out).group(1))
    return w, h


def resize_png(src, dest, max_edge):
    w, h = image_size(src)
    cmd = ['sips', '-s', 'format', 'png']
    if max(w, h) > max_edge:
        cmd += ['-Z', str(max_edge)]
    subprocess.run(cmd + [src, '--out', dest], capture_output=True, check=True)


# ---------------------------------------------------------------- build

def build(args):
    cache = args.cache
    ek = json.load(open(fetch(EK_BASE + 'exercises.json', os.path.join(cache, 'everkinetic', 'exercises.json')), encoding='utf-8'))
    fd = json.load(open(fetch(FEDB_JSON, os.path.join(cache, 'fedb', 'exercises.json')), encoding='utf-8'))
    ek = {e['id']: e for e in ek}
    fd = {e['id']: e for e in fd}
    mapping = json.load(open(MAPPING, encoding='utf-8'))
    names = library_names()

    problems = [n for n in names if n not in mapping] + [f'not in library: {n}' for n in mapping if n not in names]
    if problems:
        sys.exit('mapping.json does not match ExerciseLibrary.swift:\n  ' + '\n  '.join(problems))

    def resolve(ref):
        src, _, ident = ref.partition(':')
        table = {'everkinetic': ek, 'fedb': fd}.get(src)
        if table is None or ident not in table:
            sys.exit(f'unknown source reference: {ref}')
        return src, table[ident]

    def muscles(ref):
        src, e = resolve(ref)
        if src == 'fedb':
            p, s = e.get('primaryMuscles') or [], e.get('secondaryMuscles') or []
        else:
            p = [EK_MUSCLES.get(m.strip().lower(), m.strip().lower()) for m in e.get('primary') or []]
            s = [EK_MUSCLES.get(m.strip().lower(), m.strip().lower()) for m in e.get('secondary') or []]
        p = uniq(p)
        return p, uniq(s, exclude=p)

    staging = tempfile.mkdtemp(prefix='exercise-media-')
    entries = []
    for name in names:
        m = mapping[name]
        entry = {'name': name, 'steps': [], 'tips': [], 'primaryMuscles': [], 'secondaryMuscles': [],
                 'images': [], 'drawingSource': m.get('drawing'), 'textSource': m.get('text')}
        if m.get('text'):
            src, e = resolve(m['text'])
            if src == 'fedb':
                entry['steps'], entry['tips'] = clean_steps(e.get('instructions') or [])
            else:
                entry['steps'], entry['tips'] = clean_steps(e.get('steps') or [], e.get('tips') or [], e.get('primer') or '', drop_intro=True)
            if not entry['steps']:
                sys.exit(f'{name}: {m["text"]} has no usable steps')
        muscle_ref = m.get('muscles') or m.get('text') or (f'everkinetic:{m["drawing"]}' if m.get('drawing') else None)
        if muscle_ref:
            entry['primaryMuscles'], entry['secondaryMuscles'] = muscles(muscle_ref)
        if m.get('drawing'):
            _, e = resolve('everkinetic:' + m['drawing'])
            pngs = e.get('png') or []
            start = [p for p in pngs if p.endswith('-relaxation.png')]
            end = [p for p in pngs if p.endswith('-tension.png')]
            if not (start and end):
                sys.exit(f'{name}: everkinetic {m["drawing"]} has no relaxation/tension drawings')
            for idx, rel in enumerate((start[0], end[0])):
                src_png = fetch(EK_BASE + rel, os.path.join(cache, 'everkinetic', rel))
                out_name = f'{slug(name)}-{idx}.png'
                resize_png(src_png, os.path.join(staging, out_name), args.max_edge)
                entry['images'].append(out_name)
        if not entry['tips']:
            del entry['tips']
        entries.append(entry)

    slugs = [slug(n) for n in names]
    if len(set(slugs)) != len(slugs):
        sys.exit('two exercise names produce the same image slug')

    os.makedirs(OUT_DIR, exist_ok=True)
    if os.path.isdir(IMG_DIR):
        shutil.rmtree(IMG_DIR)
    shutil.move(staging, IMG_DIR)
    os.chmod(IMG_DIR, 0o755)
    with open(OUT_JSON, 'w', encoding='utf-8') as f:
        json.dump(entries, f, indent=2, ensure_ascii=False)
        f.write('\n')
    with_draw = sum(1 for e in entries if e['images'])
    text_only = sum(1 for e in entries if not e['images'] and e['steps'])
    nothing = [e['name'] for e in entries if not e['images'] and not e['steps']]
    size = sum(os.path.getsize(os.path.join(IMG_DIR, f)) for f in os.listdir(IMG_DIR))
    print(f'built {len(entries)} entries: {with_draw} with drawings, {text_only} text only, {len(nothing)} nothing; '
          f'images {size / 1e6:.1f} MB')
    return check(args)


# ---------------------------------------------------------------- check

def check(args=None):
    errors = []
    names = library_names()
    try:
        entries = json.load(open(OUT_JSON, encoding='utf-8'))
    except (OSError, ValueError) as exc:
        print(f'FAIL: cannot read {OUT_JSON}: {exc}')
        return 1
    seen = {}
    for e in entries:
        n = e.get('name')
        if n in seen:
            errors.append(f'duplicate entry: {n}')
        seen[n] = e
        if n not in names:
            errors.append(f'name not in ExerciseLibrary.swift (exact match): {n!r}')
        imgs = e.get('images', [])
        if len(imgs) not in (0, 2):
            errors.append(f'{n}: images must list 0 or 2 files, has {len(imgs)}')
        for img in imgs:
            if not os.path.isfile(os.path.join(IMG_DIR, img)):
                errors.append(f'{n}: missing image {img}')
        if bool(imgs) != bool(e.get('drawingSource')):
            errors.append(f'{n}: images and drawingSource disagree')
        if bool(e.get('steps')) != bool(e.get('textSource')):
            errors.append(f'{n}: steps and textSource disagree')
        for key in ('steps', 'primaryMuscles', 'secondaryMuscles', 'images'):
            if not isinstance(e.get(key), list):
                errors.append(f'{n}: {key} must be a list')
        for s in e.get('steps', []) + e.get('tips', []):
            if re.search(r'<[^>]+>|^\s*\d+[.)]', s):
                errors.append(f'{n}: step has HTML or numbering: {s[:60]}')
    for n in names:
        if n not in seen:
            errors.append(f'app exercise has no entry: {n}')
    referenced = {i for e in entries for i in e.get('images', [])}
    if os.path.isdir(IMG_DIR):
        for f in os.listdir(IMG_DIR):
            if f not in referenced:
                errors.append(f'unreferenced image: {f}')
    if errors:
        print('FAIL: ' + f'{len(errors)} problem(s)')
        for err in errors:
            print('  ' + err)
        return 1
    with_draw = sum(1 for e in entries if e['images'])
    text_only = sum(1 for e in entries if not e['images'] and e['steps'])
    print(f'OK: {len(entries)} entries match {len(names)} library exercises; '
          f'{with_draw} with drawings, {text_only} text only, {len(entries) - with_draw - text_only} nothing; '
          f'all {len(referenced)} images present')
    return 0


def main():
    ap = argparse.ArgumentParser(description=__doc__, formatter_class=argparse.RawDescriptionHelpFormatter)
    ap.add_argument('mode', choices=['build', 'check'])
    ap.add_argument('--cache', default=os.path.join(tempfile.gettempdir(), 'gymlog-exercise-media-cache'))
    ap.add_argument('--max-edge', type=int, default=MAX_EDGE, help='long-edge pixel limit for drawings')
    args = ap.parse_args()
    sys.exit(build(args) if args.mode == 'build' else check(args))


if __name__ == '__main__':
    main()
