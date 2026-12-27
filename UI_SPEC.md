# Harris College Faculty Finder | Version 1.0 UI Specification

**Approved by Brad on 2026-12-27 for Version 1.0 implementation.**

## Purpose and boundary

Version 1.0 lets Brad look up one person or compare the same group of faculty in a sortable table. The Finder remains a local, read-only Shiny app for one user. Keep the app and its R environment in this repository and use the existing launch workflow for Obsidian’s full-width Web Viewer.

Build and test the roster experience first. Use the real current roster for daily use. Omit research fields, reporting periods, dashboard tabs and sample content from this release. No Watermark import, KPI definition or Tableau reconciliation is required to try Version 1.0.

The app does not edit the roster files, expose earlier semesters, export data, host a web service, or provide access to another user. The current semester's file in the Dropbox-backed `data/roster/` folder remains the only editable roster source.

## Data contract

The app reads the latest semester file in `data/roster/` (the name that sorts last, such as `2026-3-fall.csv`) each time it starts, validates it with `R/semester_roster.R`, and builds its current-roster table in memory with `build_current_faculty()`. That table supplies `person_id`, names, unit, tenure track, graduate-faculty status, and center-affiliation fields, in the same shape as the retired `v_current_faculty` view.

The roster can contain several rows for one person. Use `person_id` internally for matching, counting and selection, including when two people share a name. Show each person once in both modes and retain every distinct current unit and track pairing. Keep roster data and identifiable test output out of this public repository.

## Screen and interaction layout

```text
Harris College Faculty Finder                            <Roster term>

Find faculty [First or last name]  [All units]  [More filters]  [Clear filters]
<Active filters, each removable>

Showing <n> current faculty                           [Profiles] [Table]

Matching faculty            Selected faculty member
> <Name>                    <First name> <Last name>
  <Unit>                    <Unit> · <Track>
  <Name>                    ▸ Appointment details
  <Unit>
```

Show the loaded semester in plain language, such as `Fall 2026`, from the validated filename. Keep the title, semester, search, filters, count and mode switch visible in both modes. Use the mockup’s purple accents, clear section headings and distinct list and detail panels. Identify the selected mode and person with a visible indicator and an accessible selected state. Support keyboard navigation, visible focus and readable labels.

## Profiles and Table

**Profiles** opens by default. List matching faculty on the left in last-name, first-name order. Let the list scroll independently so the selected profile stays in view. At narrow widths, replace the list with a searchable dropdown labeled **Matching faculty** above the profile. Both selectors show only names and units, even for identical names. Resizing preserves the selected person and keeps all matches available. Typing in the dropdown helps locate a person within the results without changing the shared search or count.

Show the selected person’s full name and all current unit and track pairs together, one pair per line. **Appointment details** starts collapsed and reveals graduate faculty status and centers or institutes, using the same values as Table. Use the roster’s track field as labeled. Academic rank and email are unavailable in this release.

**Table** uses the full results area for the sortable roster. Each row starts with a **Profile** button that selects that person and opens Profiles. Keep names and other data cells selectable for copying. Both modes share the same results, search, filters and selection.

### Selection and navigation

- Show the first alphabetical match on initial load. Keep the selected person while they still match, even after a mode switch or filter reset.
- If filtering removes that person, select the first remaining alphabetical match. If nobody matches, clear the selection and hide the previous profile. Select the first match when results return.
- Keep **Appointment details** open or closed as the user left it while the same person remains selected, including across mode switches, resizing and filter changes. Collapse it whenever the selection changes or clears.
- Keep the table sort independent of the alphabetical Profiles list. On returning to Table, preserve the sort and subtly highlight the selected person’s row. Restore the previous scroll position unless the search or filters changed in Profiles. In that case, start at the top of the updated results with the same sort.

## Filters

Keep **Find faculty** and **Unit(s)** visible. **More filters** starts closed and contains Tenure track, Graduate faculty and Center or institute. Show active filter selections as removable labels even when the panel is closed. Update results and the count as controls change. Closing the panel keeps its selections.

All filters apply to current data only. A person must match every active filter category. Within Unit, Tenure track or a list of named centers, a match to any selected value is sufficient.

| Control | Default | Behavior |
| --- | --- | --- |
| Find faculty | Empty | Keep the existing case-insensitive partial name search. Match first name, last name, `First Last` or `Last, First`. Use the Unit filter for department searches. |
| Unit(s) | All | Multi-select list built from the current `unit_name` and `unit_code` values. A person matches when at least one current appointment belongs to a selected unit. |
| Tenure track | All | Multi-select list built from the current `track` values: `Tenured`, `Tenure-Track`, and `Professional Practice`. When both Unit and Tenure track are selected, the match must occur in the same current appointment. |
| Graduate faculty | All | Single-select: All, Yes, No, or Not recorded. Yes and No correspond to the current `is_graduate_faculty` value. |
| Center or institute | Nothing selected (all faculty) | One multi-select dropdown with two general options followed by the named centers. Apply the affiliation rules below. |
| Clear filters | Always available | Clear the search and all roster filters. Restore the full list and stay in the current display mode. |

### Center or institute

List **Any center or institute** and **No center or institute** first, then CND if present, followed by the other centers alphabetically. Build one choice per current `center_code` so new centers appear automatically. Display `center_name (center_code)` or just `center_code` when the name is missing.

| Selection | Who matches |
| --- | --- |
| Nothing selected | Everyone who meets the other filters. |
| Any center or institute | Anyone with at least one recorded current affiliation. |
| No center or institute | Anyone with no recorded current affiliation. |
| One or more named centers | Anyone with a current affiliation at any selected center. |

Choosing either general option clears every other center selection. Choosing a named center clears either general option and keeps any other named centers selected. Removing the last selection removes the affiliation restriction.

Evaluate affiliations across all current records for the person. Unit and track must match within one appointment, but the center can appear on any current record. Show each matching person once with all current appointments and affiliations, including those outside the filter selections.

## Results table

The default sort is last name, then first name. All data columns are sortable. Show a computed count such as `Showing 24 current faculty`. Only **Find faculty** searches the roster by name. Table has no separate search box.

The table keeps one row per person. For a person with more than one distinct current unit-and-track combination, the Unit and Track cells list one combination per line in the same order, so line 1 of Unit pairs with line 1 of Track.

| Column | Display rule |
| --- | --- |
| Profile | Non-sortable first column. Use a compact, keyboard-accessible **Profile** button with a white background, subtle purple outline and visible focus. Include the person’s name in its accessible label, for example `View Profile for Sarah Anderson`. |
| Last name | Display `last_name` as plain text. Sort by last name, then first name. |
| First name | `first_name`. |
| Unit | `unit_name (unit_code)`, or `unit_code` when no unit name is recorded; one line per current appointment combination. |
| Track | `track`; one line per current appointment combination, aligned with Unit. |
| Graduate faculty | `Yes`, `No`, or `Not recorded`. |
| Centers and institutes | The person's current `center_code` values, semicolon-separated and ordered CND first, then alphabetically; `None` when there is no current affiliation. |

Neither mode exposes earlier semesters, source metadata, notes or person identifiers.

## Empty and error states

| Situation | Required behavior |
| --- | --- |
| Initial load | Show a concise loading message while the current roster is read. |
| No filter matches | Show a count of zero and `No current faculty match these filters.` in either mode. Hide stale results, keep the active controls visible and offer `Clear filters`. |
| Roster file missing | State that no semester roster file was found on this computer and direct the user to check Dropbox syncing and the guide's new-computer setup (the `data` link). Do not show a misleading empty roster. |
| Roster file invalid | State that the latest semester roster file has a problem, list each validation problem with its line number so the file can be fixed, and direct the user to fix it in Dropbox and relaunch. Do not show a partial or misleading roster. Do not offer an in-app edit. |

Technical error details may be written to the local R console for diagnosis, but the visible message must be plain language and must not expose a file-system path or stack trace unnecessarily. Validation problems are shown because they name what to fix.

## Roster refresh workflow

Version 1.0 keeps the existing refresh workflow.

1. Edit the current semester's file in `/Users/bradcannell/Library/CloudStorage/Dropbox/ADR Admin/HC Faculty Database/Data/roster/` using the roster rules in `GUIDE.md`. At the start of a semester, first copy the latest file under the new semester's name.
2. Run `source("R/check_semester_roster.R")` and resolve any problems it lists.
3. Relaunch the Faculty Finder. It reads the latest file again at startup.

The app must never modify a roster file.

## Guide as a required companion artifact

During implementation, update `GUIDE.md` alongside each user-visible change. Cover launch, switching modes, opening a profile, appointment details, filters, joint appointments, roster refresh, validation and the limits of roster-only data.

## Version 1.0 acceptance checks

Extend `tests/test_faculty_finder.R` as the behavior changes. Run `Rscript tests/test_faculty_finder.R` from the project root using the project library.

### Roster and filter checks

- Compare the people and counts in both modes with the current roster. Check partial names, every filter, combined filters, zero results and reset. Verify that closing **More filters** preserves selections and each active label can be removed independently.
- Use fictional records for identical names, missing values and joint appointments. Verify that distinct people stay separate. A unit and track from different appointments must fail a combined filter. A valid match must show all appointments.
- Use fictional records with multiple, single and missing affiliations. Select two centers and verify that people affiliated with either or both appear once with all affiliations. Combine with a unit filter where the center is recorded on a different row for the same person.
- Switch from named centers to **Any**, then **No**, then back to a named center. Check the results and labels after each change. Remove the last selection and verify that other filters still apply.
- Retain coverage for semester selection, ignored conflicted copies, missing files and invalid files with line-specific messages.

### Obsidian Web Viewer checks

- Open the full-width viewer. Verify the roster term, default Profiles view, first alphabetical selection and collapsed details. Expand details, change and clear filters that retain the person, then switch modes and back. Details should stay open.
- Select another person and confirm details collapse. Reopen details, then filter that person out. Verify that the first remaining alphabetical match opens with details collapsed. Check that zero results clear the profile and that restoring matches selects the first person.
- Sort and scroll Table. Verify the first column cannot be sorted. Use its **Profile** button to open the correct person and return to Table. Check the retained filters, sort, scroll position and highlighted row. Repeat after changing the search or filters in Profiles and verify the table starts at the top with the sort retained.
- Resize to a narrow pane and back. Confirm the list and searchable dropdown show only names and units, retain the selection and reach the same people. Check that searching the dropdown leaves the shared results unchanged.
- Repeat navigation with the keyboard. Check visible focus, the selected state, the person-specific button labels and correct profile selection after sorting.
- Have Brad try the working Finder with the real roster and identify changes before planning the next increment.

## Later releases

Research profiles and advanced search, scholarly activity, collaborators, potential introductions and college reporting will be reviewed separately after hands-on use. Hosting, access for others, exports, in-app editing and historical roster views remain outside this release.

## Previous approvals

Brad approved Version 0 on 2026-07-21 and approved the revised columns, center filter and single search on 2026-09-25. Subsequent revisions distinguished file errors on 2026-11-27 and adopted per-semester roster files on 2026-11-28.
