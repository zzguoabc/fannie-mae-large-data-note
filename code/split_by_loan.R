# split_by_loan.R
#
# Split one large quarterly file into pieces of about 1 million rows, without
# dividing any loan, and save each piece as Parquet.
#
#   Rscript split_by_loan.R INPUT.csv OUTPUT_FOLDER [ROWS_PER_PIECE] [WORKERS]
#
# Simplified from the divide-and-conquer method described in the note.
# Input: text, fields separated by "|", no header, loan number in column 2,
# with all rows of a loan next to each other.

suppressPackageStartupMessages({
  library(data.table)
  library(arrow)
})
options(scipen = 999)

# Row numbers at which to cut: each piece ends on the last row of a loan.
# The last value is the number of rows in the file.
find_cut_points <- function(loan_id, rows_per_piece, back_step = 299L) {
  n <- length(loan_id)
  if (n <= rows_per_piece) return(n)

  pieces <- ceiling(n / rows_per_piece)
  cuts <- numeric(pieces)
  cuts[pieces] <- n

  for (i in seq_len(pieces - 1)) {
    target <- i * rows_per_piece
    # Look back from the target row to the first row of the loan found there.
    # If that loan began earlier than the rows looked at, look further back.
    step <- min(back_step, target - 1)
    repeat {
      rows <- loan_id[(target - step):target]
      first <- match(rows[step + 1], rows)
      if (first > 1 || step == target - 1) break
      step <- min(step + 100, target - 1)
    }
    cuts[i] <- target - step + first - 2
  }

  if (any(cuts < 1) || any(diff(cuts) < 1))
    stop("A loan has more rows than a piece. Use a larger ROWS_PER_PIECE.")
  inner <- cuts[-pieces]
  if (any(loan_id[inner] == loan_id[inner + 1]))
    stop("A cut point divides a loan.")
  cuts
}

args <- commandArgs(trailingOnly = TRUE)
if (length(args) < 2)
  stop("Usage: Rscript split_by_loan.R INPUT.csv OUTPUT_FOLDER [ROWS_PER_PIECE] [WORKERS]")
input <- args[1]
out_dir <- args[2]
rows_per_piece <- if (length(args) >= 3) as.numeric(args[3]) else 1e6
workers <- if (length(args) >= 4) as.integer(args[4]) else 1L
if (.Platform$OS.type == "windows") workers <- 1L

if (!file.exists(input)) stop("Input file not found: ", input)
if (is.na(rows_per_piece) || rows_per_piece < 2) stop("ROWS_PER_PIECE must be 2 or more.")
if (is.na(workers) || workers < 1) stop("WORKERS must be 1 or more.")
if (length(list.files(out_dir)) > 0) stop("The output folder is not empty: ", out_dir)
dir.create(out_dir, recursive = TRUE, showWarnings = FALSE)

# Step 1: read only the loan numbers, and find the cut points.
loan_id <- fread(input, sep = "|", header = FALSE, quote = "", select = 2,
                 colClasses = "character")[[1]]
if (uniqueN(loan_id) != uniqueN(rleid(loan_id)))
  stop("The rows of some loans are not next to each other.")
total_rows <- length(loan_id)
total_loans <- uniqueN(loan_id)
cuts <- find_cut_points(loan_id, rows_per_piece)
skip <- c(0, cuts[-length(cuts)])
n_rows <- cuts - skip
rm(loan_id)

# Step 2: read each piece and write it as Parquet. Every column stays text, so
# leading zeros are kept.
name <- tools::file_path_sans_ext(basename(input))
if (workers > 1) setDTthreads(1)

write_piece <- function(i) {
  piece <- fread(input, sep = "|", header = FALSE, quote = "", skip = skip[i],
                 nrows = n_rows[i], colClasses = "character", na.strings = "")
  setnames(piece, 2:3, c("LOAN_ID", "ACT_PERIOD"))
  write_parquet(piece, file.path(out_dir, sprintf("%s_part_%04d.parquet", name, i)))
  c(rows = nrow(piece), loans = uniqueN(piece$LOAN_ID))
}
done <- parallel::mclapply(seq_along(cuts), write_piece, mc.cores = workers)

failed <- vapply(done, function(x) !is.numeric(x), logical(1))
if (any(failed)) stop("These pieces failed: ", paste(which(failed), collapse = ", "))

# Step 3: check. If a loan were divided, it would be counted twice.
totals <- Reduce(`+`, done)
if (totals[["rows"]] != total_rows || totals[["loans"]] != total_loans)
  stop("The pieces do not add up to the input file.")
cat(sprintf("%d pieces, %.0f rows, %.0f loans: no loan divided.\n",
            length(cuts), totals[["rows"]], totals[["loans"]]))
