# =============================================================================
# R/migrate_create_fall_2026_roster.R
# One-time migration: create the first semester roster file,
# data/roster/2026-3-fall.csv, from the October 2026 roster CSV and the
# working DuckDB database.
#
# Why both sources (task note "Rebuild the HC Faculty Database
# Infrastructure", 2026-11-28):
# - The roster CSV (data/raw/faculty_roster_clean.csv) holds the appointment
#   rows Brad edits.
# - The database holds the person_id each person has had since the original
#   load, and a few values the CSV left blank because a blank never erased a
#   known database value. Copying both keeps identities stable and loses no
#   known value.
# - Only rows with is_active = TRUE are kept. On 2026-11-28 Brad decided that
#   being listed means being faculty that term. The eight is_active = FALSE
#   people are all on the Inactive_Retired sheet of the Dean's office position
#   roster (Box, HC All Faculty Staff Position Roster.xlsx) and none is on its
#   HC Faculty sheet, so they left before fall 2026.
#
# Safety: the database is opened read-only, the source CSV is only read, and
# the new file is written only after it passes validation and matches the
# database's current-faculty view exactly. An existing output file is never
# overwritten. The database was backed up to Dropbox Backups/ on 2026-11-28
# (Faculty Database Backup 2026-11-28 104108, byte-identical to the working
# file) before this script ran.
# =============================================================================

source("R/semester_roster.R")

roster_path <- file.path("data", "raw", "faculty_roster_clean.csv")
database_path <- file.path("db", "faculty.duckdb")
output_path <- file.path("data", "roster", "2026-3-fall.csv")

if (file.exists(output_path)) stop(output_path, " already exists; it will not be overwritten.")
if (!file.exists(roster_path) || !file.exists(database_path)) stop("The roster CSV or the working database is missing.")

# --- Read the October 2026 roster --------------------------------------------
# All columns as text, trimmed, blanks as NA: the same reading rules as
# read_roster() in the retired R/roster_helpers.R.
old_roster <- readr::read_csv(roster_path, col_types = readr::cols(.default = "c"),
                              na = c("", "NA"), show_col_types = FALSE) |>
  dplyr::mutate(dplyr::across(dplyr::everything(), ~ dplyr::na_if(trimws(.x), "")))
if (anyNA(old_roster$is_active)) stop("Every row needs is_active before migration.")
current_rows <- dplyr::filter(old_roster, toupper(is_active) == "TRUE")
message("Roster rows: ", nrow(old_roster), "; kept as fall 2026 faculty: ", nrow(current_rows),
        "; left out (is_active FALSE): ", nrow(old_roster) - nrow(current_rows))

# --- Read identities and current values from the database (read-only) --------
con <- DBI::dbConnect(duckdb::duckdb(database_path, read_only = TRUE))
people <- DBI::dbGetQuery(con, "SELECT person_id, lower(trim(first_name)) AS first_key,
                                lower(trim(last_name)) AS last_key FROM people WHERE is_active IS TRUE")
db_tenure <- DBI::dbGetQuery(con, "SELECT person_id, unit_code, unit_name AS db_unit_name, track AS db_track FROM v_current_tenure")
db_grad <- DBI::dbGetQuery(con, "SELECT person_id, is_graduate_faculty AS db_grad FROM v_current_grad_faculty")
db_current <- DBI::dbGetQuery(con, "SELECT person_id, first_name, last_name, unit_code, unit_name, track,
  is_graduate_faculty, center_code, center_name, is_primary_center_affiliation FROM v_current_faculty")
DBI::dbDisconnect(con, shutdown = TRUE)

if (anyDuplicated(people[c("first_key", "last_key")])) stop("Duplicate names among active people in the database.")
if (anyDuplicated(db_grad$person_id)) stop("More than one current graduate status for a person.")

# --- Attach person_id by name -------------------------------------------------
# Name matching is how the loaders linked roster rows to people, so it links
# the same people here. Every kept row must match exactly one database person.
matched <- current_rows |>
  dplyr::mutate(first_key = tolower(given_name), last_key = tolower(family_name)) |>
  dplyr::left_join(people, by = c("first_key", "last_key"), relationship = "many-to-one")
if (anyNA(matched$person_id)) {
  stop("No database person for: ", paste(matched$full_name[is.na(matched$person_id)], collapse = "; "))
}

# --- Fill blanks from the database ------------------------------------------
# Unit name and track belong to one appointment (person and unit); graduate
# status belongs to the person. A CSV value is never replaced, only a blank.
filled <- matched |>
  dplyr::left_join(db_tenure, by = c("person_id", "unit_code"), relationship = "one-to-one") |>
  dplyr::left_join(db_grad, by = "person_id", relationship = "many-to-one") |>
  dplyr::mutate(db_grad = dplyr::if_else(is.na(db_grad), NA_character_, toupper(as.character(db_grad))))

fill_log <- dplyr::bind_rows(
  dplyr::filter(filled, is.na(unit_name) & !is.na(db_unit_name)) |> dplyr::transmute(full_name, field = "unit_name", value = db_unit_name),
  dplyr::filter(filled, is.na(track) & !is.na(db_track)) |> dplyr::transmute(full_name, field = "track", value = db_track),
  dplyr::filter(filled, is.na(is_graduate_faculty) & !is.na(db_grad)) |> dplyr::transmute(full_name, field = "is_graduate_faculty", value = db_grad)
)
# Disagreements should not exist, because the loaders copied every CSV value
# into the database. Any found are reported and the CSV value is kept.
disagreements <- dplyr::bind_rows(
  dplyr::filter(filled, !is.na(unit_name) & !is.na(db_unit_name) & unit_name != db_unit_name) |> dplyr::transmute(full_name, field = "unit_name", csv = unit_name, database = db_unit_name),
  dplyr::filter(filled, !is.na(track) & !is.na(db_track) & track != db_track) |> dplyr::transmute(full_name, field = "track", csv = track, database = db_track),
  dplyr::filter(filled, !is.na(is_graduate_faculty) & !is.na(db_grad) & toupper(is_graduate_faculty) != db_grad) |> dplyr::transmute(full_name, field = "is_graduate_faculty", csv = is_graduate_faculty, database = db_grad)
)

semester <- filled |>
  dplyr::mutate(
    unit_name = dplyr::coalesce(unit_name, db_unit_name),
    track = dplyr::coalesce(track, db_track),
    is_graduate_faculty = toupper(dplyr::coalesce(is_graduate_faculty, db_grad)),
    is_primary = toupper(is_primary)
  ) |>
  dplyr::arrange(tolower(family_name), tolower(given_name), unit_code) |>
  dplyr::select(dplyr::all_of(semester_roster_columns))

# --- Validate and compare before writing -------------------------------------
# Write to a temporary file, read it back through the same reader the Finder
# uses, and require its current-faculty table to equal the database view.
draft_path <- tempfile(fileext = ".csv")
readr::write_csv(semester, draft_path, na = "")
draft <- read_semester_roster(draft_path)

normalize <- function(x) {
  x <- as.data.frame(x, stringsAsFactors = FALSE)[c("person_id", "first_name", "last_name", "unit_code", "unit_name",
                                                    "track", "is_graduate_faculty", "center_code", "center_name",
                                                    "is_primary_center_affiliation")]
  x <- x[do.call(order, unname(lapply(x, function(column) ifelse(is.na(column), "", as.character(column))))), , drop = FALSE]
  rownames(x) <- NULL
  x
}
from_file <- normalize(build_current_faculty(draft))
from_database <- normalize(db_current)
if (!isTRUE(all.equal(from_file, from_database, check.attributes = FALSE))) {
  print(all.equal(from_file, from_database, check.attributes = FALSE))
  stop("The new file does not match the database's current-faculty view; nothing was written.")
}

dir.create(dirname(output_path), showWarnings = FALSE)
if (!file.copy(draft_path, output_path, overwrite = FALSE)) stop("Could not write ", output_path)

message("Wrote ", output_path, ": ", nrow(semester), " rows, ", length(unique(semester$person_id)), " people.")
message("Matches v_current_faculty exactly (", nrow(from_database), " view rows).")
message("Blanks filled from the database: ", nrow(fill_log))
if (nrow(fill_log)) print(as.data.frame(fill_log))
message("CSV and database disagreements (CSV kept): ", nrow(disagreements))
if (nrow(disagreements)) print(as.data.frame(disagreements))
