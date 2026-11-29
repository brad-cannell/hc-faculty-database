# Harris College Faculty Finder: Version 0 UI Specification

Status: Approved 2026-07-21. Revised 2026-09-25 after Brad's hands-on review and approved the same day: separate name, unit, and track columns; a general center-or-institute filter and column in place of the CND-only controls; and a single search control. Revised 2026-11-27 at Brad's request: separate messages for a missing database file and an unreadable or locked one, with the rebuild advice removed. Revised 2026-11-28 for the per-semester roster files: the app reads the latest semester CSV instead of DuckDB, and the error states and refresh workflow changed to match.

## Purpose and boundary

Version 0 is a local, read-only faculty finder for Brad Cannell in his role as Harris College Associate Dean for Research. It provides a small filterable interface for the current faculty roster.

The app does not edit the roster files, expose earlier semesters, export data, host a web service, or provide access to another user. The current semester's file in the Dropbox-backed `data/roster/` folder remains the only editable roster source.

## Data contract

The app reads the latest semester file in `data/roster/` (the name that sorts last, such as `2026-3-fall.csv`) each time it starts, validates it with `R/semester_roster.R`, and builds its current-roster table in memory with `build_current_faculty()`. That table supplies `person_id`, names, unit, tenure track, graduate-faculty status, and center-affiliation fields, in the same shape as the retired `v_current_faculty` view.

The source table is appointment-level: a person with joint appointments or multiple center affiliations can correctly appear in more than one raw row. The app must deduplicate the table's joined rows and aggregate results by `person_id` for display. It must preserve the person’s current appointment combinations rather than treating valid source rows as duplicate people.

## Screen and interaction layout

```text
Harris College Faculty Finder                         Current roster

Find faculty [________________]  [Clear filters]

Unit(s)       [All current units                 v]
Tenure track  [All current tracks                v]
Graduate      (All) (Yes) (No) (Not recorded)
Center or institute [All                         v]

Showing <n> current faculty

| Last name | First name | Unit | Track | Graduate faculty | Centers and institutes |
|-----------|------------|------|-------|------------------|------------------------|
```

The page uses ordinary text labels and controls; color is never the only way it communicates a result or state. Keyboard navigation and readable control labels are required.

## Filters

All filters apply to current data only. Multiple selections within Unit or Tenure track use OR logic. Different filter categories use AND logic.

| Control | Default | Behavior |
| --- | --- | --- |
| Find faculty | Empty | Case-insensitive partial match against first name, last name, or the combined `Last, First` name. |
| Unit(s) | All | Multi-select list built from the current `unit_name` and `unit_code` values. A person matches when at least one current appointment belongs to a selected unit. |
| Tenure track | All | Multi-select list built from the current `track` values: `Tenured`, `Tenure-Track`, and `Professional Practice`. When both Unit and Tenure track are selected, the match must occur in the same current appointment. |
| Graduate faculty | All | Single-select: All, Yes, No, or Not recorded. Yes and No correspond to the current `is_graduate_faculty` value. |
| Center or institute | All | Single-select dropdown: All, Any center or institute, No center or institute, then one choice per current center, labeled `center_name (center_code)` or `center_code` when no name is recorded. CND is listed first; other centers follow alphabetically. Choices are built from the current `center_code` values, so a center newly added to the roster appears without an app change. A person matches a specific center when they have at least one current record with that `center_code`. |
| Clear filters | Not applicable | Returns every control to its default and restores the unfiltered roster. |

The app filters the current appointment data before assembling the displayed person rows. Each accepted person then displays all of their current appointment combinations, so the table remains informative without multiplying the person into several rows.

## Results table

The default sort is last name, then first name. Users may sort the visible table by its displayed columns. The app shows a computed count such as `Showing 24 current faculty`; it does not hard-code a roster total. `Find faculty` is the only search control; the table does not show its own search box, so the count always describes the rows displayed.

The table keeps one row per person. For a person with more than one distinct current unit-and-track combination, the Unit and Track cells list one combination per line in the same order, so line 1 of Unit pairs with line 1 of Track.

| Column | Display rule |
| --- | --- |
| Last name | `last_name`; do not display `person_id`. Sorting this column sorts by last name, then first name. |
| First name | `first_name`. |
| Unit | `unit_name (unit_code)`, or `unit_code` when no unit name is recorded; one line per current appointment combination. |
| Track | `track`; one line per current appointment combination, aligned with Unit. |
| Graduate faculty | `Yes`, `No`, or `Not recorded`. |
| Centers and institutes | The person's current `center_code` values, semicolon-separated and ordered CND first, then alphabetically; `None` when there is no current affiliation. |

No table column exposes earlier semesters, source metadata, notes, or person identifiers in Version 0.

## Empty and error states

| Situation | Required behavior |
| --- | --- |
| Initial load | Show a concise loading message while the current roster is read. |
| No filter matches | Replace the table with `No current faculty match these filters.` Keep the active controls visible and offer `Clear filters`. |
| Roster file missing | State that no semester roster file was found on this computer and direct the user to check Dropbox syncing and the guide's new-computer setup (the `data` link). Do not show a misleading empty roster. |
| Roster file invalid | State that the latest semester roster file has a problem, list each validation problem with its line number so the file can be fixed, and direct the user to fix it in Dropbox and relaunch. Do not show a partial or misleading roster. Do not offer an in-app edit. |

Technical error details may be written to the local R console for diagnosis, but the visible message must be plain language and must not expose a file-system path or stack trace unnecessarily. Validation problems are shown because they name what to fix.

## Roster refresh workflow

There is no in-app data-refresh button or edit control in Version 0. To change the roster:

1. Edit the current semester's file in `/Users/bradcannell/Library/CloudStorage/Dropbox/ADR Admin/HC Faculty Database/Data/roster/` using the roster rules in `GUIDE.md`. At the start of a semester, first copy the latest file under the new semester's name.
2. Run `source("R/check_semester_roster.R")` and resolve any problems it lists.
3. Relaunch the Faculty Finder. It reads the latest file again at startup.

The app must never modify a roster file.

## Guide as a required companion artifact

The practical, easy-to-read user guide is part of the Version 0 definition of done. Extend `GUIDE.md` as the app is built so it covers how to launch the Finder, what each filter means, how to interpret an aggregated person row, the controlled roster-refresh steps, validation checks, and Version 0 limitations.

Update the guide in the same change whenever a user-visible filter, table column, launch command, refresh requirement, validation check, error message, or known limitation changes. The specification may evolve during review; the guide documents the behavior actually implemented.

## Implementation preconditions and review checks

- Add and lock direct `shiny` and `DT` dependencies in `renv.lock` before committing app code; their current machine-wide availability is not a reproducible project dependency.
- Keep Version 0 implementation in `app/app.R` only after this specification is approved.
- Verify the unfiltered screen, each individual filter, combined Unit-and-Tenure-Track filtering, center-or-institute filtering (including a synthetic second center and a synthetic joint appointment, because the current roster has neither), the zero-result state, and filter reset against the current roster.
- Verify that the app reads the latest semester file, ignores other CSV files such as Dropbox conflicted copies, and shows each validation problem for an invalid file.

## Deferred decisions

- Any access for other Harris College or TCU users.
- Authentication, hosting, and deployment.
- Download/export controls.
- In-app roster editing or approval workflows.
- Status-history displays and research-interest, grant, publication, or KPI additions.
