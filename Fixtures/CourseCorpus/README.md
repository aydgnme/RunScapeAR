# Course corpus (climb-detection acceptance)

Real GPX files used to check the climb detector in `Packages/CourseCore`. Rules come from the engineering review (E10). They exist so the detector cannot "grade its own homework".

## Layout

```
Fixtures/CourseCorpus/
  tuning/    6 files: used to tune AnalysisThresholds
  heldout/   4 files: acceptance only, never used for tuning
```

Each course is two files with the same base name:

- `<name>.gpx`: the course file, unmodified. Only add files you are allowed to redistribute (your own recordings, OSM-derived routes, or organiser files with permission).
- `<name>.annotations.json`: your hand-marked sections, written **before** the detector is run on that file:

```json
{
  "course": "Lavaredo Trail 50K",
  "officialGainMetres": 2600,
  "annotatedBy": "builder",
  "annotatedOn": "2026-12-11",
  "criteria": "Sections I would prepare for specifically: long or very steep climbs and descents.",
  "sections": [
    { "kind": "climb",   "startKm": 18.2, "endKm": 21.0 },
    { "kind": "descent", "startKm": 21.0, "endKm": 24.5 }
  ]
}
```

## Mix (10 files)

Cover at least: short hilly runs (under 15 km), a long ultra (over 80 km), rolling terrain, a nearly flat course, and one elevation-less variant (the same file with every `<ele>` removed, named `<name>.noele.gpx`, for the terrain-fallback comparison in M4).

## Procedure

1. Commit the `.annotations.json` file in its own commit **before** running the detector on that course.
2. Write the metrics and pass thresholds below into this README (or adjust them) **before** tuning. Do not change them after seeing held-out results.
3. Tune `AnalysisThresholds` only on `tuning/`. Any change that alters results bumps `AnalysisThresholds.analysisVersion`.
4. Run the held-out evaluation once per candidate threshold set and record the results here.

## Metrics (fixed in advance)

- **Coverage:** for each annotated section, the share of its distance covered by a detected section of the same kind (climb ↔ climb, descent ↔ descent).
- **Pass:** in at least 8 of 10 files, every one of the builder's top-3 annotated sections has coverage ≥ 50 %.
- **False positives:** detected climbs/descents with no overlap with any annotated section, reported separately per file (they cannot raise coverage).
- **Flat course:** zero climbs detected.
- **Gain vs official D+:** `|app gain − official D+| / official D+` recorded per file; outliers above 15 % are explained, never calibrated away (D6).
- **Elevation-less variants:** reported as **blocked** (not passed) when terrain data does not cover the course.

## Results log

| Date | Threshold version | Split | Files passing | False positives | Notes |
|---|---|---|---|---|---|
| | | | | | |
