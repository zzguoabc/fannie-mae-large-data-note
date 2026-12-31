# Processing 900 GiB of mortgage data in R and DuckDB

Fannie Mae's Single-Family Loan Performance Data is 902 GiB of text with 3.4 billion rows, far too much to load into memory in R. This repository compares three ways of computing the same loan statistics from it, by time, memory and agreement of the results.

**Read the note: [Processing 900 GiB of mortgage data in R and DuckDB](fannie-mae-large-data-note.md)**

Main results for the three largest files, 96 GiB of text:

| | Fannie Mae's R code | My 2022 method in R | DuckDB |
|---|---|---|---|
| Time, ZIP file to tables | 206 min | 42 min | 33 min |
| Peak memory | 277 GiB | 53 GiB | 62 GiB |

On the full release, my method took 6 h 51 min and DuckDB 4 h 5 min. Both agree with the tables made by Fannie Mae's code.

## Example code

The `code` folder has short examples of the main step, turning one very large text file into Parquet:

| File | What it does |
|---|---|
| `split_by_loan.R` | Cuts the file into pieces of about 1 million rows without dividing any loan, and saves each piece as Parquet. The pieces can then be processed separately, several at a time. |
| `convert_with_duckdb.py` | Converts the whole file to one Parquet file with DuckDB, under a memory limit. |
| `make_example_data.py` | Writes a small file of made-up loans, so you can try both without Fannie Mae's data. |

**These are simplified examples, not the programs timed in the note.** They leave out the loan statistics, the summary tables and most of the checks. They also keep every column as text, while the full programs give each column its proper type. My original R method first wrote each piece as text and then as Parquet; the example writes Parquet directly.

### What you need

- R with two packages: `install.packages(c("data.table", "arrow"))`
- Python 3 with DuckDB: `pip install duckdb`

They were tested on Linux with R 4.6.2, `data.table` 1.18.6.1, `arrow` 26.0.1 and DuckDB 2.0.1.

### Try it on made-up loans

Run these from the main folder of the repository. On some systems, `python` is called `python3`.

```
python code/make_example_data.py example.csv
Rscript code/split_by_loan.R example.csv pieces 50000
python code/convert_with_duckdb.py example.csv example.parquet
```

Both report the same number of rows and loans:

```
5000 made-up loans, 299769 rows.
6 pieces, 299769 rows, 5000 loans: no loan divided.
299769 rows, 5000 loans, 0.7 MiB of Parquet.
```

### Use it on the real data

1. Register on Fannie Mae's Data Dynamics website, accept the terms and download the data from the [Single-Family Loan Performance Data page](https://capitalmarkets.fanniemae.com/credit-risk-transfer/single-family-credit-risk-transfer/fannie-mae-single-family-loan-performance-data).
2. Unzip one quarterly file, for example `2010Q1.csv`. Start with a small one.
3. Run:

```
Rscript code/split_by_loan.R 2010Q1.csv pieces_2010Q1 1000000 4
python code/convert_with_duckdb.py 2010Q1.csv 2010Q1.parquet --memory 16GB --threads 8
```

For `split_by_loan.R`, the last two numbers are the rows per piece and the number of pieces processed at the same time. More at once is faster but needs more memory. On Windows it always processes one piece at a time.

For `convert_with_duckdb.py`, `--memory` is DuckDB's own limit. The program can use slightly more. When DuckDB needs more than the limit, it uses a temporary folder beside the output file, so leave free disk space there.

### Columns

The files have no header. The examples name only the two columns they need, `LOAN_ID` (column 2) and `ACT_PERIOD` (column 3, the month as MMYYYY). The rest are `V1`, `V4`, `V5` and so on, by position. Fannie Mae's glossary on the same page says what each column holds.

## Data and terms

No Fannie Mae data and no Fannie Mae code are in this repository. The data are licensed and may not be passed on without Fannie Mae's consent. Fannie Mae has not reviewed or endorsed this work.

Claude (Anthropic) assisted with the code and the writing. Details are in the note.
