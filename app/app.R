# Harris College Faculty Finder -------------------------------------------------
#
# The Finder is intentionally a local, read-only interface. Editing the current
# semester roster file in Dropbox remains the only approved route for changing
# faculty data. Since 2026-11-28 the app reads the latest semester file and
# builds its tables in memory each time it starts, so there is no database
# file to set up, lock, or sync (task note "Rebuild the HC Faculty Database
# Infrastructure").

#' Locate the repository root for the local Finder.
#'
#' @return A normalized project-directory path.
#' @details The lookup supports launching Shiny from either the repository root
#'   or the `app/` directory without exposing a machine-specific path in the UI.
find_project_root <- function() {
  candidate_paths <- unique(normalizePath(c(getwd(), file.path(getwd(), "..")), mustWork = FALSE))
  project_path <- candidate_paths[file.exists(file.path(candidate_paths, "renv.lock"))]

  if (length(project_path) > 0L) {
    return(project_path[[1L]])
  }

  candidate_paths[[1L]]
}

# An empty selection includes everyone. Reserve two values for the mutually
# exclusive affiliation options so they cannot be mistaken for named centers.
center_filter_any <- ".any"
center_filter_none <- ".none"

# On-screen messages for the two roster failures. They are separate because
# the fixes differ: no semester file usually means this computer is not set up
# yet or Dropbox has not finished syncing, while an invalid file needs an edit.
# Kept as constants so tests/test_faculty_finder.R can check the wording.
roster_missing_message <- "No semester roster file was found in data/roster on this computer. Check that Dropbox has finished syncing and that the project's data link exists (GUIDE.md, \"Set up a new computer\"), then relaunch the Faculty Finder."
roster_invalid_message <- "The latest semester roster file has a problem, so no faculty are shown. Fix the file in Dropbox using the roster rules in GUIDE.md, then relaunch the Faculty Finder:"

#' Read current Finder data from the latest semester roster file.
#'
#' @param roster_dir Folder holding the semester files (`data/roster`).
#' @return A list with a status and, on success, current-faculty data and the
#'   file name it came from. On an invalid file, `detail` lists every problem.
#' @details Reading and validation live in R/semester_roster.R, shared with
#'   R/check_semester_roster.R, so the Finder and the check apply one set of
#'   rules. The file is only read; nothing is written.
read_current_faculty <- function(roster_dir) {
  semester_files <- tryCatch(list_semester_files(roster_dir), error = function(error) error)

  if (inherits(semester_files, "error")) {
    return(list(status = "roster_invalid", detail = conditionMessage(semester_files)))
  }

  if (nrow(semester_files) == 0L) {
    return(list(status = "roster_missing", detail = paste("No semester roster files in", roster_dir)))
  }

  latest <- semester_files[nrow(semester_files), ]

  tryCatch(
    list(
      status = "ready",
      data = build_current_faculty(read_semester_roster(latest$path)),
      source_file = latest$file,
      term = paste(tools::toTitleCase(latest$term), latest$year)
    ),
    error = function(error) list(status = "roster_invalid", detail = conditionMessage(error))
  )
}

#' Format a visible unit label without exposing person identifiers.
#'
#' @param unit_name Current unit name.
#' @param unit_code Current unit code.
#' @return A readable unit label.
#' @details Unit codes distinguish similarly named units while person IDs stay
#'   hidden from the interface.
display_unit <- function(unit_name, unit_code) {
  has_name <- !is.na(unit_name) && nzchar(unit_name)
  has_code <- !is.na(unit_code) && nzchar(unit_code)

  if (has_name && has_code) {
    return(sprintf("%s (%s)", unit_name, unit_code))
  }

  if (has_name) {
    return(unit_name)
  }

  if (has_code) {
    return(unit_code)
  }

  "Not recorded"
}

#' Order center codes for display: CND first, then alphabetically.
#'
#' @param center_codes Center codes, possibly with duplicates or missing values.
#' @return Unique, non-missing center codes in display order.
#' @details UI_SPEC.md lists CND first because it is the affiliation Brad
#'   checks most often; every other center follows alphabetically so newly
#'   loaded centers have a predictable place.
order_center_codes <- function(center_codes) {
  center_codes <- unique(center_codes[!is.na(center_codes) & nzchar(center_codes)])
  c(intersect("CND", center_codes), sort(setdiff(center_codes, "CND")))
}

#' Build the Center or institute dropdown choices from current data.
#'
#' @param current_faculty Appointment-level current-faculty data.
#' @return A named character vector: labels are shown, values are filtered on.
#' @details Choices come from the current `center_code` values, so a center
#'   added to the semester roster appears without an app change (UI_SPEC.md).
center_choices <- function(current_faculty) {
  center_codes <- order_center_codes(current_faculty$center_code)

  center_labels <- vapply(center_codes, function(code) {
    names_for_code <- current_faculty$center_name[!is.na(current_faculty$center_code) & current_faculty$center_code == code]
    names_for_code <- names_for_code[!is.na(names_for_code) & nzchar(names_for_code)]

    if (length(names_for_code) == 0L) {
      return(code)
    }

    sprintf("%s (%s)", names_for_code[[1L]], code)
  }, character(1))

  c(
    stats::setNames(
      c(center_filter_any, center_filter_none),
      c("Any center or institute", "No center or institute")
    ),
    stats::setNames(center_codes, center_labels)
  )
}

#' Aggregate current source rows to one Finder row per person.
#'
#' @param current_faculty Appointment-level current-faculty data.
#' @return A person-level data frame with display and filter fields.
#' @details Valid joint appointments and center affiliations can create several
#'   joined rows, so aggregation prevents those data from looking like
#'   duplicate people.
summarize_people <- function(current_faculty) {
  person_ids <- unique(current_faculty$person_id)

  person_rows <- lapply(person_ids, function(person_id) {
    person_data <- current_faculty[current_faculty$person_id == person_id, , drop = FALSE]
    first_name <- person_data$first_name[[1L]]
    last_name <- person_data$last_name[[1L]]

    # Center affiliations multiply the joined rows, so reduce to distinct
    # unit-and-track pairs before display. Unit and Track are shown in separate
    # columns, one pair per line, so both vectors keep the same order.
    appointments <- unique(data.frame(
      unit = vapply(
        seq_len(nrow(person_data)),
        function(index) display_unit(person_data$unit_name[[index]], person_data$unit_code[[index]]),
        character(1)
      ),
      track = ifelse(is.na(person_data$track) | !nzchar(person_data$track), "Not recorded", person_data$track),
      stringsAsFactors = FALSE
    ))
    appointments <- appointments[order(appointments$unit, appointments$track), , drop = FALSE]

    graduate_values <- as.logical(person_data$is_graduate_faculty)
    graduate_values <- graduate_values[!is.na(graduate_values)]
    graduate_status <- if (length(graduate_values) == 0L) {
      "Not recorded"
    } else if (any(graduate_values)) {
      "Yes"
    } else {
      "No"
    }

    center_codes <- order_center_codes(person_data$center_code)

    data.frame(
      person_id = person_id,
      last_name = last_name,
      first_name = first_name,
      search_name = tolower(sprintf("%s %s %s, %s", first_name, last_name, last_name, first_name)),
      # Newline-separated so the browser table can show one pair per line while
      # still escaping the text (see the multi-line CSS class in the UI).
      units = paste(appointments$unit, collapse = "\n"),
      tracks = paste(appointments$track, collapse = "\n"),
      graduate_status = graduate_status,
      centers = if (length(center_codes) == 0L) "None" else paste(center_codes, collapse = "; "),
      sort_last = tolower(last_name),
      sort_first = tolower(first_name),
      stringsAsFactors = FALSE
    )
  })

  # UI_SPEC.md requires last name, then first name. Sorting the combined
  # "Last, First" text would place "Rivera Campos" before "Rivera", so the
  # names are compared as separate keys.
  summary <- do.call(rbind, person_rows)
  summary[order(summary$sort_last, summary$sort_first), , drop = FALSE]
}

#' Filter current faculty for the Finder.
#'
#' @param current_faculty Appointment-level current-faculty data.
#' @param name_query Optional case-insensitive partial name search.
#' @param selected_units Visible unit labels selected by the user.
#' @param selected_tracks Tenure tracks selected by the user.
#' @param graduate_filter Graduate-faculty control value.
#' @param center_filter Empty for all faculty, a vector of named center codes,
#'   or one general option (`center_filter_any` or `center_filter_none`).
#' @param person_summary Full alphabetical roster. The app builds it once at
#'   startup because filtering never changes which appointments are displayed.
#' @return A filtered person-level data frame.
#' @details Unit and Tenure Track are matched on the same current appointment,
#'   then every current appointment is shown for each accepted person. Center
#'   affiliation is a person-level property, so it is checked against all of
#'   the person's current rows rather than the unit-and-track matches.
filter_people <- function(current_faculty, name_query, selected_units, selected_tracks,
                          graduate_filter, center_filter,
                          person_summary = summarize_people(current_faculty)) {
  matched_appointments <- current_faculty

  if (nzchar(trimws(name_query))) {
    name_pattern <- tolower(trimws(name_query))
    person_summary <- person_summary[grepl(name_pattern, person_summary$search_name, fixed = TRUE), , drop = FALSE]
    matched_appointments <- matched_appointments[matched_appointments$person_id %in% person_summary$person_id, , drop = FALSE]
  }

  appointment_units <- vapply(
    seq_len(nrow(matched_appointments)),
    function(index) display_unit(matched_appointments$unit_name[[index]], matched_appointments$unit_code[[index]]),
    character(1)
  )

  if (length(selected_units) > 0L) {
    matched_appointments <- matched_appointments[appointment_units %in% selected_units, , drop = FALSE]
  }

  if (length(selected_tracks) > 0L) {
    matched_appointments <- matched_appointments[matched_appointments$track %in% selected_tracks, , drop = FALSE]
  }

  accepted_people <- unique(matched_appointments$person_id)
  person_summary <- person_summary[person_summary$person_id %in% accepted_people, , drop = FALSE]

  if (identical(graduate_filter, "Yes") || identical(graduate_filter, "No") || identical(graduate_filter, "Not recorded")) {
    person_summary <- person_summary[person_summary$graduate_status == graduate_filter, , drop = FALSE]
  }

  # UI_SPEC.md treats affiliations as person-level. Test against the full
  # roster so a match in another unit counts. Filter the existing summary by
  # membership so matching two centers cannot duplicate a person or hide an
  # unselected affiliation.
  if (length(center_filter) > 0L) {
    affiliations <- current_faculty |>
      dplyr::filter(!is.na(center_code), nzchar(center_code))

    if (identical(center_filter, center_filter_none)) {
      person_summary <- dplyr::anti_join(person_summary, affiliations, by = "person_id")
    } else {
      if (!identical(center_filter, center_filter_any)) {
        affiliations <- dplyr::filter(affiliations, center_code %in% .env$center_filter)
      }
      person_summary <- dplyr::semi_join(person_summary, affiliations, by = "person_id")
    }
  }

  person_summary
}

project_root <- find_project_root()
# The shared reader defines list_semester_files(), read_semester_roster(), and
# build_current_faculty(), which read_current_faculty() calls.
source(file.path(project_root, "R", "semester_roster.R"), local = FALSE)
roster_dir <- file.path(project_root, "data", "roster")

#' Prepare a common display model for Profiles and Table.
#'
#' @param people Filtered person summaries in alphabetical order.
#' @param roster_ids All person IDs in the session's original alphabetical order.
#' @return Display fields and a stable row number, with no source identifiers.
#' @details Row numbers are assigned against the entire roster. A name change
#'   in the search box or a new table sort must never redirect a Profile button.
display_people <- function(people, roster_ids) {
  people |>
    dplyr::transmute(
      key = match(person_id, roster_ids),
      first_name, last_name, units, tracks, graduate_status, centers
    )
}

#' Build the sortable roster with an accessible action in its first column.
#'
#' @param people Rows from display_people().
#' @return A data frame suitable for DT, including a hidden alphabetical rank.
#' @details htmltools escapes the name in the button label. DT escapes all
#'   other columns so roster text can be selected and copied safely.
table_rows <- function(people) {
  actions <- purrr::pmap_chr(
    people[c("key", "first_name", "last_name")],
    function(key, first_name, last_name) {
      as.character(shiny::tags$button(
        type = "button", class = "open-profile", `data-key` = key,
        `aria-label` = paste("View Profile for", first_name, last_name), "Profile"
      ))
    }
  )
  people |>
    dplyr::transmute(
      Profile = actions, `Last name` = last_name, `First name` = first_name,
      Unit = units, Track = tracks, `Graduate faculty` = graduate_status,
      `Centers and institutes` = centers, sort_order = key
    )
}

# Keep both panels mounted. Switching views should preserve the table page
# and scrolling, and leave the native appointment disclosure undisturbed.
ui <- shiny::fluidPage(
  shiny::tags$head(
    shiny::tags$title("Harris College Faculty Finder"),
    shiny::includeCSS(file.path(project_root, "app", "finder.css"))
  ),
  shiny::tags$header(
    shiny::div(class = "brand-mark", `aria-hidden` = "true", shiny::icon("users")),
    shiny::div(
      shiny::div(class = "college", "Harris College"),
      shiny::h1("Faculty Finder")
    ),
    shiny::textOutput("roster_term", inline = TRUE)
  ),
  shiny::tags$main(
    shiny::uiOutput("roster_status"),
    shiny::div(
      id = "finder", hidden = NA,
      shiny::tags$section(
        class = "filters panel-box", `aria-label` = "Search and filter the current roster",
        shiny::div(
          class = "tools",
          shiny::textInput("name_query", "Find faculty", placeholder = "First or last name"),
          shiny::selectizeInput("unit_filter", "Unit(s)", choices = character(), multiple = TRUE,
                                options = list(placeholder = "All units")),
          shiny::tags$button(
            type = "button", id = "more", `aria-expanded` = "false", `aria-controls` = "extra",
            shiny::icon("sliders"), "More filters", shiny::icon("chevron-down")
          ),
          shiny::actionButton("clear_filters", "Clear filters")
        ),
        shiny::div(
          id = "extra", hidden = NA,
          shiny::selectizeInput("track_filter", "Tenure track", choices = character(), multiple = TRUE,
                                options = list(placeholder = "All tracks")),
          shiny::selectInput("graduate_filter", "Graduate faculty",
                             choices = c("All", "Yes", "No", "Not recorded"), selectize = FALSE),
          # Resolve incompatible selections before Selectize sends the change to
          # Shiny. The newly added choice wins even when inserted between chips.
          # Remove silently from a copy so Shiny receives one coherent selection.
          shiny::selectizeInput(
            "center_filter", "Center or institute",
            choices = character(), multiple = TRUE,
            options = list(
              placeholder = "All affiliations",
              plugins = list("remove_button"),
              onItemAdd = I(sprintf(
                "function(value) {
                   const general = ['%s', '%s'];
                   this.items.slice().forEach(item => {
                     if (item !== value && (general.includes(value) || general.includes(item))) {
                       this.removeItem(item, true);
                     }
                   });
                 }",
                center_filter_any, center_filter_none
              ))
            )
          )
        ),
        shiny::div(id = "chips", role = "group", `aria-label` = "Active filters")
      ),
      shiny::div(
        class = "results-bar",
        shiny::div(id = "result_count", role = "status"),
        shiny::div(
          class = "modes", role = "group", `aria-label` = "Display mode",
          shiny::tags$button(type = "button", id = "profiles_mode", `aria-pressed` = "true",
                            `aria-controls` = "profiles", shiny::icon("address-card"), "Profiles"),
          shiny::tags$button(type = "button", id = "table_mode", `aria-pressed` = "false",
                            `aria-controls` = "table_view", shiny::icon("table"), "Table")
        )
      ),
      shiny::div(
        id = "empty", class = "panel-box", hidden = NA,
        shiny::p("No current faculty match these filters."),
        shiny::actionButton("clear_filters_empty", "Clear filters")
      ),
      shiny::div(
        id = "profiles",
        shiny::tags$section(
          id = "wide", class = "panel-box", `aria-labelledby` = "list_title",
          shiny::h2(id = "list_title", "Matching faculty"),
          shiny::div(id = "matches", role = "listbox", `aria-labelledby` = "list_title")
        ),
        shiny::div(
          id = "compact",
          shiny::selectizeInput("picker", "Matching faculty", choices = character(),
                                options = list(maxOptions = NULL, placeholder = "Choose a faculty member"))
        ),
        shiny::tags$article(
          class = "panel-box", `aria-labelledby` = "person",
          shiny::div(
            class = "identity",
            shiny::div(id = "initials", `aria-hidden` = "true"),
            shiny::div(
              shiny::h2(id = "person", tabindex = "-1", `aria-live` = "polite"),
              shiny::div(id = "appointments")
            )
          ),
          shiny::tags$details(
            id = "details",
            shiny::tags$summary("Appointment details"),
            shiny::tags$dl(
              shiny::tags$dt("Graduate faculty"), shiny::tags$dd(id = "graduate"),
              shiny::tags$dt("Centers and institutes"), shiny::tags$dd(id = "centers")
            )
          )
        )
      ),
      shiny::div(
        id = "table_view", hidden = NA, class = "panel-box",
        role = "region", tabindex = "0", `aria-label` = "Scrollable faculty table",
        DT::DTOutput("faculty_table")
      )
    )
  ),
  shiny::includeScript(file.path(project_root, "app", "finder.js"))
)

server <- function(input, output, session) {
  # Load once after the initial page is available so the user has a clear
  # loading message rather than a blank screen while the roster is read.
  data_state <- shiny::reactiveVal(list(status = "loading"))

  session$onFlushed(function() {
    loaded_data <- read_current_faculty(roster_dir)

    if (identical(loaded_data$status, "ready")) {
      message("Faculty Finder read ", loaded_data$source_file)
    } else {
      message("Faculty Finder roster read failed: ", loaded_data$detail)
    }

    data_state(loaded_data)
  }, once = TRUE)

  # Populate choices only from current records, keeping defaults equivalent to
  # no filter and avoiding stale values from prior roster versions.
  shiny::observe({
    state <- data_state()
    shiny::req(identical(state$status, "ready"))

    unit_choices <- sort(unique(vapply(
      seq_len(nrow(state$data)),
      function(index) display_unit(state$data$unit_name[[index]], state$data$unit_code[[index]]),
      character(1)
    )))
    track_choices <- sort(unique(state$data$track[!is.na(state$data$track) & nzchar(state$data$track)]))

    shiny::updateSelectizeInput(session, "unit_filter", choices = unit_choices, selected = character(0))
    shiny::updateSelectizeInput(session, "track_filter", choices = track_choices, selected = character(0))
    shiny::updateSelectizeInput(session, "center_filter", choices = center_choices(state$data), selected = character())
  })

  #' Reset all controls to the approved Finder defaults.
  #'
  #' @return Invisibly updates the current Shiny session.
  #' @details The same reset is available beside the filters and after a
  #'   zero-result search so the two controls cannot drift apart.
  clear_all_filters <- function() {
    shiny::updateTextInput(session, "name_query", value = "")
    shiny::updateSelectizeInput(session, "unit_filter", selected = character(0))
    shiny::updateSelectizeInput(session, "track_filter", selected = character(0))
    shiny::updateSelectInput(session, "graduate_filter", selected = "All")
    shiny::updateSelectizeInput(session, "center_filter", selected = character())
  }

  shiny::observeEvent(input$clear_filters, clear_all_filters())
  shiny::observeEvent(input$clear_filters_empty, clear_all_filters())

  # Build complete person rows before applying filters. The same alphabetical
  # order supplies stable session-local row numbers for both display modes.
  roster <- shiny::reactive({
    state <- data_state()
    shiny::req(identical(state$status, "ready"))
    summarize_people(state$data)
  })

  matches <- shiny::reactive({
    state <- data_state()
    shiny::req(identical(state$status, "ready"))

    people <- filter_people(
      current_faculty = state$data,
      name_query = input$name_query,
      selected_units = input$unit_filter,
      selected_tracks = input$track_filter,
      graduate_filter = input$graduate_filter,
      center_filter = input$center_filter,
      person_summary = roster()
    )
    display_people(people, roster()$person_id)
  })

  output$roster_term <- shiny::renderText({
    state <- data_state()
    if (identical(state$status, "ready")) state$term else ""
  })

  # Keep errors separate from a valid search with no matches. The complete
  # technical diagnosis stays in the console. Only validation text belongs
  # in the viewer, including the individual line numbers needed for repairs.
  output$roster_status <- shiny::renderUI({
    state <- data_state()
    switch(state$status,
      loading = shiny::div(role = "status", "Loading current faculty…"),
      roster_missing = shiny::div(class = "alert alert-danger", role = "alert", roster_missing_message),
      roster_invalid = shiny::div(
        class = "alert alert-danger", role = "alert", roster_invalid_message,
        shiny::div(class = "validation", gsub(roster_dir, "roster", state$detail, fixed = TRUE))
      )
    )
  })

  # Send a single widget update for both views. A separate Shiny message
  # can arrive before DT finishes drawing, briefly pairing a new count with
  # the previous table. The render hook runs after the new rows are ready.
  output$faculty_table <- DT::renderDT({
    people <- matches()
    rows <- purrr::map(seq_len(nrow(people)), function(i) as.list(people[i, ]))
    DT::datatable(
      table_rows(people), rownames = FALSE, selection = "none",
      escape = -1L, lazyRender = FALSE,
      callback = DT::JS("window.bindFinderTable(table);"),
      options = list(
        # Omit DT's separate search. The hidden rank gives tied last names
        # the same first-name ordering as the full alphabetical list.
        dom = "lrtip", pageLength = 25, lengthMenu = c(10, 25, 50),
        order = list(list(1, "asc")),
        columnDefs = list(
          list(targets = 0, orderable = FALSE, searchable = FALSE),
          list(targets = 1, orderData = 7),
          list(targets = c(3, 4), className = "multi-line"),
          list(targets = 7, visible = FALSE, searchable = FALSE)
        ),
        autoWidth = FALSE
      )
    ) |>
      htmlwidgets::onRender(
        "function(el, widget, rows) { window.showFinderMatches(rows); }",
        data = rows
      )
  }, server = FALSE)
  # Render new results even when Profiles is open so the old roster never
  # flashes on screen on the next switch to Table.
  shiny::outputOptions(output, "faculty_table", suspendWhenHidden = FALSE)
}

shiny::shinyApp(ui, server)
