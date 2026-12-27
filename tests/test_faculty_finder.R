# =============================================================================
# tests/test_faculty_finder.R
# Verifies the Faculty Finder's filter and display logic against UI_SPEC.md,
# and the semester roster rules in R/semester_roster.R.
#
# The app's R functions are compared with independently written DuckDB SQL run
# over the same semester file loaded into an in-memory database: first the
# real latest file in data/roster (only read), then a disposable copy that adds
# synthetic people for cases the real roster does not contain: a joint
# appointment, extra centers (one without a name), and a person with no
# appointment, graduate-faculty, or center values. It also checks the roster
# rules (validation, latest-file choice, semester comparison) and the app's
# missing-roster and invalid-roster states. It never writes to Dropbox.
# =============================================================================

required_packages <- c("DBI", "duckdb", "shiny", "DT", "htmlwidgets", "dplyr", "purrr", "readr", "tibble", "uuid")
missing_packages <- required_packages[!vapply(required_packages, requireNamespace, logical(1), quietly = TRUE)]

if (length(missing_packages) > 0) {
  stop("Install the required packages before running this test: ", paste(missing_packages, collapse = ", "))
}

# Locate the project from the test file rather than relying on the caller's
# working directory.
file_argument <- grep("^--file=", commandArgs(trailingOnly = FALSE), value = TRUE)
test_file <- if (length(file_argument) == 1L) {
  sub("^--file=", "", file_argument)
} else {
  file.path(getwd(), "tests", "test_faculty_finder.R")
}
test_file <- normalizePath(test_file, mustWork = TRUE)
project_dir <- normalizePath(file.path(dirname(test_file), ".."), mustWork = TRUE)
setwd(project_dir)

# An explicit override lets the same checks run against another roster folder.
test_roster_dir <- Sys.getenv("HC_TEST_ROSTER_DIR", file.path(project_dir, "data", "roster"))

# Load the app's function definitions without starting Shiny: evaluate every
# top-level expression in app/app.R except the final shinyApp() call. This also
# sources R/semester_roster.R.
app_expressions <- parse("app/app.R")
for (expression in app_expressions[-length(app_expressions)]) eval(expression, globalenv())

real_files <- list_semester_files(test_roster_dir)
if (nrow(real_files) == 0L) {
  stop("No semester roster file in ", test_roster_dir, ". Check the data link and Dropbox sync.")
}
real_latest <- real_files$path[nrow(real_files)]

# Disposable files live in R's session temporary folder, which R removes when
# the session ends.
scratch <- tempfile("hc-faculty-finder-")
dir.create(scratch)

failures <- character()
check <- function(ok, label) {
  if (!isTRUE(ok)) failures <<- c(failures, label)
  invisible(ok)
}

# Write a roster tibble as a semester file, with blanks as empty cells.
write_roster <- function(roster, dir, file) {
  dir.create(dir, recursive = TRUE, showWarnings = FALSE)
  readr::write_csv(roster, file.path(dir, file), na = "")
  invisible(file.path(dir, file))
}
read_text_roster <- function(path) {
  readr::read_csv(path, col_types = readr::cols(.default = "c"), na = "", show_col_types = FALSE)
}

# Independent SQL version of the current-faculty table. It is written from
# the rules in R/semester_roster.R's documentation, not from its code: one row
# per person x appointment x center, and a center on any row is person-level.
load_sql_roster <- function(csv_path) {
  con <- DBI::dbConnect(duckdb::duckdb())
  DBI::dbExecute(con, sprintf("CREATE TABLE r AS SELECT * FROM read_csv(%s, all_varchar = true, header = true)",
                              paste0("'", gsub("'", "''", csv_path), "'")))
  DBI::dbExecute(con, "CREATE VIEW people AS
    SELECT DISTINCT person_id, given_name AS first_name, family_name AS last_name FROM r")
  DBI::dbExecute(con, "CREATE VIEW v_current_faculty AS
    SELECT p.person_id, p.first_name, p.last_name, t.unit_code, t.unit_name, t.track,
           g.is_graduate_faculty, c.center_code, c.center_name
    FROM people p
    LEFT JOIN (SELECT DISTINCT person_id, unit_code, unit_name, track FROM r) t USING (person_id)
    LEFT JOIN (SELECT DISTINCT person_id, CAST(upper(is_graduate_faculty) AS BOOLEAN) AS is_graduate_faculty FROM r) g USING (person_id)
    LEFT JOIN (SELECT DISTINCT person_id, center_code, center_name FROM r WHERE center_code IS NOT NULL) c USING (person_id)")
  con
}

# SQL for the displayed unit label; mirrors the rule in UI_SPEC.md, written
# separately from display_unit().
unit_label_sql <- "CASE
  WHEN nullif(unit_name, '') IS NOT NULL AND nullif(unit_code, '') IS NOT NULL THEN unit_name || ' (' || unit_code || ')'
  WHEN nullif(unit_name, '') IS NOT NULL THEN unit_name
  WHEN nullif(unit_code, '') IS NOT NULL THEN unit_code
  ELSE 'Not recorded' END"

sql_quote <- function(x) paste0("'", gsub("'", "''", x), "'")
sql_in <- function(x) paste(sql_quote(x), collapse = ", ")

# Independent person-set query for one filter combination.
sql_people <- function(con, q, units, tracks, grad, center) {
  where <- "TRUE"
  q <- tolower(trimws(q))
  if (nzchar(q)) {
    where <- paste0(where, " AND strpos(lower(first_name || ' ' || last_name || ' ' || last_name || ', ' || first_name), ", sql_quote(q), ") > 0")
  }
  if (length(units)) where <- paste0(where, " AND (", unit_label_sql, ") IN (", sql_in(units), ")")
  if (length(tracks)) where <- paste0(where, " AND track IN (", sql_in(tracks), ")")

  grad_having <- switch(grad,
    "Yes" = "bool_or(is_graduate_faculty)",
    "No" = "count(is_graduate_faculty) > 0 AND NOT bool_or(is_graduate_faculty)",
    "Not recorded" = "count(is_graduate_faculty) = 0",
    NULL
  )
  if (!is.null(grad_having)) {
    where <- paste0(where, " AND person_id IN (SELECT person_id FROM v_current_faculty GROUP BY person_id HAVING ", grad_having, ")")
  }

  affiliated <- "SELECT person_id FROM v_current_faculty WHERE nullif(center_code, '') IS NOT NULL"
  if (identical(center, ".any")) where <- paste0(where, " AND person_id IN (", affiliated, ")")
  if (identical(center, ".none")) where <- paste0(where, " AND person_id NOT IN (", affiliated, ")")
  # An empty control imposes no restriction. A subquery across all units
  # independently checks the union of named centers for each person.
  if (length(center) && !any(center %in% c(".any", ".none"))) {
    where <- paste0(where, " AND person_id IN (SELECT person_id FROM v_current_faculty WHERE center_code IN (", sql_in(center), "))")
  }

  sort(DBI::dbGetQuery(con, paste("SELECT DISTINCT person_id FROM v_current_faculty WHERE", where))$person_id)
}

app_people <- function(data, q, units, tracks, grad, center) {
  sort(filter_people(data, q, units, tracks, grad, center)$person_id)
}

# Run the full comparison suite against the latest file in one roster folder.
verify_roster <- function(roster_dir, label) {
  state <- read_current_faculty(roster_dir)
  check(identical(state$status, "ready"), paste(label, "loads"))
  if (!identical(state$status, "ready")) {
    cat(label, "did not load:", state$detail, "\n")
    return(NULL)
  }
  data <- state$data
  files <- list_semester_files(roster_dir)
  con <- load_sql_roster(files$path[nrow(files)])
  on.exit(DBI::dbDisconnect(con, shutdown = TRUE))

  # The app's appointment-level table versus the SQL view, row for row.
  sql_rows <- DBI::dbGetQuery(con, "SELECT * FROM v_current_faculty")
  key <- function(x) {
    columns <- lapply(x[names(sql_rows)], function(v) ifelse(is.na(v), "<NA>", as.character(v)))
    sort(do.call(paste, c(unname(columns), sep = "|")))
  }
  check(identical(key(data), key(sql_rows)), paste(label, "current-faculty rows"))

  # Filter choices built by the app versus SQL.
  sql_units <- sort(DBI::dbGetQuery(con, paste("SELECT DISTINCT", unit_label_sql, "AS u FROM v_current_faculty"))$u)
  app_units <- sort(unique(vapply(seq_len(nrow(data)), function(i) display_unit(data$unit_name[[i]], data$unit_code[[i]]), "")))
  check(identical(sql_units, app_units), paste(label, "unit choices"))
  tracks <- sort(DBI::dbGetQuery(con, "SELECT DISTINCT track FROM v_current_faculty WHERE track IS NOT NULL")$track)

  sql_centers <- DBI::dbGetQuery(con, "SELECT center_code, any_value(nullif(center_name, '')) AS center_name
    FROM v_current_faculty WHERE nullif(center_code, '') IS NOT NULL GROUP BY center_code
    ORDER BY center_code <> 'CND', center_code")
  expected_labels <- c("Any center or institute", "No center or institute",
    ifelse(is.na(sql_centers$center_name), sql_centers$center_code, paste0(sql_centers$center_name, " (", sql_centers$center_code, ")")))
  choices <- center_choices(data)
  check(identical(unname(names(choices)), expected_labels), paste(label, "center choice labels and order"))
  check(identical(unname(choices), c(".any", ".none", sql_centers$center_code)), paste(label, "center choice values"))
  centers <- unname(choices)

  # Every single filter value, every unit x track pair, then random combinations.
  # Reuse the full roster just as the app does. Each filtered row must point
  # back to its original person even after other names drop out of the list.
  roster <- summarize_people(data)
  n <- 0
  compare <- function(q = "", u = character(), t = character(), g = "All", c = character()) {
    n <<- n + 1
    filtered <- filter_people(data, q, u, t, g, c, person_summary = roster)
    profiles <- display_people(filtered, roster$person_id)
    expected <- sql_people(con, q, u, t, g, c)
    ok <- identical(sort(roster$person_id[profiles$key]), expected) &&
      identical(filtered$person_id, roster$person_id[profiles$key])
    check(ok, sprintf("%s filter q='%s' units=[%s] tracks=[%s] grad=%s centers=[%s]", label, q, paste(u, collapse = "|"), paste(t, collapse = "|"), g, paste(c, collapse = "|")))
  }
  compare()
  for (u in sql_units) compare(u = u)
  for (t in tracks) compare(t = t)
  for (u in sql_units) for (t in tracks) compare(u = u, t = t)
  for (g in c("Yes", "No", "Not recorded")) compare(g = g)
  for (c in centers) compare(c = c)
  # Shiny reports NULL after clearing the last choice. Also exercise
  # combined selections when the current semester has multiple centers.
  compare(c = NULL)
  if (nrow(sql_centers) > 1L) {
    compare(c = sql_centers$center_code)
    for (u in sql_units) compare(u = u, c = sql_centers$center_code[1:2])
  }
  names_all <- tolower(c(data$first_name, data$last_name))
  for (q in c("a", "RIV", "  ann ", "rivera, ", "zzzz", paste(data$first_name[1], data$last_name[1]))) compare(q = q)

  set.seed(20260925)
  for (i in 1:300) {
    name <- sample(names_all, 1)
    start <- sample(seq_len(max(1, nchar(name) - 2)), 1)
    q <- if (runif(1) < 0.5) "" else substr(name, start, start + 2)
    compare(
      q = q,
      u = sample(sql_units, sample(0:2, 1)),
      t = sample(tracks, sample(0:2, 1)),
      g = sample(c("All", "Yes", "No", "Not recorded"), 1),
      c = sample(centers, 1)
    )
  }

  # Displayed fields versus SQL, person by person.
  people <- filter_people(data, "", character(), character(), "All", NULL)
  sql_display <- DBI::dbGetQuery(con, paste0("
    WITH pairs AS (
      SELECT DISTINCT person_id, ", unit_label_sql, " AS unit, coalesce(nullif(track, ''), 'Not recorded') AS track
      FROM v_current_faculty),
    ctr AS (
      SELECT person_id, string_agg(DISTINCT center_code, '; ' ORDER BY center_code <> 'CND', center_code) AS centers
      FROM v_current_faculty WHERE nullif(center_code, '') IS NOT NULL GROUP BY person_id),
    grad AS (
      SELECT person_id, CASE WHEN count(is_graduate_faculty) = 0 THEN 'Not recorded'
        WHEN bool_or(is_graduate_faculty) THEN 'Yes' ELSE 'No' END AS graduate_status
      FROM v_current_faculty GROUP BY person_id)
    SELECT p.person_id, p.last_name, p.first_name,
      string_agg(pairs.unit, chr(10) ORDER BY pairs.unit, pairs.track) AS units,
      string_agg(pairs.track, chr(10) ORDER BY pairs.unit, pairs.track) AS tracks,
      any_value(grad.graduate_status) AS graduate_status,
      coalesce(any_value(ctr.centers), 'None') AS centers
    FROM people p JOIN pairs USING (person_id) JOIN grad USING (person_id) LEFT JOIN ctr USING (person_id)
    GROUP BY ALL"))
  cols <- c("person_id", "last_name", "first_name", "units", "tracks", "graduate_status", "centers")
  a <- people[order(people$person_id), cols]; rownames(a) <- NULL
  s <- sql_display[order(sql_display$person_id), cols]; rownames(s) <- NULL
  check(identical(nrow(a), nrow(s)), paste(label, "person count"))
  for (col in cols[-1]) check(identical(a[[col]], s[[col]]), paste(label, "display column", col))

  # Default order: last name, then first name.
  sql_order <- DBI::dbGetQuery(con, "SELECT DISTINCT person_id, lower(last_name) l, lower(first_name) f FROM v_current_faculty ORDER BY l, f")$person_id
  check(identical(people$person_id, sql_order), paste(label, "default sort order"))

  # Check the two views against the same SQL-verified roster without printing
  # personal data or saving a copy of the table.
  profiles <- display_people(people, people$person_id)
  grid <- table_rows(profiles)
  check(identical(grid$sort_order, profiles$key), paste(label, "shared profile and table order"))
  check(identical(grid$Unit, profiles$units) && identical(grid$Track, profiles$tracks) &&
          identical(grid$`Graduate faculty`, profiles$graduate_status) &&
          identical(grid$`Centers and institutes`, profiles$centers), paste(label, "shared appointment details"))
  check(!"person_id" %in% c(names(profiles), names(grid)), paste(label, "source IDs excluded"))
  check(nrow(table_rows(profiles[0, ])) == 0L, paste(label, "empty results clear both modes"))

  cat(sprintf("%s: %d people, %d filter comparisons\n", label, nrow(people), n))
  data
}

live_data <- verify_roster(test_roster_dir, "live")

# --- Synthetic roster ---------------------------------------------------------
# A copy of the real latest file plus three synthetic people. The joint
# appointment reuses the real NURS and SOWO unit names so its labels match the
# unit choices built from real data.
real_roster <- read_text_roster(real_latest)
units <- dplyr::distinct(dplyr::filter(real_roster, unit_code %in% c("NURS", "SOWO")), unit_code, unit_name)
units <- units[!duplicated(units$unit_code), ]
units <- units[order(units$unit_code), ]
if (nrow(units) != 2L) stop("The synthetic checks need NURS and SOWO rows in the real roster.")
unit_name_for <- function(code) units$unit_name[units$unit_code == code]

synthetic_rows <- tibble::tribble(
  ~person_id, ~full_name, ~given_name, ~family_name, ~track, ~is_graduate_faculty, ~unit_code, ~unit_name, ~center_code, ~center_name, ~is_primary,
  "syn-1", "Zed Aajoint", "Zed", "Aajoint", "Professional Practice", "TRUE", "SOWO", unit_name_for("SOWO"), "ZZI", "Zeta Test Institute", "FALSE",
  "syn-1", "Zed Aajoint", "Zed", "Aajoint", "Tenured", "TRUE", "NURS", unit_name_for("NURS"), "CND", "Center for Neurodegenerative Disease", "FALSE",
  "syn-2", "Amy Aacenter", "Amy", "Aacenter", "Tenure-Track", "FALSE", "NURS", unit_name_for("NURS"), "ABC", NA, "FALSE",
  "syn-3", "Nora Aanorecords", "Nora", "Aanorecords", NA, NA, NA, NA, NA, NA, NA
)
synthetic_dir <- file.path(scratch, "synthetic")
write_roster(dplyr::bind_rows(real_roster, synthetic_rows), synthetic_dir, basename(real_latest))
syn_data <- verify_roster(synthetic_dir, "synthetic")

# Specific expectations the generic comparison cannot express.
syn_people <- filter_people(syn_data, "", character(), character(), "All", NULL)
joint <- syn_people[syn_people$person_id == "syn-1", ]
check(nrow(joint) == 1, "joint appointment is one row")
check(identical(joint$units, paste(sprintf("%s (%s)", units$unit_name, units$unit_code), collapse = "\n")), "joint units: one line each, NURS first")
check(identical(joint$tracks, "Tenured\nProfessional Practice"), "joint tracks align with units")
check(identical(joint$centers, "CND; ZZI"), "joint person centers CND first")
check(identical(syn_people$centers[syn_people$person_id == "syn-2"], "ABC"), "unnamed center shown by code")
none_row <- syn_people[syn_people$person_id == "syn-3", ]
check(identical(c(none_row$units, none_row$tracks, none_row$graduate_status, none_row$centers), c("Not recorded", "Not recorded", "Not recorded", "None")), "person with no records")
nurs <- sprintf("%s (%s)", unit_name_for("NURS"), "NURS")
check(!"syn-1" %in% filter_people(syn_data, "", nurs, "Professional Practice", "All", NULL)$person_id, "same-appointment rule excludes NURS x Professional Practice")
check("syn-1" %in% filter_people(syn_data, "", nurs, "Tenured", "All", "ZZI")$person_id, "NURS x Tenured x ZZI finds joint person")
check(identical(unname(names(center_choices(syn_data)))[3:5], c("Center for Neurodegenerative Disease (CND)", "ABC", "Zeta Test Institute (ZZI)")), "synthetic dropdown order")

# Restrict these assertions to fictional people so they stay deterministic
# as the live roster gains new affiliations and people change units.
example_data <- dplyr::filter(syn_data, person_id %in% synthetic_rows$person_id)
either <- filter_people(example_data, "", nurs, NULL, "All", c("ABC", "ZZI"))
check(identical(sort(either$person_id), c("syn-1", "syn-2")), "either named center matches across units")
check(identical(either$centers[either$person_id == "syn-1"], "CND; ZZI"), "unselected affiliation remains visible")
both <- filter_people(example_data, "", NULL, NULL, "All", c("CND", "ZZI"))
check(identical(both$person_id, "syn-1"), "two matching centers count once")
check(identical(app_people(example_data, "", NULL, NULL, "All", ".none"), "syn-3"), "no recorded affiliation")
check(identical(app_people(example_data, "", NULL, NULL, "All", ".any"), c("syn-1", "syn-2")), "any recorded affiliation")

# Even though the file validator flags identical names, exercise them in
# memory to ensure buttons are bound by internal identity, never by name.
same_name <- summarize_people(example_data) |>
  dplyr::mutate(first_name = "Pat", last_name = "A & B")
reversed <- display_people(same_name[2:1, ], same_name$person_id)
buttons <- table_rows(reversed)$Profile
check(identical(reversed$key, c(2L, 1L)), "same names retain distinct keys after reordering")
check(grepl('data-key="2"', buttons[1], fixed = TRUE) &&
        grepl('data-key="1"', buttons[2], fixed = TRUE), "buttons retain the right person")
check(all(grepl('aria-label="View Profile for Pat A &amp; B"', buttons, fixed = TRUE)),
      "profile actions have escaped accessible names")

# --- Roster validation --------------------------------------------------------
# Each case breaks one rule in a copy of the synthetic roster and expects
# read_semester_roster() to name it.
base_roster <- dplyr::bind_rows(real_roster, synthetic_rows)
expect_invalid <- function(roster, pattern, label) {
  path <- write_roster(roster, file.path(scratch, "invalid"), "2026-3-fall.csv")
  result <- tryCatch({ read_semester_roster(path); "no error" }, error = conditionMessage)
  check(grepl(pattern, result, fixed = TRUE), paste("validation:", label, "->", result))
}
expect_invalid(dplyr::mutate(base_roster, track = dplyr::if_else(person_id == "syn-2", "Tenure Track", track)), "track must be", "unknown track")
expect_invalid(dplyr::mutate(base_roster, person_id = dplyr::if_else(person_id == "syn-3", NA, person_id)), "person_id is blank", "blank person_id")
expect_invalid(dplyr::mutate(base_roster, is_active = "TRUE"), "remove is_active", "leftover is_active column")
expect_invalid(dplyr::select(base_roster, -unit_name), "missing columns: unit_name", "missing column")
expect_invalid(dplyr::mutate(base_roster, is_graduate_faculty = dplyr::if_else(person_id == "syn-1" & unit_code == "SOWO", "FALSE", is_graduate_faculty)), "disagree on is_graduate_faculty", "joint rows disagree")
expect_invalid(dplyr::mutate(base_roster, unit_code = dplyr::if_else(person_id == "syn-1", "NURS", unit_code)), "two rows for the same unit_code", "duplicate unit")
expect_invalid(dplyr::mutate(base_roster, given_name = dplyr::if_else(person_id == "syn-1" & unit_code == "SOWO", "Zack", given_name)), "same person_id has more than one name", "ID with two names")
expect_invalid(dplyr::mutate(base_roster, person_id = dplyr::if_else(person_id == "syn-1" & unit_code == "SOWO", "syn-9", person_id)), "same name has more than one person_id", "name with two IDs")
expect_invalid(dplyr::mutate(base_roster, is_primary = dplyr::if_else(person_id == "syn-2", NA, is_primary)), "needs is_primary", "center without is_primary")
expect_invalid(dplyr::mutate(base_roster, is_graduate_faculty = dplyr::if_else(person_id == "syn-2", "yes", is_graduate_faculty)), "must be TRUE, FALSE, or blank", "bad boolean")
expect_invalid(base_roster[0, ], "no rows", "empty file")

# --- Latest-file choice and app states ---------------------------------------
# The Finder must read the latest semester by name, ignore other CSV files
# such as Dropbox conflicted copies, and refuse a name whose term number and
# term disagree.
order_dir <- file.path(scratch, "order")
write_roster(base_roster, order_dir, "2026-3-fall.csv")
write_roster(dplyr::filter(base_roster, person_id != "syn-3"), order_dir, "2027-1-spring.csv")
write_roster(base_roster[0, ], order_dir, "2027-1-spring (Brad's conflicted copy).csv")
order_state <- read_current_faculty(order_dir)
check(identical(order_state$source_file, "2027-1-spring.csv"), "latest semester file is read")
check(identical(order_state$term, "Spring 2027"), "visible term reflects the loaded semester")
check(!"syn-3" %in% order_state$data$person_id, "latest file contents are used")
check(identical(unrecognized_roster_files(order_dir), "2027-1-spring (Brad's conflicted copy).csv"), "conflicted copy is reported, not read")

mismatch_dir <- file.path(scratch, "mismatch")
write_roster(base_roster, mismatch_dir, "2026-1-fall.csv")
check(identical(read_current_faculty(mismatch_dir)$status, "roster_invalid"), "mismatched term number is invalid")

check(identical(read_current_faculty(file.path(scratch, "no-such-folder"))$status, "roster_missing"), "missing roster folder")
dir.create(file.path(scratch, "empty"))
check(identical(read_current_faculty(file.path(scratch, "empty"))$status, "roster_missing"), "folder without semester files")
invalid_state <- read_current_faculty(file.path(scratch, "invalid"))
check(identical(invalid_state$status, "roster_invalid") && grepl("no rows", invalid_state$detail), "invalid roster status carries the problem")
check(!identical(roster_missing_message, roster_invalid_message), "missing and invalid messages differ")

# --- Semester comparison ------------------------------------------------------
# syn-3 leaves, syn-2 is renamed, a new hire is added, and a retyped row gives
# syn-1's name a new ID, which should be flagged as a possible duplicate.
previous <- read_semester_roster(write_roster(base_roster, file.path(scratch, "compare"), "2026-3-fall.csv"))
next_roster <- base_roster |>
  dplyr::filter(person_id != "syn-3") |>
  dplyr::mutate(family_name = dplyr::if_else(person_id == "syn-2", "Aanewname", family_name),
                person_id = dplyr::if_else(person_id == "syn-1", "syn-1-retyped", person_id)) |>
  dplyr::bind_rows(tibble::tibble(person_id = new_person_id(), full_name = "Pat Aanewhire", given_name = "Pat",
                                  family_name = "Aanewhire", unit_code = "NURS", unit_name = unit_name_for("NURS"), is_primary = "FALSE"))
changes <- compare_semester_rosters(previous, read_semester_roster(write_roster(next_roster, file.path(scratch, "compare"), "2027-1-spring.csv")))
check(setequal(changes$left$person_id, c("syn-1", "syn-3")), "left lists missing person_ids")
check(identical(changes$renamed$family_name_after, "Aanewname"), "rename detected by person_id")
check(setequal(changes$added$given_name, c("Pat", "Zed")), "added lists new person_ids")
check(identical(changes$possible_duplicates$person_id, "syn-1-retyped"), "new ID for an existing name is flagged")
check(grepl("^[0-9a-f-]{36}$", new_person_id()), "new_person_id() returns a UUID")

unlink(scratch, recursive = TRUE, force = TRUE)

# Exit non-zero on failure so the result is unambiguous from the shell.
if (length(failures)) {
  cat("FAILURES (", length(failures), "):\n", paste("-", head(failures, 40), collapse = "\n"), "\n", sep = "")
  quit(status = 1)
}
cat("ALL CHECKS PASSED\n")
