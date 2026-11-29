# Using the Harris College Faculty Roster

This guide is for keeping the Harris College faculty roster accurate and using it to answer routine questions about appointments, graduate-faculty status, and center or institute affiliation.

## What the roster does

The roster is one CSV file per semester. Each file lists that term's faculty appointments, so the set of files records who was faculty each term, in which unit and track, with what graduate-faculty status and center affiliations. The Faculty Finder shows the latest semester; KPI work, such as publications by track over time, reads all the semesters.

It does not yet track faculty research interests, grants, publications, or other research KPIs. Those belong in later, separate additions.

## Where the data lives {#where-the-data-lives}

The project working files are stored in Dropbox at `/Users/bradcannell/Library/CloudStorage/Dropbox/ADR Admin/HC Faculty Database`. The folders have these roles:

- `Data/roster/`: the semester roster files, such as `2026-3-fall.csv`. These are the only roster files to edit.
- `Data/raw/` and the two CSV files directly in `Data/`: retired inputs from the October 2026 database. Do not edit them; nothing reads them now.
- `Source Materials/`: original faculty rosters, Watermark exports, and research materials awaiting processing or reconciliation.
- `Assessments/`: analysis notebooks, assessment reports, and source reviews. These may contain private faculty information and remain outside Git.
- `Reports/`: roster-related reporting deliverables.
- `Backups/`: preserved database and source backups. `Faculty Database Backup 2026-11-28 104108` holds the final copy of the retired DuckDB database.

The repo's `data/` symlink points to the Dropbox `Data/` folder, so the code reads `data/roster/`. Dropbox keeps the files the same on every computer, and there is no database file to copy or restore.

## Set up a new computer {#set-up-a-new-computer}

1.  Make sure Dropbox has synced the `ADR Admin/HC Faculty Database` folder.
2.  Clone the repository, open it in your usual R session, and run `renv::restore()`.
3.  Create the data link from the project root, adjusting the Dropbox location if needed:

    ``` sh
    # Link the Dropbox data folder without replacing any existing project path.
    ln -s "$HOME/Library/CloudStorage/Dropbox/ADR Admin/HC Faculty Database/Data" data
    ```

4.  Run `source("R/check_semester_roster.R")`, then open the Faculty Finder.

The link is intentionally local and excluded by `.gitignore`. Keep roster data, private notebook outputs, and reports out of Git; the repository is public.

## Update the roster {#update-the-roster}

Edit the current semester's file, which is the one whose name sorts last in `data/roster/`. Then run the check in [Check the roster](#check-the-roster).

1.  Keep one row for each faculty appointment. Someone with a joint appointment has one row for each unit, with the same `person_id`, names, and `is_graduate_faculty` on every row.
2.  Use only the allowed tenure-track values: `Tenured`, `Tenure-Track`, or `Professional Practice`.
3.  Use `TRUE` or `FALSE` for `is_graduate_faculty` and `is_primary`.
4.  For a center or institute affiliation, fill in `center_code`, the full name in `center_name`, and `TRUE` or `FALSE` in `is_primary`.
5.  Leave a cell blank when a value is unknown.
6.  Never change a person's `person_id`. It is how the semesters are linked.

### Start a new semester

At the start of each fall and spring semester, copy the latest file and name the copy for the new semester, for example `2027-1-spring.csv` after `2026-3-fall.csv` (1 = spring, 2 = summer, 3 = fall). Make that term's changes in the new file only. Summer terms do not get files.

Past semester files are records of what was true that term. Correct a mistake in one with an ordinary edit, but do not use a past file to record a later change.

### Record a new hire

Add a row. Create the person's `person_id` once in R and paste it into the row:

``` r
source("R/semester_roster.R")
new_person_id()
```

Someone returning after a gap keeps their old `person_id`; copy it from an earlier semester file instead of creating a new one. The check flags a new `person_id` given to a name that was in the previous file.

### Record a departure

Being listed means being faculty that term. When someone leaves, leave them out of the next semester's file and keep them in the files for the terms they were here. The check lists everyone who was in the previous file and is missing from the new one, so confirm each name on that list actually left.

### Record a name change

Change the name in the current file and keep the `person_id`. The check lists the change as a rename. No separate log is needed; the `person_id` in each file is the link.

### Remove someone who was added by mistake

Someone who was never faculty (for example, a staff member added in error) should be deleted from every semester file that lists them.

## Check the roster {#check-the-roster}

After editing a semester file, run in R from the project folder:

``` r
source("R/check_semester_roster.R")
```

It applies the same rules the Faculty Finder applies at startup and lists every problem with its line number (counting the header as line 1). It then compares the latest file with the previous semester's file and lists who left, who was added, who was renamed, and any new `person_id` given to a name already on file. It reads files only.

## Use the Faculty Finder

The Faculty Finder is a local, read-only Shiny application for finding and filtering the current faculty roster. It does not edit the roster files, expose earlier semesters, export data, or provide access to other users.

From the project folder, open your usual R session and run:

``` r
renv::load()
shiny::runApp("app", launch.browser = TRUE)
```

The app reads the latest semester file each time it starts; the R console names the file it read. It shows one row per person, with columns for last name, first name, unit, track, graduate-faculty status, and centers and institutes. A faculty member with a joint appointment or several center affiliations remains one person in the results table. For a joint appointment, the Unit and Track cells list one appointment per line, and each Unit line pairs with the Track line beside it. The Centers and institutes column lists the person's center codes (CND first), or `None`. Results are sorted by last name, then first name, so `Rivera` comes before `Rivera Campos`; select a column heading to re-sort the table.

Use `Find faculty` for a case-insensitive partial name search; it is the only search box, so the `Showing <n> current faculty` count always matches the table. You may select more than one Unit or Tenure track; selections within either control use OR logic, while the Unit and Tenure track controls use AND logic within the same appointment. Graduate-faculty status and `Center or institute` filter people. `Center or institute` offers All, Any center or institute, No center or institute, and each center in the current roster; a center appears there automatically once it is in the file. `Clear filters` restores the complete current roster.

To see an edit, save the semester file and relaunch the Finder. If the app says no semester roster file was found, check that Dropbox has synced and that the `data` link exists ([Set up a new computer](#set-up-a-new-computer)). If it says the latest file has a problem, it lists each problem and line number; fix the file and relaunch.

## Run the Faculty Finder check

After changing `app/app.R`, `R/semester_roster.R`, or the `UI_SPEC.md` filter or column rules, run:

``` sh
RENV_CONFIG_AUTOLOADER_ENABLED=FALSE Rscript tests/test_faculty_finder.R
```

The check compares the Finder's filters and displayed columns with independent SQL queries over the latest semester file, first as it is and then in a temporary copy with synthetic people for cases the real roster lacks: a joint appointment, extra centers, and a person with no values. It also checks the roster rules, the choice of the latest file, the semester comparison, and the missing-roster and invalid-roster messages. It prints `ALL CHECKS PASSED`, or lists each failure and exits with an error. It does not modify the Dropbox data. When a planned change alters filter or column behavior, update the test's expectations in the same change.

## Troubleshooting

If Dropbox creates a conflicted copy of a semester file (both computers edited it before syncing), the Finder ignores the copy and the check names it. Merge any changes from the copy into the semester file by hand, then delete the copy.

If a value or person looks wrong in the Finder, fix it in the current semester file; there is no other copy of the data to update.
