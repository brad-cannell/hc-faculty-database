# Handoff: Faculty Finder fails on second machine / multi-machine database access

- Date: 2026-11-12
- Status: Open — waiting on Brad's decision (see [Decision needed](#decision-needed))
- Machine where the problem appeared: `TCUDTFGVWWML` (works fine on Brad's laptop)
- Nothing in the repo or file system was changed during this session except creating this file.

## Symptom

Running `app/app.R` on `TCUDTFGVWWML` shows:

> The local database could not be read. Close any other database viewer or loader session, then follow the rebuild steps in GUIDE.md before relaunching the Faculty Finder.

The R console shows the real reason: `Faculty Finder database read failed: The local database file is missing.`

## Diagnosis

This machine was never set up for the project's local (non-Git) pieces. Git synced the code only.

| Expected (per GUIDE.md "Where the data lives") | State on `TCUDTFGVWWML` |
| --- | --- |
| `db` symlink in repo → `~/Library/Application Support/hc_kpis/db` | Missing |
| `~/Library/Application Support/hc_kpis/db/faculty.duckdb` | Missing (folder never created here) |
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

## Decision needed

How often will loaders run, and from which machine(s)?

### Option 1 — Single writer (laptop), read-only snapshot here (recommended if refreshes are infrequent)

1. On the laptop: close R and any DB viewer, copy `faculty.duckdb` to Dropbox `Backups/` (existing backup practice).
2. On `TCUDTFGVWWML`: copy that snapshot into `~/Library/Application Support/hc_kpis/db/` (refuse to overwrite), create the `db` and `data` symlinks per GUIDE.md, verify read-only (row counts, hash).
3. Re-copy after each laptop roster refresh. Never run loaders on `TCUDTFGVWWML`.

Variant: use the Finder only on the laptop (zero setup). Or restore the 2026-09-30 backup here if it is confirmed current.

### Option 2 — Both machines can run loaders (choose one approach)

- **A. `.duckdb` file in Dropbox, one machine at a time.** Cheapest, but DuckDB's lock is local only; Dropbox can sync a half-written file or WAL or create conflicted copies, and nothing would warn. Reverses GUIDE.md's deliberate move out of Dropbox. Not recommended.
- **B. Canonical data as exported files in Dropbox; local `.duckdb` is a disposable cache (recommended if both must write).** Loader workflow becomes: `IMPORT DATABASE` from the Dropbox export → run loaders → `EXPORT DATABASE` back to Dropbox. Needs a small wrapper script plus a guard that refuses to export if the Dropbox copy changed since import (prevents one machine overwriting the other). Conflicts show up as visible, diffable conflicted copies, not silent corruption.
- **C. Hosted database (MotherDuck, or Postgres on a TCU server).** True concurrent access; small code change for MotherDuck (`duckdb("md:...")`). Requires an account/server and credentials, and places faculty personnel data (tenure status) with a third party — check TCU data policy first. Likely overkill for one user on two machines.

## Separate small follow-up (not started)

`read_current_faculty()` in `app/app.R` returns `database_error` for both a missing file and a locked/unreadable file, and the UI message tells the user to "follow the rebuild steps." Suggested change: a distinct "database file is missing on this machine — see GUIDE.md setup" message, and remove the rebuild advice. `tests/test_faculty_finder.R` already checks the missing-database status (`"database_error"`), so that test would need updating too.

## To resume

1. Decide Option 1 vs. Option 2 (and which approach, if Option 2).
2. Tell Claude the choice; for Option 1, first put a fresh laptop snapshot in Dropbox `Backups/`.
3. Optionally request the app error-message follow-up.
