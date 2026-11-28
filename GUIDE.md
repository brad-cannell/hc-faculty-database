# Using the Harris College Faculty Database

This guide is for keeping the current Harris College faculty roster accurate and using it to answer routine questions about appointments, graduate-faculty status, and Center for Neurodegenerative Disease (CND) affiliation.

## What the database does

The database stores a current faculty roster and preserves prior status records when a person’s appointment, tenure track, or graduate-faculty status changes. The most useful starting point is the `v_current_faculty` view, which combines the current information in one table.

It does not yet track faculty research interests, grants, publications, or other research KPIs. Those belong in later, separate database additions.

## Where the data lives {#where-the-data-lives}

The project working files are stored in Dropbox at `/Users/bradcannell/Library/CloudStorage/Dropbox/ADR Admin/HC Faculty Database`. The folders have these roles:

- `Data/`: inputs used by the loaders, including `raw/faculty_roster_clean.csv`.
- `Source Materials/`: original faculty rosters, Watermark exports, and research materials awaiting processing or reconciliation.
- `Assessments/`: analysis notebooks, assessment reports, and source reviews. These may contain private faculty information and remain outside Git.
- `Reports/`: database-related reporting deliverables.
- `Backups/`: preserved database and source backups. Existing backups retain their original internal layout and historical restoration instructions; translate old destination paths to the locations described here when restoring.

The repo's `data/` symlink points to the Dropbox `Data/` folder, so the R loaders keep using `data/raw/faculty_roster_clean.csv`.

The working database lives outside the repo and cloud synchronization at `/Users/bradcannell/Library/Application Support/hc-faculty-database/db/faculty.duckdb`. The repo's `db/` symlink points to that containing directory. The database retains person identifiers and status history that the current roster alone cannot reconstruct. Preserve it rather than deleting it to refresh the roster.

On a new computer, make the Dropbox files available locally and restore a verified database backup to `~/Library/Application Support/hc-faculty-database/db/faculty.duckdb`. Then create the links from the project root, adjusting the Dropbox location if needed:

``` sh
# Link existing external storage without replacing any existing project paths.
ln -s "$HOME/Library/CloudStorage/Dropbox/ADR Admin/HC Faculty Database/Data" data
ln -s "$HOME/Library/Application Support/hc-faculty-database/db" db
```

Both links are intentionally local and excluded by the shared `.gitignore`. Keep source data, database files, private notebook outputs, and reports out of Git. Back up the closed working database into the Dropbox `Backups/` folder before migrations; the active database is not automatically synchronized by Dropbox.

## Update the roster

1.  Edit `data/raw/faculty_roster_clean.csv` in the Dropbox folder.
2.  Keep one row for each faculty appointment. Someone with a joint appointment should have one row for each unit.
3.  Use only the allowed tenure-track values: `Tenured`, `Tenure-Track`, or `Professional Practice`.
4.  Use `TRUE` or `FALSE` for `is_graduate_faculty`.
5.  Add `CND` in `center_code`, the full center name in `center_name`, and `TRUE` or `FALSE` in `is_primary` when a current CND affiliation applies.
6.  Set `is_active` to `TRUE` for current faculty. A joint appointee needs the same `is_active` value on every row.
7.  Leave a cell blank when a value is unknown. A blank never erases a value the database already holds.

### Record a new hire

Add a row with `is_active` set to `TRUE`. A new person whose `is_active` is blank is stored with unknown activity status and does not appear as current faculty; the people loader names anyone in that state when it runs.

### Record a departure

Change the person's `is_active` from `TRUE` to `FALSE` and keep the row. On the next load the person leaves the current roster and the Faculty Finder, while their person identifier and appointment history stay in the database. The database records that someone left, not when; no appointment end date is assigned.

Do not delete the row. Deleting a row changes nothing in the database, because a name missing from the roster is not treated as evidence of a departure. The person would keep appearing as current faculty.

If someone returns, change `is_active` back to `TRUE`.

### Remove someone who was added by mistake

`is_active = FALSE` is for people who were faculty and left. Someone who was never faculty (for example, a staff member added in error) should not be in the database at all. The loaders never delete people, so removing one is a manual, one-time correction: back up the database, delete that person's rows from `tenure_status`, `graduate_faculty_status`, and `center_affiliations`, then delete their `people` row, and delete their row from the roster CSV.

## Rebuild or refresh the database

Open your usual R session in the project folder and run the scripts in order:

``` r
source("R/data_01_duckdb_schema.R")
source("R/data_02_load_people.R")
source("R/data_03_load_tenure_status.R")
source("R/data_04_load_grad_faculty_status.R")
source("R/data_05_load_center_affiliations.R")
```

Close any database viewer or R session that has `db/faculty.duckdb` open before running the loaders. DuckDB allows only one writer at a time.

## Check the result {#check-the-result}

Use the following in R after the load finishes:

``` r
library(DBI)
library(duckdb)

con <- dbConnect(duckdb("db/faculty.duckdb"), read_only = TRUE)
dbGetQuery(con, "SELECT COUNT(*) AS n_current_faculty FROM v_current_faculty;")
dbGetQuery(con, "SELECT * FROM v_current_faculty ORDER BY last_name, first_name;")
dbGetQuery(con, "SELECT * FROM v_current_faculty WHERE center_code = 'CND';")
dbDisconnect(con)
```

If a person has changed tenure track, graduate-faculty status, or unit, the database retains the earlier row as history and exposes only the new row through the `v_current_*` views.

## Use the Faculty Finder

The Faculty Finder is a local, read-only Shiny application for finding and filtering the current faculty roster. It does not edit the Dropbox roster CSV or DuckDB database, expose status history, export data, or provide access to other users.

From the project folder, open your usual R session and run:

``` r
renv::load()
shiny::runApp("app", launch.browser = TRUE)
```

The app opens `db/faculty.duckdb` through a read-only connection and shows one row per person, with columns for last name, first name, unit, track, graduate-faculty status, and centers and institutes. A faculty member with a joint appointment or several center affiliations remains one person in the results table. For a joint appointment, the Unit and Track cells list one appointment per line, and each Unit line pairs with the Track line beside it. The Centers and institutes column lists the person's current center codes (CND first), or `None`. Results are sorted by last name, then first name, so `Rivera` comes before `Rivera Campos`; select a column heading to re-sort the table.

Use `Find faculty` for a case-insensitive partial name search; it is the only search box, so the `Showing <n> current faculty` count always matches the table. You may select more than one Unit or Tenure track; selections within either control use OR logic, while the Unit and Tenure track controls use AND logic within the same current appointment. Graduate-faculty status and `Center or institute` filter people. `Center or institute` offers All, Any center or institute, No center or institute, and each center currently in the database; a center appears there automatically once its affiliations are loaded. `Clear filters` restores the complete current roster.

If the app says that the database file was not found, this computer has not been set up yet: follow the new-computer steps in [Where the data lives](#where-the-data-lives) and restore a verified backup. If it says that the database could not be read, close other database viewers or loader sessions and relaunch; the detailed error is in the R console. In neither case delete the database and build a new one from the roster; a fresh build loses person identifiers and status history. If the app says the schema is not expected, run all five loader scripts in order and relaunch the app.

## Refresh the roster while using the Faculty Finder

1.  Close the Faculty Finder and any other DuckDB viewer or writer.
2.  Update `data/raw/faculty_roster_clean.csv` using the roster rules above. To record a departure, set `is_active` to `FALSE`; do not delete the row.
3.  Run the five loader scripts in the documented order.
4.  Run the read-only checks in [Check the result](#check-the-result). If loader code changed, also run the regression check below.
5.  Relaunch the Faculty Finder. It opens a new read-only connection to the rebuilt current roster.

There is intentionally no in-app roster refresh or edit control. The CSV and loaders preserve the database's status-history rules.

## Run the regression check

Before releasing changes to the loader scripts, run:

``` sh
RENV_CONFIG_AUTOLOADER_ENABLED=FALSE Rscript tests/regression_test_status_loaders.R
```

The check copies the needed files into a temporary folder, changes one disposable roster record, and confirms that both status views return exactly one current record without adding history on a later unchanged reload. It does not modify the Dropbox data or the working database.

## Run the Faculty Finder check

After changing `app/app.R`, `UI_SPEC.md` filter or column rules, or the `v_current_faculty` view, and after a roster refresh if you want to confirm the Finder still agrees with the database, run:

``` sh
RENV_CONFIG_AUTOLOADER_ENABLED=FALSE Rscript tests/test_faculty_finder.R
```

The check compares the Finder's filters and displayed columns with independent SQL queries, first on the working database (read-only) and then on a temporary copy with synthetic people for cases the real roster lacks: a joint appointment, extra centers, and a person with no records. It also checks the missing-database, out-of-date-schema, and locked-database states, and that no database message advises a rebuild. It prints `ALL CHECKS PASSED`, or lists each failure and exits with an error. It takes about a minute and does not modify the Dropbox data or the working database. When a planned change alters filter or column behavior, update the test's expectations in the same change.

## Troubleshooting

If the loader reports that the database is locked, close other DuckDB connections and retry. If a roster row cannot be matched to a person, check the `given_name` and `family_name` spelling against the same CSV. If the database must be recovered, restore a verified database backup to the external location described above. A fresh build from the roster does not recover existing person identifiers or status history.

If a query of `v_current_faculty` (or the Faculty Finder) fails with an error mentioning the ICU extension or `CURRENT_DATE`, the locked `duckdb` package needs DuckDB's ICU extension to evaluate the current-record views. Install it once per machine from an R session in the project folder, then retry:

``` r
renv::load()
con <- DBI::dbConnect(duckdb::duckdb())
DBI::dbExecute(con, "INSTALL icu")
DBI::dbDisconnect(con, shutdown = TRUE)
```