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

In Obsidian, open the command palette, choose **Terminal: Open root directory in terminal: Select**, and select the **Faculty Finder** profile. Once R prints the local address, open the **Faculty Finder** bookmark in the full-width Web Viewer. This uses the existing local session on port 3841. To stop it, press Ctrl+C in the terminal. Use one launch method at a time.

### Look up a person

Check the semester in the upper right. The Finder reads the latest roster each time it starts. **Profiles** opens with the first alphabetical match selected. Choose another name in **Matching faculty** or use the up and down arrow keys in the list. In a narrow pane, type in the **Matching faculty** dropdown to locate someone within the results. This leaves the roster filters and total unchanged.

Each profile shows the person’s current appointments, one unit and track per line. Expand **Appointment details** for graduate faculty status and center or institute codes. The section stays as you left it while the same person is selected. Choosing another person collapses it.

### Compare people

Choose **Table** to see the same people in a sortable roster. Select a column heading to sort, then use **Profile** in the first column to open a person. Returning to **Table** preserves the sort, page and scroll position and highlights the selected person’s row. Changing the search or filters starts the updated table at the top with the same sort.

Each person appears once. Read the Unit and Track columns line by line for joint appointments. The Centers and institutes column lists all recorded codes with CND first, or `None` if there are no recorded affiliations.

### Narrow the results

Use **Find faculty** to search by part of a name, regardless of capitalization. Try a first name, a last name, `First Last` or `Last, First`. **Unit(s)** is always visible. Open **More filters** for tenure track, graduate faculty status and center affiliation. Closing this panel keeps your choices active. Remove any one filter using its label below the controls.

You can select multiple units and tenure tracks. A person needs only one of the selected units and one of the selected tracks, both on the same appointment. All of that person’s current appointments remain visible. **Graduate faculty** includes a **Not recorded** option for missing values.

Leave **Center or institute** empty to include everyone who meets the other filters. The dropdown lists centers from the current roster.

- Select one or more centers to find faculty affiliated with any of them. Each person appears once, with all current appointments and affiliations.
- Choose **Any center or institute** to find faculty with a recorded affiliation or **No center or institute** to find those without one. Either choice replaces the other center selections. Choosing a named center clears either general option.
- Remove the last center selection to keep only the other filters. **Clear filters** resets the search and all filters.

The selected person stays selected as long as they match. If they drop out, Profiles opens the first remaining alphabetical match. A search with no matches clears the profile. Clear the filters to start again with the first person.

### Refresh the roster

To see an edit, save the semester file and relaunch the Finder. If the app says no semester roster file was found, check that Dropbox has synced and that the `data` link exists ([Set up a new computer](#set-up-a-new-computer)). If it says the latest file has a problem, it lists each problem and line number; fix the file and relaunch.

## Run the Faculty Finder check

After changing the app, roster reader or interface rules, run the check from the project root using the same R version and project library as the Finder.

``` sh
Rscript tests/test_faculty_finder.R
```

On the Mac configured for Obsidian, the default `Rscript` may use a different version. This command uses the R 4.5.2 installation and library from the Faculty Finder terminal profile for this check only.

``` sh
# Run in a subshell to keep these paths local to the Finder check.
(
  faculty_r="/Library/Frameworks/R.framework/Versions/4.5-arm64/Resources"
  env R_HOME="$faculty_r" DYLD_LIBRARY_PATH="$faculty_r/lib" R_LIBS="$PWD/renv/library/macos/R-4.5/aarch64-apple-darwin20" "$faculty_r/bin/exec/R" --vanilla --slave --file=tests/test_faculty_finder.R
)
```

The check verifies the roster term, shared profile and table values, and the association between each Profile button and its person. It compares the Finder's filters and displayed columns with independent SQL queries over the latest semester file, first as it is and then in a temporary copy with synthetic people for cases the real roster lacks: a joint appointment, extra centers, and a person with no values. It also checks the roster rules, the choice of the latest file, the semester comparison, and the missing-roster and invalid-roster messages. It prints `ALL CHECKS PASSED`, or lists each failure and exits with an error. It does not modify the Dropbox data. When a planned change alters filter or column behavior, update the test's expectations in the same change.

## Troubleshooting

If Dropbox creates a conflicted copy of a semester file (both computers edited it before syncing), the Finder ignores the copy and the check names it. Merge any changes from the copy into the semester file by hand, then delete the copy.

If a value or person looks wrong in the Finder, fix it in the current semester file; there is no other copy of the data to update.
