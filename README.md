# Harris College Key Performance Indicators

This project keeps the Harris College faculty roster as one CSV file per semester and provides the Faculty Finder, a local app for searching the current roster.

For day-to-day roster updates and common checks, see [GUIDE.md](GUIDE.md).

## 🎯 Purpose

1.  Describe Harris College faculty status (e.g., tenure track, graduate status).
2.  Monitor research KPIs (e.g., research projects, grant writing, and publishing).
3.  Track faculty research interests and facilitate research collaborations.

------------------------------------------------------------------------

## 📁 Directory Structure

```         
hc-faculty-database/
├── app/
│   └── app.R                              # Faculty Finder (Shiny)
├── R/
│   ├── semester_roster.R                  # Read, check, and compare semester files
│   ├── check_semester_roster.R            # Run after editing a semester file
│   └── migrate_create_fall_2026_roster.R  # One-time: created 2026-3-fall.csv from the retired database
├── tests/
│   └── test_faculty_finder.R
├── data/  ->  Dropbox "ADR Admin/HC Faculty Database/Data" (local link, not in Git)
│   └── roster/
│       ├── 2026-3-fall.csv
│       └── ...
├── GUIDE.md
├── UI_SPEC.md
└── README.md
```

------------------------------------------------------------------------

## 🧩 Data Model

Since 2026-11-28 there is no database file. Each semester has one roster file in the Dropbox `Data/roster/` folder, and the files themselves are the record:

- Being listed in a semester file means being Harris College faculty that term.
- Each row is one faculty appointment. Someone with a joint appointment has one row per unit.
- `person_id` never changes, so a person can be followed across semesters. A name change keeps the same `person_id`.
- The current semester's file is the one that gets edited. Past semester files are records of what was true and can be corrected with ordinary edits.
- The Faculty Finder reads the latest semester file and builds its tables in memory each time it starts. KPI work, such as publications by track over time, reads all the semester files.

File names sort in date order: `<year>-<term number>-<term>.csv`, with 1 = spring, 2 = summer, 3 = fall (for example, `2026-3-fall.csv`, `2027-1-spring.csv`). Summer terms do not get files because appointments change at the fall and spring boundaries.

### Columns

| Column                | Description                                                     |
|-----------------------|-----------------------------------------------------------------|
| `person_id`           | Permanent identifier; required. New hires get one from `new_person_id()`. |
| `full_name`           | Display name                                                    |
| `given_name`          | First name; required                                            |
| `family_name`         | Last name; required                                             |
| `track`               | `Tenured`, `Tenure-Track`, `Professional Practice`, or blank    |
| `is_graduate_faculty` | `TRUE`, `FALSE`, or blank; the same on every row for one person |
| `unit_code`           | Unit code: APHS, COSD, HCHS, KINE, LIINK, NRAN, NURS, OTD, PA, SOWO |
| `unit_name`           | Full unit name                                                  |
| `center_code`         | Center or institute code (for example, `CND`), or blank         |
| `center_name`         | Full center or institute name                                   |
| `is_primary`          | `TRUE` or `FALSE`; required when `center_code` is filled in     |

A blank cell means the value is unknown. `R/semester_roster.R` holds every rule; the Faculty Finder and `R/check_semester_roster.R` both use it.

### History

From October 2026 to 2026-11-28 the roster was loaded into a DuckDB database (`faculty.duckdb`) by loader scripts. The database never stored when a fact was true, and keeping one binary file in step across two computers was not workable, so the design was replaced. `R/migrate_create_fall_2026_roster.R` created `2026-3-fall.csv` from it, carrying over every `person_id`, and confirmed that the file matched the database's current-faculty view exactly. The loader scripts, SQL, and their tests are in the Git history before that change, and the final database backup is in Dropbox `Backups/Faculty Database Backup 2026-11-28 104108/`.

------------------------------------------------------------------------

## 🚀 Getting Started

1.  Open this folder in Positron.
2.  Complete the [new computer setup](#-new-computer-setup-checklist) once per machine.
3.  Run the Faculty Finder:

    ``` r
    renv::load()
    shiny::runApp("app", launch.browser = TRUE)
    ```

------------------------------------------------------------------------

## ➕ Adding or Updating Data

Edit the current semester's file in Dropbox, then run the check:

``` r
source("R/check_semester_roster.R")
```

At the start of each semester, copy the latest file under the new semester's name and make that term's changes. [GUIDE.md](GUIDE.md#update-the-roster) has the step-by-step rules for new hires, departures, name changes, and joint appointments.

------------------------------------------------------------------------

## 💻 New Computer Setup Checklist

Use this checklist when setting up the project on a different machine. No database or backup needs to be restored.

1.  Install `R`, `git`, and Positron (or your preferred IDE), and make sure Dropbox has synced the `ADR Admin/HC Faculty Database` folder.

2.  Clone the repository and open the project:

    ``` sh
    git clone <your-repo-url>
    cd hc-faculty-database
    ```

3.  Install the locked R packages:

    ``` r
    renv::restore()
    ```

4.  Create the local `data` link from the project root (adjust the Dropbox location if needed):

    ``` sh
    ln -s "$HOME/Library/CloudStorage/Dropbox/ADR Admin/HC Faculty Database/Data" data
    ```

5.  Confirm that `data/roster/` lists the semester files, then run `source("R/check_semester_roster.R")` and open the Faculty Finder.

------------------------------------------------------------------------

## Development Notes

- Private working files live in Dropbox at `~/Library/CloudStorage/Dropbox/ADR Admin/HC Faculty Database`. The ignored `data/` symlink points to its `Data/` folder. Keep roster data out of Git; this repository is public.
- Plain CSV files sync safely through Dropbox. If both computers edit a semester file before syncing, Dropbox makes a conflicted copy; the Finder ignores it and `R/check_semester_roster.R` names it so the changes can be merged by hand.
- After changing `app/app.R`, `R/semester_roster.R`, or the filter and column rules in `UI_SPEC.md`, run `Rscript tests/test_faculty_finder.R`.
