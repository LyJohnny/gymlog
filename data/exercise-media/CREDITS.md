# Exercise media credits

This folder is an offline bundle of exercise drawings and how-to steps for GymLog,
a personal app that is used only by its owner and is not distributed.

## Drawings and most how-to steps: everkinetic

- Source: everkinetic/data, https://github.com/everkinetic/data
- Licence: Creative Commons Attribution-ShareAlike 4.0 International (CC BY-SA 4.0),
  https://creativecommons.org/licenses/by-sa/4.0/
- Used: the line drawings in `images/` (from `dist/png/<id>-relaxation.png` and
  `<id>-tension.png`) and the steps, tips and muscle lists for entries whose
  `textSource` starts with `everkinetic:`.
- Changes: drawings were resized to at most 600 px on the long edge with macOS `sips`
  and renamed to `<exercise-slug>-0.png` (relaxed position) and `<exercise-slug>-1.png`
  (contracted position). Steps were cleaned (HTML and numbering removed, descriptive
  intro sentences dropped, long steps split into sentences) and muscle names were
  converted to plain names (for example "pectoralis major" to "chest").
- These adapted drawings and texts are shared under the same CC BY-SA 4.0 licence.

## Other how-to steps: free-exercise-db

- Source: yuhonas/free-exercise-db, https://github.com/yuhonas/free-exercise-db
- Licence: The Unlicense (public domain), https://unlicense.org/
- Used: the instructions and muscle lists only, for entries whose `textSource`
  starts with `fedb:` (and the muscle lists of Hip Abductor / Hip Adductor).
  No photos from free-exercise-db are included.

## Rebuilding

`python3 -I tools/exercise-media/build_media.py build` rebuilds this folder from
`tools/exercise-media/mapping.json`; `... check` validates it.
