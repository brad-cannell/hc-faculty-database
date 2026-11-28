# Handoff: Faculty Finder fails on second machine / multi-machine database access

- Date: 2026-11-12
- Status: Decided 2026-11-27; setup not started (see [Decision](#decision-2026-11-27))
- Machine where the problem appeared: `TCUDTFGVWWML` (works fine on Brad's laptop)
- Nothing in the repo or file system was changed during this session except creating this file.

## Decision (2026-11-27)

Brad chose Option 2, so both machines can run loaders. It uses a variant of approach B: the exported database files live in a **private Git data repository** instead of Dropbox. This public `hc_kpis` repository must never hold data; its history was checked on 2026-11-27 and contains no data files.

Refresh workflow, run on either machine:

1. Pull the data repository.
2. Rebuild the local `.duckdb` file from the exported files (`IMPORT DATABASE`). The local file is a disposable copy.
3. Run the loaders.
4. Export (`EXPORT DATABASE`), commit, and push.

Never merge two loader runs. If a push is refused because the other machine pushed first, discard the local run and redo it after pulling. A text merge of two runs can succeed and still be wrong, for example by keeping two different `person_id` values for one new hire. A small wrapper script will run these steps and refuse to export when the pull brought in changes the local database was not rebuilt from.

Why Git over Dropbox: Git refuses a push when the other machine pushed first, which approach B would otherwise need a custom guard for; each refresh becomes a reviewable, reversible commit; and Brad already works in Git. Dropbox exports remain the fallback if TCU policy rules out holding this data on GitHub.

Open before setup: confirm TCU allows the data in a private GitHub repository, and whether it should live in a TCU GitHub organization rather than Brad's personal account. Do the planned repository rename first, so both repositories are named once.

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

## Options considered

The options below were written on 2026-11-12, before the decision above.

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

## Separate small follow-up (done)

Completed in commit `f57e593`: the app now shows a separate message when the database file is missing, pointing to the new-computer setup instead of a rebuild. The original description follows.

`read_current_faculty()` in `app/app.R` returns `database_error` for both a missing file and a locked/unreadable file, and the UI message tells the user to "follow the rebuild steps." Suggested change: a distinct "database file is missing on this machine — see GUIDE.md setup" message, and remove the rebuild advice. `tests/test_faculty_finder.R` already checks the missing-database status (`"database_error"`), so that test would need updating too.

## To resume

1. Confirm the TCU data policy question in [Decision](#decision-2026-11-27).
2. Rename this repository.
3. Create the private data repository and the wrapper script, then make the first export from the laptop after a fresh backup.
4. Update `GUIDE.md` and `README.md` for the new refresh workflow and new-computer setup.
5. Set up `TCUDTFGVWWML` from the data repository, check that its records match the laptop's, and run one refresh from it.
