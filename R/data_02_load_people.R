# Update identities and activity status from the roster CSV. The approved name
# change keeps all references to the same person_id.
#
# Activity status comes from the roster's is_active column (Brad's 2026-11-26
# decision to keep departures in data instead of a list in this script):
#   TRUE  = current faculty.
#   FALSE = no longer current faculty. Keep the row; do not delete it.
#   blank = not reviewed. An existing person keeps the status already recorded,
#           and a new person is stored with unknown status.
# Deleting a row never marks anyone inactive, because absence from the roster
# is not evidence of a departure (Brad's October 2026 roster-review decision).
# No appointment end dates are assigned here; is_active records that someone
# left, not when.
source("R/roster_helpers.R")

with_roster_db(function(con) {
  # Name uniqueness is checked here because DuckDB's secondary name index
  # prevents renaming a person with existing foreign-key references.
  duplicates <- DBI::dbGetQuery(con, "SELECT lower(trim(first_name)), lower(trim(last_name))
    FROM people GROUP BY 1, 2 HAVING count(*) > 1")
  if (nrow(duplicates)) stop("Duplicate normalized names in people; resolve before loading.")
  raw <- read_roster("data/raw/faculty_roster_clean.csv")
  if (!"is_active" %in% names(raw)) {
    stop("The roster needs an is_active column; use TRUE, FALSE, or blank.")
  }
  # A joint appointee has one row per unit. distinct() collapses those rows
  # only when the name spelling and is_active agree, so a remaining duplicate
  # means the rows disagree and file order must not pick the winner.
  people <- raw |>
    dplyr::transmute(first_name = given_name, last_name = family_name,
                    first_key = tolower(given_name), last_key = tolower(family_name),
                    is_active = roster_boolean(is_active, "is_active")) |>
    dplyr::distinct()
  if (anyDuplicated(people[c("first_key", "last_key")])) {
    stop("Different spellings or is_active values for the same person in the roster; review before loading.")
  }

  # Brad approved this surname change in the October 2026 roster review.
  # Fail if both identities already exist rather than merging unrelated rows.
  if (any(people$first_key == "alison" & people$last_key == "hoyer")) {
    if (any(people$first_key == "alison" & people$last_key == "prahl")) {
      stop("Roster contains both Alison Prahl and Alison Hoyer; resolve the duplicate first.")
    }
    aliases <- DBI::dbGetQuery(con, "SELECT person_id, lower(last_name) AS surname FROM people
      WHERE lower(trim(first_name)) = 'alison' AND lower(trim(last_name)) IN ('prahl', 'hoyer')")
    if (nrow(aliases) > 1L) stop("Both Alison Prahl and Alison Hoyer exist; resolve identity first.")
    DBI::dbExecute(con, "UPDATE people SET last_name = 'Hoyer'
      WHERE lower(trim(first_name)) = 'alison' AND lower(trim(last_name)) = 'prahl'")
  }

  # Match by normalized names only for unchanged identities. No deletion or
  # blanket inactivity update is applied to people missing from this CSV.
  for (i in seq_len(nrow(people))) {
    row <- people[i, ]
    existing <- DBI::dbGetQuery(con, "SELECT person_id FROM people
      WHERE lower(trim(first_name)) = ? AND lower(trim(last_name)) = ?",
      params = list(row$first_key, row$last_key))
    if (nrow(existing) > 1L) stop("Duplicate normalized names in people.")
    if (nrow(existing) == 1L) {
      # COALESCE keeps the recorded status when the roster cell is blank, the
      # same rule the appointment loaders apply to other blank fields.
      DBI::dbExecute(con, "UPDATE people SET first_name = ?, last_name = ?,
        is_active = COALESCE(CAST(? AS BOOLEAN), is_active) WHERE person_id = ?",
        params = list(row$first_name, row$last_name, row$is_active, existing$person_id))
    } else {
      DBI::dbExecute(con, "INSERT INTO people (person_id, first_name, last_name, is_active)
        VALUES (?, ?, ?, CAST(? AS BOOLEAN))",
        params = list(uuid::UUIDgenerate(), row$first_name, row$last_name, row$is_active))
    }
  }

  # People with unknown status are excluded from the current-faculty views, so
  # name them here; otherwise a blank is_active cell would hide someone silently.
  unreviewed <- DBI::dbGetQuery(con, "SELECT first_name, last_name FROM people
    WHERE is_active IS NULL ORDER BY last_name, first_name")
  if (nrow(unreviewed)) {
    message("Activity status not reviewed (excluded from current faculty): ",
            paste(unreviewed$first_name, unreviewed$last_name, collapse = "; "))
  }
  message("People loaded; IDs retained and activity status taken from is_active.")
})
