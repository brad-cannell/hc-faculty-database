# =============================================================================
# R/semester_roster.R
# Read, check, and compare the per-semester faculty roster files.
#
# Brad's 2026-11-28 decision (task note "Rebuild the HC Faculty Database
# Infrastructure"; _ai/handoffs/2026-11-12-multi-machine-database.md):
# the roster lives only in CSV files in the Dropbox Data/roster/ folder, one
# file per semester, with no database file. Each file lists that term's
# faculty appointments, one row per appointment, plus a person_id that never
# changes. Being listed in a semester file means being faculty that term, so
# the files have no is_active column.
#
# The Faculty Finder (app/app.R), the roster check (R/check_semester_roster.R),
# and the tests all source this file, so every reader applies the same rules.
# =============================================================================

# Columns every semester file must have, in the order new files are written.
# These are the October 2026 roster columns without is_active, plus person_id.
semester_roster_columns <- c(
  "person_id", "full_name", "given_name", "family_name", "track",
  "is_graduate_faculty", "unit_code", "unit_name", "center_code",
  "center_name", "is_primary"
)

# The tenure tracks the database's CHECK constraint allowed (sql/01_people.sql
# before retirement). A different real category should be raised with Brad,
# not forced into one of these.
allowed_tracks <- c("Tenured", "Tenure-Track", "Professional Practice")

# Semester file names sort in date order: year, term number, term name, as in
# 2026-3-fall.csv. Brad agreed on 2026-11-28 that summer terms do not get files
# because appointments change at the fall and spring boundaries; the pattern
# still accepts 2-summer so an occasional summer file would sort correctly.
semester_file_pattern <- "^([0-9]{4})-([123])-(spring|summer|fall)\\.csv$"
semester_term_numbers <- c(spring = "1", summer = "2", fall = "3")

#' List semester roster files in date order
#'
#' @param roster_dir Folder holding the semester files (`data/roster`).
#' @return A tibble with `path`, `file`, `year`, and `term`, oldest first.
#'   Empty when the folder is missing or has no semester files.
#' @details Only names matching `semester_file_pattern` count, so a Dropbox
#'   conflicted copy or a scratch file is never read as the latest semester.
#'   `unrecognized_roster_files()` reports those files instead.
list_semester_files <- function(roster_dir) {
  files <- if (dir.exists(roster_dir)) list.files(roster_dir) else character()
  files <- sort(files[grepl(semester_file_pattern, files)])
  info <- tibble::tibble(
    path = file.path(roster_dir, files),
    file = files,
    year = as.integer(sub(semester_file_pattern, "\\1", files)),
    term_number = sub(semester_file_pattern, "\\2", files),
    term = sub(semester_file_pattern, "\\3", files)
  )

  # A name like 2026-1-fall.csv would sort before 2026-2-summer.csv even though
  # fall is later, so a mismatched term number is an error rather than a guess.
  mismatched <- info$file[semester_term_numbers[info$term] != info$term_number]
  if (length(mismatched)) {
    stop("Semester file names must use 1-spring, 2-summer, or 3-fall: ",
         paste(mismatched, collapse = ", "), call. = FALSE)
  }
  dplyr::select(info, path, file, year, term)
}

#' Find CSV files in the roster folder that are not semester files
#'
#' @param roster_dir Folder holding the semester files.
#' @return File names, such as Dropbox conflicted copies, that readers ignore.
unrecognized_roster_files <- function(roster_dir) {
  if (!dir.exists(roster_dir)) return(character())
  files <- list.files(roster_dir, pattern = "\\.csv$", ignore.case = TRUE)
  files[!grepl(semester_file_pattern, files)]
}

#' Parse a TRUE/FALSE/blank column without turning blank into FALSE
#'
#' @param x Character values from the CSV.
#' @return A logical vector; blank stays NA (unknown), as in the loaders.
parse_roster_boolean <- function(x) {
  as.logical(toupper(x))
}

#' Read and validate one semester roster file
#'
#' @param path Path to a semester CSV.
#' @return A tibble with one row per appointment; boolean columns are logical.
#' @details Applies the rules the October 2026 loaders enforced
#'   (R/roster_helpers.R and R/data_0*_load_*.R before retirement):
#'   names are required; blanks mean unknown; track must be an allowed value;
#'   booleans are TRUE, FALSE, or blank; a joint appointee's rows must agree on
#'   graduate-faculty status; a new center affiliation needs is_primary. It
#'   adds the person_id rules this design needs: every row has one, one ID has
#'   one name, and one name has one ID within a file. Every problem is listed
#'   in a single error so the file can be fixed in one pass.
read_semester_roster <- function(path) {
  roster <- readr::read_csv(path, col_types = readr::cols(.default = "c"),
                            na = c("", "NA"), show_col_types = FALSE,
                            progress = FALSE)
  roster <- dplyr::mutate(roster, dplyr::across(dplyr::everything(),
                                                ~ dplyr::na_if(trimws(.x), "")))

  # Column problems make the row checks meaningless, so report them first.
  missing_columns <- setdiff(semester_roster_columns, names(roster))
  extra_columns <- setdiff(names(roster), semester_roster_columns)
  column_problems <- c(
    if (length(missing_columns)) paste("missing columns:", paste(missing_columns, collapse = ", ")),
    # is_active is called out because copying an old roster would bring it in.
    if (length(extra_columns)) paste("unexpected columns:", paste(extra_columns, collapse = ", "),
                                     if ("is_active" %in% extra_columns) "(being listed means current faculty; remove is_active)")
  )
  if (length(column_problems)) {
    stop(basename(path), ": ", paste(column_problems, collapse = "; "), call. = FALSE)
  }

  # CSV line numbers, counting the header as line 1, so problems can be found
  # in a spreadsheet or text editor.
  line <- seq_len(nrow(roster)) + 1L
  problems <- character()
  flag <- function(bad, text) {
    if (any(bad, na.rm = TRUE)) {
      problems <<- c(problems, paste0(text, " (line ", paste(line[which(bad)], collapse = ", "), ")"))
    }
  }

  if (nrow(roster) == 0L) problems <- c(problems, "the file has no rows")
  flag(is.na(roster$person_id), "person_id is blank; create one with new_person_id()")
  flag(is.na(roster$given_name) | is.na(roster$family_name), "given_name and family_name are required")
  flag(!is.na(roster$track) & !roster$track %in% allowed_tracks,
       paste("track must be", paste(allowed_tracks, collapse = ", "), "or blank"))
  for (field in c("is_graduate_faculty", "is_primary")) {
    flag(!is.na(roster[[field]]) & !toupper(roster[[field]]) %in% c("TRUE", "FALSE"),
         paste(field, "must be TRUE, FALSE, or blank"))
  }
  # The center loader refused to invent a primary role for a new affiliation.
  flag(!is.na(roster$center_code) & is.na(roster$is_primary),
       "a center affiliation needs is_primary set to TRUE or FALSE")
  # The October 2026 roster puts is_primary = FALSE on rows with no center, so
  # only a center name or a TRUE primary flag without a center is an error.
  flag(is.na(roster$center_code) & (!is.na(roster$center_name) | toupper(roster$is_primary) %in% "TRUE"),
       "center_name or is_primary = TRUE is filled in without a center_code")

  # Identity rules. Names are compared case-insensitively, as the loaders did.
  name_key <- tolower(paste(roster$given_name, roster$family_name))
  ids_per_name <- tapply(roster$person_id, name_key, function(x) length(unique(stats::na.omit(x))))
  names_per_id <- tapply(name_key, roster$person_id, function(x) length(unique(x)))
  flag(name_key %in% names(ids_per_name)[ids_per_name > 1L],
       "the same name has more than one person_id")
  flag(roster$person_id %in% names(names_per_id)[names_per_id > 1L],
       "the same person_id has more than one name")

  # A joint appointee has one row per unit; file order must never decide
  # which of two conflicting values is true.
  grad_values_per_id <- tapply(roster$is_graduate_faculty, roster$person_id,
                               function(x) length(unique(toupper(x))))
  flag(roster$person_id %in% names(grad_values_per_id)[grad_values_per_id > 1L],
       "a person's rows disagree on is_graduate_faculty")
  flag(duplicated(roster[c("person_id", "unit_code")]) |
         duplicated(roster[c("person_id", "unit_code")], fromLast = TRUE),
       "a person has two rows for the same unit_code")
  center_rows <- dplyr::filter(dplyr::mutate(roster, line = line), !is.na(center_code))
  center_conflicts <- center_rows |>
    dplyr::distinct(person_id, center_code, center_name, is_primary = toupper(is_primary), .keep_all = TRUE) |>
    dplyr::filter(duplicated(paste(person_id, center_code)))
  if (nrow(center_conflicts)) {
    problems <- c(problems, paste0("a person's rows disagree on center_name or is_primary for the same center (line ",
                                   paste(center_conflicts$line, collapse = ", "), ")"))
  }

  if (length(problems)) {
    stop(basename(path), ": ", paste(problems, collapse = "; "), call. = FALSE)
  }

  dplyr::mutate(roster,
                is_graduate_faculty = parse_roster_boolean(is_graduate_faculty),
                is_primary = parse_roster_boolean(is_primary))
}

#' Build the Finder's current-faculty table from a validated semester roster
#'
#' @param roster A tibble returned by `read_semester_roster()`.
#' @return A data frame with the columns and row shape of the retired
#'   `v_current_faculty` view: person_id, first_name, last_name, unit_code,
#'   unit_name, track, is_graduate_faculty, center_code, center_name, and
#'   is_primary_center_affiliation.
#' @details The view joined each person's appointments, graduate status, and
#'   center affiliations, so a person with two units and two centers produced
#'   four rows. Reproducing that shape keeps app/app.R's filter and display
#'   logic unchanged. A center on any of a person's rows is a person-level
#'   affiliation, as it was in the center_affiliations table.
build_current_faculty <- function(roster) {
  people <- dplyr::distinct(roster, person_id, first_name = given_name, last_name = family_name)
  appointments <- dplyr::distinct(roster, person_id, unit_code, unit_name, track)
  graduate <- dplyr::distinct(roster, person_id, is_graduate_faculty)
  centers <- roster |>
    dplyr::filter(!is.na(center_code)) |>
    dplyr::distinct(person_id, center_code, center_name, is_primary_center_affiliation = is_primary)

  people |>
    dplyr::left_join(appointments, by = "person_id", relationship = "one-to-many") |>
    dplyr::left_join(graduate, by = "person_id", relationship = "many-to-one") |>
    dplyr::left_join(centers, by = "person_id", relationship = "many-to-many") |>
    as.data.frame(stringsAsFactors = FALSE)
}

#' Compare two semester rosters person by person
#'
#' @param previous A validated roster for the earlier semester.
#' @param current A validated roster for the later semester.
#' @return A list of tibbles: `left` (in previous, not in current), `added`
#'   (new person_id), `renamed` (same person_id, different name), and
#'   `possible_duplicates` (a new person_id whose name was in the previous file).
#' @details Because being listed means being faculty that term, everyone in
#'   `left` is recorded as having left at the semester boundary; Brad reviews
#'   the list to confirm none was dropped by mistake. The person_id in each
#'   file is the link between semesters, so a name change needs no separate
#'   log: it shows up here as `renamed`.
compare_semester_rosters <- function(previous, current) {
  people <- function(roster) {
    dplyr::distinct(roster, person_id, given_name, family_name) |>
      dplyr::mutate(name_key = tolower(paste(given_name, family_name)))
  }
  before <- people(previous)
  after <- people(current)

  renamed <- dplyr::inner_join(before, after, by = "person_id", suffix = c("_before", "_after")) |>
    dplyr::filter(name_key_before != name_key_after |
                    given_name_before != given_name_after | family_name_before != family_name_after) |>
    dplyr::select(person_id, given_name_before, family_name_before, given_name_after, family_name_after)
  added <- dplyr::anti_join(after, before, by = "person_id")

  list(
    left = dplyr::select(dplyr::anti_join(before, after, by = "person_id"), person_id, given_name, family_name),
    added = dplyr::select(added, person_id, given_name, family_name),
    renamed = renamed,
    possible_duplicates = dplyr::select(dplyr::filter(added, name_key %in% before$name_key),
                                        person_id, given_name, family_name)
  )
}

#' Create a person_id for a new hire
#'
#' @return A new random identifier to paste into the semester file.
#' @details Use it once per new person, then copy the same ID into every
#'   later semester file. Never create a new ID for someone already listed.
new_person_id <- function() {
  uuid::UUIDgenerate()
}
