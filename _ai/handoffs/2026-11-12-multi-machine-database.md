# Handoff: Faculty Finder fails on second machine / multi-machine database access

- Date: 2026-11-12
- Status: Implemented on the laptop 2026-11-28; Mac Studio setup and check remain (see [Implemented](#implemented-2026-11-28))
- Machine where the problem appeared: `TCUDTFGVWWML` (works fine on Brad's laptop)
- Nothing in the repo or file system was changed during this session except creating this file.

## Implemented (2026-11-28)

- Open decisions settled by Brad: being listed in a semester file means being faculty that term, so the files have no `is_active` column; file names are `<year>-<term number>-<term>.csv` (1 spring, 2 summer, 3 fall) in Dropbox `Data/roster/`, with no summer files; new hires get a `person_id` from `new_person_id()`, and no separate name-linking log is kept because the `person_id` in each file is the link.
- `Data/roster/2026-3-fall.csv` was created by `R/migrate_create_fall_2026_roster.R`: 121 people, every `person_id` carried over from the database, and an exact match with `v_current_faculty`. The eight `is_active = FALSE` people were left out; all are on the Inactive_Retired sheet of the Dean's office position roster and none is on its HC Faculty sheet.
- The Faculty Finder reads the latest semester file through `R/semester_roster.R`; `R/check_semester_roster.R` checks a file and compares it with the previous semester. The loader scripts, SQL, and loader tests were removed from the repository.
- Final database backup: Dropbox `Backups/Faculty Database Backup 2026-11-28 104108/db/faculty.duckdb`, byte-identical to the working file when the migration ran.
- Remaining: set up the Mac Studio (`renv::restore()` and the `data` link only) and confirm it shows the same 121 people; then delete the laptop's local database file and `db` link.

## Decision (2026-11-28)

Brad chose to keep the roster data only in CSV files in the existing Dropbox data folder, one roster file per semester, with no database file to sync. This replaces the 2026-11-27 choice of a private Git data repository, which would have meant maintaining a second GitHub repository. The public `hc-faculty-database` repository (named `hc_kpis` until 2026-11-28) still must never hold data; its history was checked on 2026-11-27 and contains no data files.

How it works:

1. Each semester file lists that term's faculty appointments in today's roster columns, plus a `person_id` that never changes, so people can be followed across semesters.
2. The current semester's file is the one Brad edits. At the start of each semester, copy the last file under the new semester's name and make that term's changes. Past semester files are records of what was true and can be corrected with ordinary edits.
3. The Faculty Finder reads the latest semester file, checks it with the validation rules the loaders use now, and builds its tables in memory each time it starts. Either machine can use it once Dropbox has synced.
4. KPI work, such as publications by track over time, reads all the semester files.

Why this design:

- Promotion and tenure take effect once a year at the same time, and hires and departures almost always happen at a semester boundary, so a file per semester captures what was true each term.
- The database never stored when a fact was true. `recorded_on` is the load date, `valid_from` and `valid_to` are always blank, and history starts in October 2026. A read-only check on 2026-11-28 found that the history rows are mostly leftovers from the October schema migration and from blanks being filled in, and that no tenure track has changed.
- Plain CSV files sync safely through Dropbox, and a conflict shows up as a small, readable conflicted copy. A `.duckdb` file in Dropbox was rejected because DuckDB's lock cannot see the other machine and Dropbox cannot merge two versions of a binary file.
- Also considered on 2026-11-28: making this repository private and keeping the data in it, and rebuilding the database from dated roster snapshots.

Open decisions:

- What it means when someone is missing from a semester file. Either being listed means being faculty that term, with a check that lists everyone in the previous file who is missing from the new one, or each file keeps the `is_active` column. This revisits the October 2026 rule that absence from the roster is not evidence of a departure.
- Semester file names that sort in date order (for example, `2026-3-fall.csv`), and whether summer terms need files.
- How semesters map to KPI years. This belongs with the KPI definitions, not here.

Earlier semesters can be added later from HR, Provost, or Watermark records if KPI trends from before fall 2026 are needed.

## Symptom

Running `app/app.R` on `TCUDTFGVWWML` shows:

> The local database could not be read. Close any other database viewer or loader session, then follow the rebuild steps in GUIDE.md before relaunching the Faculty Finder.

The R console shows the real reason: `Faculty Finder database read failed: The local database file is missing.`

## Diagnosis

This machine was never set up for the project's local (non-Git) pieces. Git synced the code only.

| Expected (per GUIDE.md "Where the data lives") | State on `TCUDTFGVWWML` |
| --- | --- |
| `db` symlink in repo → `~/Library/Application Support/hc-faculty-database/db` | Missing |
| `~/Library/Application Support/hc-faculty-database/db/faculty.duckdb` | Missing (folder never created here) |
| `data` symlink in repo → `~/Library/CloudStorage/Dropbox/ADR Admin/HC Faculty Database/Data` | Missing (Dropbox target exists and is fine) |

The working database lives only on the laptop, intentionally outside Dropbox. Both symlinks are git-ignored (`/db`, `/data` in `.gitignore`), so a fresh pull never includes them.

Available copies of the database:

- Laptop working copy (current; authoritative).
- Dropbox backup: `ADR Admin/HC Faculty Database/Backups/Faculty Database Backup 2026-09-30 192805/db/faculty.duckdb` — verified, with hash and restore procedure in `Restore and Verification.txt` in the same folder. May be stale if loaders ran after 2026-09-30 (e.g., testing the 2026-10-18 loader rework, commit `d9bce39`).

## Why the database can't simply be duplicated across machines

The database accumulates state the roster CSV cannot reproduce:

- New people get random IDs: `uuid::UUIDgenerate()` in `R/data_02_load_people.R` (around line 58).
- Status history rows are stamped `recorded_on = Sys.Date()` in `R/roster_helpers.R` (around line 114).

If both machines run loaders against separate copies, the same new hire gets different `person_id`s and histories diverge with no way to merge. GUIDE.md and the backup notes also warn never to rebuild from CSV, because that regenerates IDs and loses history. **The app's error message ("follow the rebuild steps") points the wrong way for this situation.**

## Options considered

The options below were written on 2026-11-12, before the decision above. The decision replaces all of them, because the database file itself goes away.

How often will loaders run, and from which machine(s)?

### Option 1 — Single writer (laptop), read-only snapshot here (recommended if refreshes are infrequent)

1. On the laptop: close R and any DB viewer, copy `faculty.duckdb` to Dropbox `Backups/` (existing backup practice).
2. On `TCUDTFGVWWML`: copy that snapshot into `~/Library/Application Support/hc-faculty-database/db/` (refuse to overwrite), create the `db` and `data` symlinks per GUIDE.md, verify read-only (row counts, hash).
3. Re-copy after each laptop roster refresh. Never run loaders on `TCUDTFGVWWML`.

Variant: use the Finder only on the laptop (zero setup). Or restore the 2026-09-30 backup here if it is confirmed current.

### Option 2 — Both machines can run loaders (choose one approach)

- **A. `.duckdb` file in Dropbox, one machine at a time.** Cheapest, but DuckDB's lock is local only; Dropbox can sync a half-written file or WAL or create conflicted copies, and nothing would warn. Reverses GUIDE.md's deliberate move out of Dropbox. Not recommended.
- **B. Canonical data as exported files in Dropbox; local `.duckdb` is a disposable cache (recommended if both must write).** Loader workflow becomes: `IMPORT DATABASE` from the Dropbox export → run loaders → `EXPORT DATABASE` back to Dropbox. Needs a small wrapper script plus a guard that refuses to export if the Dropbox copy changed since import (prevents one machine overwriting the other). Conflicts show up as visible, diffable conflicted copies, not silent corruption.
- **C. Hosted database (MotherDuck, or Postgres on a TCU server).** True concurrent access; small code change for MotherDuck (`duckdb("md:...")`). Requires an account/server and credentials, and places faculty personnel data (tenure status) with a third party — check TCU data policy first. Likely overkill for one user on two machines.

## Separate small follow-up (done)

Completed in commit `f57e593`: the app now shows a separate message when the database file is missing, pointing to the new-computer setup instead of a rebuild. The original description follows.

`read_current_faculty()` in `app/app.R` returns `database_error` for both a missing file and a locked/unreadable file, and the UI message tells the user to "follow the rebuild steps." Suggested change: a distinct "database file is missing on this machine — see GUIDE.md setup" message, and remove the rebuild advice. `tests/test_faculty_finder.R` already checks the missing-database status (`"database_error"`), so that test would need updating too.

## To resume

1. Settle the open decisions in [Decision](#decision-2026-11-28).
2. Rename this repository.
3. Back up the laptop's working database to Dropbox `Backups/`, then create the current semester's file from it: add a `person_id` column copied from the database, and fill CSV blanks where the database holds a known value.
4. Change the Faculty Finder to read the latest semester file and build its tables in memory instead of opening `faculty.duckdb`.
5. Update the tests, `GUIDE.md`, and `README.md` for the semester-file workflow and the new-computer setup, which needs only the Dropbox `data` link.
6. Set up `TCUDTFGVWWML`, open the Faculty Finder, and check that it shows the same faculty records as the laptop.
7. Decide what to do with the local database file and the loader scripts, keeping a final database backup in Dropbox `Backups/`.
