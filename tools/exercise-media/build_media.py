#!/usr/bin/env python3
"""Build or check the offline exercise media bundle (data/exercise-media/).

Standard library only (plus macOS `sips` for resizing). Run from anywhere:

    python3 -I tools/exercise-media/build_media.py build   # rebuild from mapping.json
    python3 -I tools/exercise-media/build_media.py check   # validate the bundle

`build` downloads the two source datasets (and only the drawings it needs) into a
cache folder outside the repo (default: $TMPDIR/gymlog-exercise-media-cache, or
--cache DIR), then rewrites data/exercise-media/exercises.json and images/.
Downloaded files are treated as data only: nothing from them is executed.

mapping.json is hand-edited. One entry per app exercise name. Picture tiers, first match wins:
    1 "drawing":   everkinetic id: its two drawings show exactly this exercise
    2 "wger":      "<image id>[,<image id>]": wger.de pictures of exactly this exercise (CC BY-SA / CC0 only,
                   not AI-generated; checked at build time; author + licence go into CREDITS.md)
    3 "similar":   "everkinetic:<id>" or "wger:<ids>" of the same movement pattern, with "similarTo": "<label>";
                   the app captions it "Similar: <label>" so it never passes as exact
    4 none:        the app draws a muscle diagram from the primary/secondary muscles
Other keys:
    "text":     "everkinetic:<id>" or "fedb:<id>" for steps, or null
    "muscles":  optional "everkinetic:<id>" / "fedb:<id>" override for muscle lists
    "primaryMuscles" / "secondaryMuscles": optional hand-set muscle lists (win over the source's)
    "note":     free text, ignored

authored.json (same folder) holds hand-written steps/tips/muscles; an entry there replaces the mapped text and
muscles (textSource "authored").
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
AUTHORED = os.path.join(HERE, 'authored.json')
OUT_DIR = os.path.join(REPO, 'data', 'exercise-media')
OUT_JSON = os.path.join(OUT_DIR, 'exercises.json')
IMG_DIR = os.path.join(OUT_DIR, 'images')
LIBRARY = os.path.join(REPO, 'Packages', 'GymCore', 'Sources', 'GymCore', 'ExerciseLibrary.swift')

EK_BASE = 'https://raw.githubusercontent.com/everkinetic/data/main/dist/'
FEDB_JSON = 'https://raw.githubusercontent.com/yuhonas/free-exercise-db/main/dist/exercises.json'
WGER_IMAGE_API = 'https://wger.de/api/v2/exerciseimage/{}/?format=json'
# wger licence ids allowed in the bundle (others, e.g. CC BY 4.0 or ODbL, are refused).
WGER_LICENCES = {1: ('CC BY-SA 3.0', 'https://creativecommons.org/licenses/by-sa/3.0/'),
                 2: ('CC BY-SA 4.0', 'https://creativecommons.org/licenses/by-sa/4.0/'),
                 3: ('CC0 1.0', 'https://creativecommons.org/publicdomain/zero/1.0/')}
CREDITS = os.path.join(OUT_DIR, 'CREDITS.md')
CREDITS_START, CREDITS_END = '<!-- wger-credits:start -->', '<!-- wger-credits:end -->'
MIN_STEPS = 3
# Every muscle name exercises.json may use. Keep in sync with MuscleRegions.table in GymCore (a unit test there
# checks that every name used in exercises.json maps to a diagram region).
MUSCLES = {'chest', 'shoulders', 'triceps', 'biceps', 'forearms', 'lats', 'middle back', 'traps', 'lower back',
           'abdominals', 'glutes', 'abductors', 'adductors', 'quadriceps', 'hamstrings', 'calves', 'neck'}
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
    authored = {k: v for k, v in json.load(open(AUTHORED, encoding='utf-8')).items() if not k.startswith('_')}
    names = library_names()
    unknown = [n for n in authored if n not in names]
    if unknown:
        sys.exit('authored.json names not in ExerciseLibrary.swift: ' + ', '.join(unknown))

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

    wger_meta = {}

    def wger_image(image_id):
        """(downloaded file, metadata) for one wger image; refuses disallowed licences and AI-generated images."""
        if image_id not in wger_meta:
            meta_path = fetch(WGER_IMAGE_API.format(image_id), os.path.join(cache, 'wger', f'image-{image_id}.json'))
            meta = json.load(open(meta_path, encoding='utf-8'))
            if meta.get('license') not in WGER_LICENCES:
                sys.exit(f'wger image {image_id}: licence {meta.get("license")} is not CC BY-SA or CC0')
            if meta.get('is_ai_generated'):
                sys.exit(f'wger image {image_id} is flagged AI-generated')
            url = meta['image']
            if not url.startswith('https://wger.de/media/'):
                sys.exit(f'wger image {image_id}: unexpected URL {url}')
            ext = os.path.splitext(url)[1].lower() or '.img'
            wger_meta[image_id] = (fetch(url, os.path.join(cache, 'wger', f'image-{image_id}{ext}')), meta)
        return wger_meta[image_id]

    def picture_files(ref):
        """Source files for "everkinetic:<id>" (relaxed, tension) or "wger:<id>[,<id>]"."""
        src, _, ident = ref.partition(':')
        if src == 'everkinetic':
            _, e = resolve(ref)
            pngs = e.get('png') or []
            start = [p for p in pngs if p.endswith('-relaxation.png')]
            end = [p for p in pngs if p.endswith('-tension.png')]
            if not (start and end):
                sys.exit(f'everkinetic {ident} has no relaxation/tension drawings')
            return [fetch(EK_BASE + rel, os.path.join(cache, 'everkinetic', rel)) for rel in (start[0], end[0])]
        if src == 'wger':
            ids = [int(x) for x in ident.split(',') if x.strip()]
            if not 1 <= len(ids) <= 2:
                sys.exit(f'{ref}: give one or two wger image ids')
            return [wger_image(i)[0] for i in ids]
        sys.exit(f'unknown picture reference: {ref}')

    used_wger = {}  # image id -> exercise names
    pending = []  # entries with a picture, filled after the loop
    staging = tempfile.mkdtemp(prefix='exercise-media-')
    entries = []
    for name in names:
        m = mapping[name]
        entry = {'name': name, 'steps': [], 'tips': [], 'primaryMuscles': [], 'secondaryMuscles': [],
                 'images': [], 'pictureTier': 4, 'drawingSource': None, 'imageNote': None, 'textSource': m.get('text')}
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
        if m.get('primaryMuscles'):
            entry['primaryMuscles'] = uniq(m['primaryMuscles'])
            entry['secondaryMuscles'] = uniq(m.get('secondaryMuscles') or [], exclude=entry['primaryMuscles'])
        if name in authored:
            a = authored[name]
            entry['steps'], entry['tips'] = list(a['steps']), list(a.get('tips') or [])
            entry['primaryMuscles'] = uniq(a['primaryMuscles'])
            entry['secondaryMuscles'] = uniq(a.get('secondaryMuscles') or [], exclude=entry['primaryMuscles'])
            entry['textSource'] = 'authored'
        picture = None
        if m.get('drawing'):
            picture = (1, 'everkinetic:' + m['drawing'], None)
        elif m.get('wger'):
            picture = (2, 'wger:' + m['wger'], None)
        elif m.get('similar'):
            if not m.get('similarTo'):
                sys.exit(f'{name}: "similar" needs a "similarTo" label')
            picture = (3, m['similar'], 'Similar: ' + m['similarTo'])
        if picture:
            entry['pictureTier'], entry['drawingSource'], entry['imageNote'] = picture
            pending.append(entry)
        if not entry['tips']:
            del entry['tips']
        entries.append(entry)

    # A source picture used by several exercises is stored once, named after its best user (exact before similar).
    written = {}  # source file -> output file name
    for entry in sorted(pending, key=lambda e: (e['pictureTier'], e['name'])):
        ref = entry['drawingSource']
        for idx, src_file in enumerate(picture_files(ref)):
            if src_file not in written:
                written[src_file] = f'{slug(entry["name"])}-{idx}.png'
                resize_png(src_file, os.path.join(staging, written[src_file]), args.max_edge)
            entry['images'].append(written[src_file])
        if ref.startswith('wger:'):
            for i in ref[5:].split(','):
                used_wger.setdefault(int(i), []).append(entry['name'])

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
    write_wger_credits(used_wger, {i: meta for i, (_, meta) in wger_meta.items()})
    size = sum(os.path.getsize(os.path.join(IMG_DIR, f)) for f in os.listdir(IMG_DIR))
    print(f'built {len(entries)} entries; images {size / 1e6:.1f} MB')
    return check(args)


def write_wger_credits(used, metas):
    lines = [CREDITS_START, '']
    for image_id in sorted(used):
        meta = metas[image_id]
        licence, licence_url = WGER_LICENCES[meta['license']]
        author = (meta.get('license_author') or '').strip() or 'not named on wger.de'
        page = f'https://wger.de/en/exercise/{meta["exercise"]}/view/'
        lines.append(f'- Image {image_id} ({meta["image"].rsplit("/", 1)[-1]}), used for: {", ".join(used[image_id])}. '
                     f'Author: {author}. Licence: {licence} ({licence_url}). Source: {page}')
    lines += ['', CREDITS_END]
    text = open(CREDITS, encoding='utf-8').read()
    start, end = text.find(CREDITS_START), text.find(CREDITS_END)
    if start < 0 or end < 0:
        sys.exit(f'{CREDITS} is missing the {CREDITS_START} / {CREDITS_END} markers')
    with open(CREDITS, 'w', encoding='utf-8') as f:
        f.write(text[:start] + '\n'.join(lines) + text[end + len(CREDITS_END):])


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
        if len(imgs) > 2:
            errors.append(f'{n}: images must list at most 2 files, has {len(imgs)}')
        for img in imgs:
            if not os.path.isfile(os.path.join(IMG_DIR, img)):
                errors.append(f'{n}: missing image {img}')
        if bool(imgs) != bool(e.get('drawingSource')):
            errors.append(f'{n}: images and drawingSource disagree')
        if bool(e.get('steps')) != bool(e.get('textSource')):
            errors.append(f'{n}: steps and textSource disagree')
        if len(e.get('steps', [])) < MIN_STEPS:
            errors.append(f'{n}: needs at least {MIN_STEPS} steps, has {len(e.get("steps", []))}')
        if not e.get('primaryMuscles'):
            errors.append(f'{n}: no primary muscle')
        for muscle in e.get('primaryMuscles', []) + e.get('secondaryMuscles', []):
            if muscle not in MUSCLES:
                errors.append(f'{n}: muscle {muscle!r} is not in the vocabulary (no diagram region)')
        tier = e.get('pictureTier')
        if tier not in (1, 2, 3, 4):
            errors.append(f'{n}: pictureTier must be 1-4, is {tier!r}')
        elif (tier == 4) == bool(imgs):
            errors.append(f'{n}: pictureTier {tier} disagrees with {len(imgs)} image(s)')
        elif tier == 4 and not any(mu in MUSCLES for mu in e.get('primaryMuscles', [])):
            errors.append(f'{n}: no picture and no mapped primary muscle for the diagram')
        if (tier == 3) != bool(e.get('imageNote')) or (e.get('imageNote') and not e['imageNote'].startswith('Similar: ')):
            errors.append(f'{n}: a similar picture (tier 3) needs imageNote "Similar: ...", and only it')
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
    tiers = [sum(1 for e in entries if e['pictureTier'] == t) for t in (1, 2, 3, 4)]
    authored = sum(1 for e in entries if e.get('textSource') == 'authored')
    print(f'OK: {len(entries)} entries match {len(names)} library exercises; pictures: {tiers[0]} exact drawing, '
          f'{tiers[1]} exact wger, {tiers[2]} similar, {tiers[3]} muscle diagram only; all have >= {MIN_STEPS} steps '
          f'({authored} authored) and a primary muscle; all {len(referenced)} images present')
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
