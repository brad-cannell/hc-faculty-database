# Faculty Data Model: Term History Tables

Status: proposed 2026-11-28, under review. Nothing described here is built yet. It replaces the one-file-per-semester design implemented earlier on 2026-11-28.

## Why this design

Each roster the Dean's office sends is a snapshot: who is faculty this term, with their unit, track, and graduate-faculty status. The usual way to keep history from snapshots is to store each fact once, with the terms it was true, in separate tables joined on a permanent person key. This is the normalized design used by HR and institutional research systems, with term-level dates instead of calendar dates because a term is all a roster tells us.

Compared with one file per semester, it:

- stores each fact once, so a correction is made once;
- keeps data from different sources apart: the Dean's office roster supplies appointments and graduate-faculty status, we maintain center affiliations, and Watermark will supply publications and grants;
- gives later tables, such as publications, one key to join on.

The tables are the source of truth. A script updates them from each new roster, and they can also be edited by hand as better evidence turns up, for example an earlier start term from HR or Watermark. The Dean's office rosters are kept unchanged in `Source Materials/Faculty Rosters/` as the record of what was sent.

## Storage

Plain CSV files in Dropbox `Data/tables/`, so both computers read the same files and there is no database file to sync. The Faculty Finder and analysis code read them into memory. One file per table:

```
Data/tables/
├── terms.csv
├── people.csv
├── appointments.csv
├── graduate_faculty.csv
├── center_affiliations.csv
├── units.csv
└── centers.csv
```

## Terms

A term is written `YYYY-T`, with T = 1 spring, 2 summer, 3 fall (for example `2026-3`). Written this way, terms sort correctly as text, so "was this row true in term X" is a plain comparison. Only spring and fall terms are recorded.

Every history table has `start_term` and `end_term`:

- `start_term`: the first term the fact is known to be true. Until better evidence is added, this is the earliest roster that shows it, not necessarily when it began.
- `end_term`: the last term the fact was true, inclusive. Blank means it is still true as of the latest roster.

A row is true in term X when `start_term <= X` and (`end_term` is blank or `end_term >= X`).

## Tables

### `terms`

One row per term we have a roster for. It says which terms are observed, so a gap (no roster) is not mistaken for a departure, and which kinds of data each term recorded, so "not recorded" is not mistaken for "none".

| Column | Description |
|---|---|
| `term` | `YYYY-T`; key |
| `roster_source` | The file in `Source Materials/Faculty Rosters/` the term was loaded from |
| `centers_recorded` | `TRUE` if center affiliations were recorded for this term. `FALSE` for Fall 2025, whose roster has no center data |

### `people`

One row per person who has ever been Harris College faculty in our data.

| Column | Description |
|---|---|
| `person_id` | Permanent key (UUID). Never changes or is reused. The 121 IDs in `2026-3-fall.csv` carry over |
| `tcu_id` | TCU ID; unique. Blank until the Dean's office or HR can supply it |
| `email` | TCU email; unique. The matching key until `tcu_id` is available |
| `given_name` | Current first name; required |
| `family_name` | Current last name; required |
| `full_name` | Current display name |

Names are current names only. A name change overwrites them and keeps `person_id`.

### `appointments`

One row per person, unit, and track for a continuous span of terms. Being faculty in a term means having at least one appointment row true in that term.

| Column | Description |
|---|---|
| `person_id` | From `people` |
| `unit_code` | From `units` |
| `track` | `Tenured`, `Tenure-Track`, `Professional Practice`, or blank if unknown |
| `is_primary` | `TRUE` for the person's home appointment. Exactly one per person in each term they are faculty |
| `start_term`, `end_term` | As above |

Track sits on the appointment, not the person, so a future joint appointment with a different track can be recorded. Today's joint appointments are mostly honorary, so `is_primary` marks the home unit and keeps counts by unit from counting a person twice. A change of unit or track closes the row (`end_term` = last term before the change) and opens a new one.

### `graduate_faculty`

| Column | Description |
|---|---|
| `person_id` | From `people` |
| `is_graduate_faculty` | `TRUE` or `FALSE` |
| `start_term`, `end_term` | As above |

Both `TRUE` and `FALSE` spans are stored. No row covering a term means the status is unknown for that term.

### `center_affiliations`

| Column | Description |
|---|---|
| `person_id` | From `people` |
| `center_code` | From `centers` |
| `is_primary` | `TRUE` or `FALSE`; at most one `TRUE` per person per term |
| `start_term`, `end_term` | As above |

For a term with `centers_recorded = TRUE`, no row means no affiliation. For a term with `FALSE`, no row means unknown.

### `units` and `centers`

Lookup tables: `unit_code` and `unit_name`; `center_code` and `center_name`. A full name is stored once here instead of on every row.

## Rules the check enforces

These run when the Finder starts and in the check script, with every problem listed by file and line:

1. Keys are unique: `person_id`, `tcu_id`, and `email` in `people`; `term` in `terms`; codes in the lookup tables.
2. Every `person_id`, `unit_code`, and `center_code` exists in its table.
3. Terms are well formed, and `start_term <= end_term`.
4. Spans for the same thing do not overlap: the same person and unit in `appointments`, the same person in `graduate_faculty`, the same person and center in `center_affiliations`.
5. Each person has exactly one primary appointment in every term they are faculty, and at most one primary center.
6. Every person has at least one appointment row.
7. Required names are present, and `track` and the `TRUE`/`FALSE` columns hold allowed values.

## Updating from a new roster

At the start of each fall and spring semester:

1. Save the Dean's office file unchanged in `Source Materials/Faculty Rosters/`, with the term in its name.
2. Add the term to `terms.csv`.
3. Run the update script in preview mode. It converts the roster's columns (its track codes and unit names) to ours, matches each person on `tcu_id`, then `email`, and reports:
   - new people (no match);
   - departures (open appointments, nobody matching on the new roster);
   - changes of unit, track, or graduate-faculty status;
   - anyone whose email matches but whose name differs, or whose name matches but whose email differs.
4. Resolve anything the report flags, for example a new email after a name change.
5. Run the script again to apply the changes:
   - unchanged facts stay as they are;
   - a changed fact gets `end_term` set to the previous observed term, and a new row starts with the new term;
   - a departure has all its open rows closed at the previous observed term, center affiliations included;
   - a new person gets a `person_id` and new rows.
6. Make center changes by hand, since the Dean's office roster does not include centers. Then run the check script.

Hand edits for better evidence, such as an earlier `start_term` from HR or a Watermark publication listing TCU, are ordinary edits to the table, followed by the check.

## Reading the tables

`R` helpers will provide the two shapes the work needs:

- `faculty_in_term(tables, term)`: one row per person and appointment for a term, the same shape the Finder uses today. With no term given, the latest term.
- `faculty_by_term(tables)`: the long person-by-term table for KPI work, one row per person per observed term with their unit, track, graduate-faculty status, and centers.

The Faculty Finder gets a term selector that defaults to the latest term.

## Building the first version

1. Convert `Data/roster/2026-3-fall.csv` to the tables, keeping every `person_id`.
2. Add emails by matching names against the current Dean's office roster (`HC Faculty Roster.xlsx`, 124 rows against our 121) and review the ones that do not match cleanly.
3. Load the Fall 2025 Dean's office roster as the earlier term, matched on email. People on both rosters get `start_term = 2025-3`. People only on Fall 2025 get new `person_id`s and `end_term = 2025-3`. Fall 2025 has `centers_recorded = FALSE`.
4. Check that `faculty_in_term(tables, "2026-3")` matches `2026-3-fall.csv` exactly, then retire the `Data/roster/` folder.
5. Switch the Faculty Finder, tests, `GUIDE.md`, `README.md`, and `UI_SPEC.md` to the tables.

## Open decisions

1. **Rank.** The Dean's office roster has `JobTitle` (for example, Associate Professor). Promotion KPIs would need rank, and a `rank` column on `appointments` would record it the same way as track. Leave it out until it is needed, or add it now?
2. **How solid a start term is.** Once some start terms come from HR and others are first-observed rosters, a reader cannot tell which is which. A `start_term_basis` column (`roster`, `hr`, `watermark`) on `appointments` would say. Add it now, or wait until the first backfill?
3. **TCU ID.** Ask the Dean's office whether its roster can include it. Until then, `email` is the key, and it can change after a surname change.
