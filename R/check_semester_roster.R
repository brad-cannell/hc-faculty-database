# =============================================================================
# R/check_semester_roster.R
# Check the latest semester roster file after editing it.
#
# Run from the project folder:
#   source("R/check_semester_roster.R")
#
# It validates the latest file in data/roster/ with the same rules the Faculty
# Finder applies at startup, then compares it with the previous semester's
# file. Being listed means being faculty that term (Brad's 2026-11-28
# decision), so the "left" list is everyone who will drop out of the Finder;
# confirm each one actually left. It reads files only and changes nothing.
# =============================================================================

source("R/semester_roster.R")

roster_dir <- file.path("data", "roster")
semester_files <- list_semester_files(roster_dir)
if (nrow(semester_files) == 0L) stop("No semester roster files in ", roster_dir, ".")

# A Dropbox conflicted copy means two machines edited the file before syncing;
# the Finder ignores it, so its changes would be lost without a manual merge.
ignored <- unrecognized_roster_files(roster_dir)
if (length(ignored)) {
  warning("Ignored files in ", roster_dir, " (merge any changes by hand, then delete them): ",
          paste(ignored, collapse = ", "), call. = FALSE)
}

latest <- semester_files[nrow(semester_files), ]
current <- read_semester_roster(latest$path)
cat(sprintf("%s: valid. %d rows, %d people.\n", latest$file, nrow(current), length(unique(current$person_id))))
print(table(Track = current$track, useNA = "ifany"))

if (nrow(semester_files) < 2L) {
  cat("No earlier semester file to compare with.\n")
} else {
  earlier <- semester_files[nrow(semester_files) - 1L, ]
  changes <- compare_semester_rosters(read_semester_roster(earlier$path), current)
  cat(sprintf("\nCompared with %s:\n", earlier$file))
  show <- function(label, rows) {
    cat(sprintf("- %s: %d\n", label, nrow(rows)))
    if (nrow(rows)) print(as.data.frame(rows), row.names = FALSE)
  }
  show("Left (in the earlier file, not this one)", changes$left)
  show("Added (new person_id)", changes$added)
  show("Renamed (same person_id, new name)", changes$renamed)
  # A returning or copied person should keep the old ID; a new ID for a name
  # already on file usually means the row was retyped instead of copied.
  show("New person_id for a name already in the earlier file (check these)", changes$possible_duplicates)
}
