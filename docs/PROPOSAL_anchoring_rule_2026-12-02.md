# Survey anchoring in chain_deployments: what L4 now records, and proposed rule changes

2026-12-02. Status: the record is in place. The rule itself is unchanged; the changes in
section 3 wait for Holden.

## 1. What changed

`CODES/chain_deployments.m` now records how each deployment was joined, and
`build_L4_site.m` copies the record into L4. No existing number moved. Rebuilt into a
scratch folder, all six L4 files matched the 2026-11-19 files on all 63 existing fields.
The only differences are four new fields and `builtAt`.

- `L4.anchor`: one entry per deployment. It holds the method (`survey`, `interpolated`,
  `extrapolated`, `unanchored_first`, `none`, `sequential`), the offset, and the anchor
  survey (time, `Source` platform, `File`, elevation at X_shore, time to the nearest burst).
  It also lists every survey within 48 h of a valid burst, with the offset each would
  have given and their range.
- `L4.anchor_boundaries`: one entry per deployment change. It holds the gap, the altitude
  change across the change (36 h medians), the offset change and the joined bed step.
  It flags any altitude change over 50 mm, and says whether both sides were anchored to a
  survey (`step_measured`).
- `L4.anchor_measured`: per burst, true where the deployment's offset came from a survey.
- `L4.anchor_rule`: the rule and its thresholds, plus the survey file's path, size and sha256.

Checks:
- `CODES/test_chain_anchoring.m` runs a synthetic closure (15/15) and three break tests
  (3/3 fired).
- `test_chain_anchoring('../outputs/L4/L4_TP_7m.mat')` runs the 7 m regression (12/12)
  and its break test (fired).
- `CODES/check_L4_anchors_current.m` re-runs the selection on the live SM file. On
  2026-12-02 it found 19/19 anchors current. Its break test (`breakTest=true`) fired.

The new L4 files are in local `outputs/L4` only. They are not pushed. The 2026-11-19
files on reefbreak are the previous build (local and server sha256 matched 6/6 before the
copy).

## 2. What the record shows (all six L4)

Torrey 7 m is the case from Paper_2 Test 4a, now flagged in the product. The
`MOP586_7m_20241122 -> 20250114` boundary reads as follows:
- The left side is interpolated (no survey within 48 h). The right side is anchored to
  the 31 Jan 2025 Multibeam survey (z = -6.579 m).
- The 28 Jan Gps survey was also a candidate. It would have given an offset 103 mm
  different.
- Altitude changed by -349 mm (36 h medians), or 1,268 mm to 919 mm.
- The joined step is +237 mm from the medians and +254 mm from the endpoints.
  `step_measured` is false.

Other cases:
- Torrey 5 m: joined steps of +772 mm, -581 mm and +884 mm at three deployment changes.
  The first is anchored to a survey on both sides. The surveys in `MOP586_5m_20240214`
  imply offsets spanning 809 mm (Dec 2023 to Apr 2024), so the sensor and the surveys
  disagree by 0.8 m within one deployment. I have not looked into this. It is out of
  scope here and listed as a follow-up.
- Torrey 15 m: no deployment has a survey (the SM file has 12 surveys deep enough at
  X_shore = 709 m). `elevation_m` is NaN, but `bedlevel_mm` joins the three deployments
  with zero offset. That carries any sensor re-set straight into the record: +100 mm at
  the Nov 2024 to Mar 2025 change.
- Torrey 10 m: one interpolated deployment (`MOP586_10m_20240725`). Both of its
  boundaries move altitude by about 55 mm.
- Solana 7 m: the last deployment (`MOP654_7m_20260216`) is extrapolated from the two
  before it. Its record has no valid altitude in the boundary window.
- Which survey anchors a deployment is set by burst timing. SM `Datenum` is midnight and
  bursts are about 20 min apart, so every in-deployment survey has dt under 1 h. The
  first survey with the smallest dt wins. At Torrey 7 m that put the 31 Jan Multibeam
  (dt 0.2 h) ahead of the 28 Jan Gps (dt 0.5 h).
- An unanchored first deployment still counts as an anchor at offset 0 for interpolating
  the others (`matched = offsets_mm ~= 0 | d == 1`). No current site hits this in a way
  that moves numbers. At Torrey 15 m there are too few anchors to interpolate.

## Decisions (Holden, 2026-12-03)

Implemented 2026-12-03 together with decision 2 and the TP24 split (see NOTES.md, 2026-12-03 entry).
- 5 (frame): join across a service only where both sides are anchored to a survey
  (`step_measured`); break the joined record at every other deployment change. Within-deployment
  `bedlevel_mm` is kept everywhere.
- 1: settled by 5 (an interpolated side is never measured, so the record breaks there).
- 4: Torrey 15 m breaks at every service; no zero-offset or sequential join.
- 3: adopted. Interpolation anchors are deployments with `anchored` true, not `offset ~= 0 | d == 1`.
- 2: adopted 2026-12-03 after section 4: median of the in-deployment implied offsets, spread stamped,
  no platform preference, alarm above 150 mm.
- TP24 split (section 4 proposal): adopted 2026-12-03.

## 3. Proposed changes to the rule (as proposed 2026-12-02; see Decisions above)

Each would change `elevation_m` and `bedlevel_mm`, so each needs a rebuild and the Paper 2
numbers that use L4 elevations would move.

1. **Do not interpolate an offset across a flagged height step.** When a deployment has
   no survey and either boundary moves altitude by more than 50 mm, the interpolated
   offset is a guess about a re-set sensor. Options: leave its `elevation_m` NaN; or keep
   its within-deployment `bedlevel_mm` and break the joined record there (NaN step).
   Torrey 7 m Nov 2024 is the case. Torrey 10 m Jul 2024 is marginal.
2. **Choose the anchor survey on purpose, not by tie.** Options: the median of the implied
   offsets over all in-deployment candidates of one platform; prefer jetski (`Gps`) over
   `Multibeam`, given the ±0.10 m jetski minus multibeam differences three days apart in
   Test 4a; or the candidate nearest the deployment's start (closest to the boundary that
   matters for the join). Report `candidate_offset_range_mm` beside whichever is chosen.
   A range over about 100 mm says the sensor moved within the deployment or a survey is
   off. Torrey 5 m Feb 2024 (809 mm) needs a look before any choice.
3. **Fix the deployment-1 rule.** Use `anchored` (survey found) instead of
   `offsets_mm ~= 0 | d == 1` when picking interpolation anchors. This changes no current
   number, as far as the six files show.
4. **Torrey 15 m.** Either NaN the joined `bedlevel_mm` across deployment changes, or join
   by a sequential rule that the product says it uses. Today it is a zero-offset raw join
   that the product does not mention.
5. **Outside the current frame.** Stop joining across services at all. Treat each
   deployment as its own record of within-deployment change, and take change across a
   service from same-platform survey differences only. This gives up the continuous
   multi-year elevation series. Test 4a suggests the joined series is least reliable
   where it matters most, across winter services.

The datum-corrected survey splice (Paper 2) is not used here. The anchor reads canonical
`/Volumes/group/MOPS/M<mop>SM.mat` `Z1Dmean`. Whether L4 should anchor to the splice is a
separate decision. Today it makes no difference. None of the 19 current anchors is one of
the nine corrected surveys: the anchor dates run from 21 Nov 2023 to 4 Feb 2026, and the
corrected surveys run from 7 Oct 2022 to 1 May 2023
(`Paper_2/docs/CLOSEOUT_survey_datum_2026-09-15.md`).

## 4. Torrey 5 m 809 mm spread: a service hidden inside one deployment (2026-12-03, exploratory)

Scripts: `Paper_2/scripts/explore/altimeter5m_offset_spread_2026_12_03.m` and
`hidden_service_check_2026_12_03.m` (read-only; CSVs in
`Paper_2/outputs/explore_nearbed_winter_2026_11/followup/alt5m_*.csv`).

**What the data show.** `config/TP24_config.m` builds each Phase 1 Torrey deployment from two raw
`.log` files under one label. For 5 m these are `20240214_162515_..._0127.log` (13 Nov 2023 to
13 Feb 2024) and `20240513_171949_..._0127.log` (29 Feb to 10 May 2024). The altimeter was
downloaded and put back in between, but `chain_deployments` sees one deployment, one anchor and no
boundary. The 5 m surveys split cleanly at that service:

| segment | surveys | implied offsets (mm) | range |
|---|---|---|---|
| before 13 Feb 2024 | 12 Dec, 10 Jan, 26 Jan | -3,391 mm, -3,272 mm, -3,359 mm | 119 mm |
| after 29 Feb 2024 | 4 Apr, 9 Apr | -2,575 mm, -2,622 mm | 47 mm |

The segment means differ by +742 mm. Within each segment the surveys agree to about 0.1 m, so the
spread is not survey scatter and not slow drift. It is a step at the service. The raw altitude
across the 16-day gap rose 381 mm (582 mm to 964 mm, 36 h medians).

**Reading (confidence moderate).** The sensor sat about 0.74 m higher above the bed reference after
the February 2024 service. On 10 Jan the altitude was 266 mm, close to the 150 mm dead zone, so a
nearly buried sensor being raised at the next service would fit. The 381 mm altitude jump is then
the 0.74 m raise minus about 0.36 m of bed rise during the gap; that split is inferred from the
surveys and has no independent check. The other reading, a scour hole around the pipe that opened
by early April and stayed, cannot produce a step aligned with the file boundary and would not leave
both segments internally consistent, but it is not excluded, because no survey falls in the first
five weeks after the service. What would settle it: the service log or Holden's recollection of the
5 m mount height in February 2024.

**Consequences.**
- `elevation_m` for 29 Feb to 10 May 2024 at 5 m is about 0.74 m too low: it carries the 12 Dec
  anchor across the service.
- `bedlevel_mm` at 5 m carries a spurious -381 mm step in mid-February 2024. This is inside a
  "deployment", so decision 5 (trust within-deployment change) does not protect it. Which Paper 2
  numbers span that window is not yet checked.
- The +772 mm joined step at the July 2024 boundary is this same re-set reappearing.
- The other three Phase 1 depths: the altitude moved +59 mm (7 m, 18 Jan to 23 Apr), +13 mm and
  -9 mm (10 m), and +13 mm (15 m) across their services. None has a survey after its service, so
  those segments cannot be anchored. The 3.4-day 7 m gap at 28 to 31 Dec 2023 (-411 mm) is storm
  dropout, not a service.

**Proposed (not adopted).** Split each TP24 Phase 1 config entry into one deployment per raw file,
so every service is a deployment boundary that the anchoring rule and decision 5 see. Stamp the raw
file list per deployment. With the split, the in-deployment offset ranges here are 119 mm and
47 mm, so decision 2's median rule becomes safe; keep a range alarm (for example 150 mm) because it
is what exposed this.
