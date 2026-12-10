# MuscleMap (vendored subset)

Source: https://github.com/melihcolpan/MuscleMap, commit d53ddf4d480b65979f1008b203e6b6eda0e67e54 (2026-10-24).
Licence: MIT (see `LICENSE`, copied unchanged).

Only the male front/back body artwork and the SVG path parsing are used:
`MaleFrontPaths.swift`, `MaleBackPaths.swift`, `SVGPathCommand.swift`, `SVGPathParser.swift`, `PathBuilder.swift`
(unchanged) and `BodyPathData.swift` (trimmed, holds `BodySlug`). The drawing view is GymLog's own
(`App/Features/Exercises/MuscleDiagramView.swift`); muscle names map to regions in `GymCore/MuscleRegions.swift`.
