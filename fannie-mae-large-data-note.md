# Processing 900 GiB of mortgage data in R and DuckDB: a note on memory and time

**Zhi Guo**, 31 December 2026

## Summary

Fannie Mae publishes monthly performance records for about 58 million US mortgages. As text, the October 2026 release is 902 GiB in 106 quarterly files, with 3.4 billion rows.

This note looks at four questions:

1. How far does the simplest approach, loading every file into one R table, get on a server with 640 GiB of memory?
2. How do three ways of computing the same loan-level statistics compare in time and memory?
   - Fannie Mae's published R code
   - my divide-and-conquer method in R, using `data.table` and Parquet (2022)
   - DuckDB on Parquet
3. Do all three give the same answers?
4. What does the full release cost with my method and with DuckDB, from the original ZIP file to finished tables?

**Main findings**

- Loading everything into one R table stopped at 600 GiB after **12 of 106 files**, 9.6% of the rows. All 106 would need an estimated 5,800 GiB.
- On the three largest files, my method and DuckDB both took a fraction of the time and memory of Fannie Mae's code, which loads one whole file at a time:

| | Fannie Mae's R code | My 2022 method | DuckDB |
|---|---|---|---|
| Time, ZIP file to tables | 206 min | 42 min | 33 min |
| Peak memory | 277 GiB | 53 GiB | 62 GiB |

- On these three files, both methods match Fannie Mae's code in all 678 table values and for every one of the 4.9 million loans, on the fields compared: 43 for DuckDB and 74 for my method. In my method's fields, a few values differ in their last printed digits, and one date field differs for a known reason (Part 2).
- On the full release, my method took 6 h 51 min of counted processing time (pauses left out), working on one quarterly file at a time. DuckDB took 4 h 5 min in one unbroken run, converting two files at a time. These are the times of the two programs as they were set up for these runs, not a general ranking.
- On the full release, both methods agree with tables made by Fannie Mae's code in all 1,484 values, within a tolerance of 0.0001%. The largest relative difference is 0.0000004% for my method and 0.0000003% for DuckDB.
- DuckDB was also checked against Fannie Mae's published PDF. All 1,323 values in its four tables are equal as printed. One of the four counts of missing data differs, by 4 loans.
- My method's highest memory on the full release, 206 GiB for its own processes, came at the very end, when it loads the results for all 58 million loans together. Everything before that stayed below 54 GiB.

## The data

This note uses the primary dataset of Fannie Mae's [Single-Family Loan Performance Data](https://capitalmarkets.fanniemae.com/credit-risk-transfer/single-family-credit-risk-transfer/fannie-mae-single-family-loan-performance-data), October 2026 release.

Fannie Mae publishes these data mainly to help investors study how the mortgages it owns or guarantees perform. They show whether borrowers pay on time, repay early or default, and what a default costs. In brief:

- **What is covered.** Part of the home loans Fannie Mae has acquired since 2000: conventional fixed-rate loans of up to 30 years, fully documented and fully repaid by their regular payments.
- **What is left out.** Among others, adjustable-rate, interest-only and balloon loans, government-insured loans, loans with reduced documentation, and loans for more than 97% of the home's value. Loans refinanced under the Home Affordable Refinance Program (HARP) are in a separate dataset, which is not used here.
- **What a record holds.** Each loan has one row per month. A row repeats the facts known when the loan was made, such as the amount, interest rate, credit score and state, and adds that month's balance and payment status. When a loan ends, its rows also show how it ended and any losses.
- **How it is organised.** One file for each quarter in which Fannie Mae acquired the loans. New data are added every quarter.
- **How to get it.** Users register on Fannie Mae's Data Dynamics website and accept the terms of use. The page also offers a glossary, summary statistics and sample R code.

The release used here:

| | |
|---|---|
| Quarterly files | 106 (2000Q1 to 2026Q2) |
| Size as text | 901.8 GiB |
| Rows (one per loan per month) | 3,407,451,404 |
| Loans | 58,164,361 |
| Columns in the files | 114 |

The files vary a lot in size. The comparison in Part 2 uses the three largest, treated as if they were the whole dataset:

| File | Text (GiB) | Rows | Loans |
|---|---|---|---|
| 2003Q3 | 37.92 | 150,565,911 | 1,738,612 |
| 2003Q2 | 31.94 | 127,197,230 | 1,652,957 |
| 2020Q4 | 25.76 | 86,762,602 | 1,513,861 |
| **Together** | **95.62** | **364,525,743** | **4,905,430** |

That is 10.7% of all rows. It covers two different periods: the 2003 refinancing boom, whose loans have long histories, and the 2020 one.

The data are licensed and may not be passed on without Fannie Mae's consent, so they are not included here.

## The machine

- Two Intel Xeon E5-2680 v4 processors (28 cores, 56 threads)
- 640 GiB of memory installed, of which 630 GiB is available to the system (1 GiB = 1,024³ bytes, about 1.07 GB)
- Source files on a RAID 6 disk array, working files on an NVMe drive
- Ubuntu 24.04, R 4.6.2, `data.table` 1.18.6.1, DuckDB 2.0.1

## Part 1: loading everything into memory

Fannie Mae's R package includes a script, `LPPUB_Infile.R`, that reads the quarterly files one after another and appends each to a single table. The script itself warns that the full dataset is very large and suggests holding fewer files in memory at once. So this part is not a criticism of the script. It measures where the limit is.

**Method.** The script runs from 2000Q1. A separate program watches R from outside and stops it when its own memory reaches 600 GiB. The data files are used exactly as published. The script lists 110 columns and the October 2026 files have 114, so it stops with an error at the first file. I added the four missing column names to its list and changed nothing else.

**What to expect.** As an approximation, take 8 bytes for each cell of the table. While a file is being appended, the old table and the new one both exist, so the peak should be about

    2 x rows so far x 114 columns x 8 bytes

This prediction was made before the run. The measured peaks are the memory of the R process itself:

| Files loaded | Last file | Share of all rows | Text read (GiB) | Predicted peak (GiB) | Measured peak (GiB) | Time so far |
|---|---|---|---|---|---|---|
| 4 | 2000Q4 | 1.1% | 9 | 63 | 64 | 5 min |
| 8 | 2001Q4 | 4.4% | 37 | 257 | 261 | 26 min |
| 10 | 2002Q2 | 6.5% | 55 | 376 | 383 | 44 min |
| 11 | 2002Q3 | 7.5% | 63 | 433 | 437 | 56 min |
| 12 | 2002Q4 | 9.6% | 81 | 557 | 563 | 74 min |
| 13 | 2003Q1 | 12.4% | 105 | 719, over the limit | stopped at 600 | 75 min |
| All 106 | 2026Q2 | 100% | 902 | about 5,800 (extrapolated) | not possible | |

**Result.** R was stopped after 12 files, 81 GiB of text and 75 minutes. From the second file on, each measured peak was within 5% of the prediction, and within 2% from the seventh file on.

R crossed the limit while reading the 13th file, before adding it. At that moment it may still have held an old copy of the table that it could have released. The 719 GiB for this file is a prediction, because the file was never added. It is more than the machine has, so the outcome would very likely have been the same without the 600 GiB limit. The 5,800 GiB for all files is the same calculation carried further, not a measurement.

![R's memory while loading files one after another](figures/loading_memory.png)

*Figure 1. Memory climbs while a file is added, because the old and the new table exist together, and falls when R releases the old one.*

## Part 2: three methods, same three files

All three produce one row of statistics per loan, and then the same summary tables.

| | Fannie Mae's R code | My 2022 method | DuckDB |
|---|---|---|---|
| Idea | Load one quarter at a time, whole | Split each quarter into pieces of about 1 million rows without breaking up a loan, then work on many pieces at once | Convert each quarter to one Parquet file, then compute with SQL |
| Tools | R, `data.table`, `dplyr` | R, `data.table`, Arrow/Parquet | Python, DuckDB |
| Steps | unzip, statistics, summary | unzip, find cut points, split, write Parquet, statistics, summary | unzip and convert to Parquet, check, statistics, summary |
| Parallel work | mostly one core | 14 to 25 R processes, depending on the step | 16 threads |
| Memory limit | none | none | 64 GB (59.6 GiB), set by me |

All three use the definitions in Fannie Mae's 2026 code. My 2022 method was written for the version current at that time, so I updated it for the definitions that changed: four lines in the statistics script, and the calculations in the summary script. The way it splits and combines the data is unchanged.

All three start from the same published files, with all 114 columns.

**How it is measured**

- One program runs everything from the original ZIP file to the finished tables, one method at a time, with nothing else running.
- The two R methods read the same unzipped files, so that time is measured once and counted for both. DuckDB's converter does its own unzipping.
- Input files are dropped from the system's file cache before a method first reads them.
- **Process memory** is the memory of all processes of a method together, recorded every second. Memory shared between processes is counted once, and the system's file cache is left out. All peaks in Part 2 are of this kind.
- **Whole-system memory** is everything in use on the machine, including the operating system, but without the file cache that can be released. It is higher than process memory and is given only in Part 3, where it is always labelled.
- Every step is marked, so each peak can be traced to a step.

### Time (minutes, all three files)

| Step | Fannie Mae's R code | My 2022 method | DuckDB |
|---|---|---|---|
| Unzip | 17.0 | 17.0 | 11.2 |
| Convert to Parquet | not used | 18.6 | 18.3 |
| Extra checks of the conversion | not used | not used | 2.7 |
| Loan statistics | 187.1 | 4.6 | 1.3 |
| Summary tables | 1.9 | 1.9 | less than 0.1 |
| **Total** | **206.0** | **42.1** | **33.4** |
| Processor time, all steps and cores together | 253 | 399 | 330 |
| Processor time, loan statistics only | 231 | 106 | 16 |
| Statistics and summary only, when the Parquet files already exist | not possible | 6.5 | 1.3 |

The unzip times differ because the programs unzip in different ways, not because of the methods. Without unzipping, the totals are 189.0, 25.1 and 22.2 minutes. So my method and DuckDB are close on a first run. The larger difference is in repeat runs, once the Parquet files exist.

### Peak process memory (GiB) and when it happens

| Step | Fannie Mae's R code | My 2022 method | DuckDB |
|---|---|---|---|
| Convert to Parquet | not used | 52.8 | 61.8 |
| Loan statistics | 276.7 | 52.8 | 42.6 |
| Summary tables | 13.5 | 15.9 | 2.4 |
| **Highest, and where** | **276.7**, statistics of 2003Q3 | **52.8**, writing Parquet for 2003Q3 | **61.8**, converting 2003Q2 |

For Fannie Mae's code the peak depends on the size of the file: 277, 234 and 185 GiB for the three files. For my method it stays between 50 and 53 GiB, because it depends on the size of the pieces and the number of processes instead.

![Memory over time for the three methods](figures/three_methods_memory.png)

*Figure 2. Highest memory in each minute, from the ZIP file to the finished tables. The three panels share the same scales.*

### Largest file alone (2003Q3, 150.6 million rows)

These figures come from the same run as the tables above, not from a separate one.

| | Fannie Mae's R code | My 2022 method | DuckDB |
|---|---|---|---|
| Time from ZIP to loan statistics (min) | 82.4 | 16.2 | 13.6 |
| Peak process memory for this file (GiB) | 276.7 | 52.8 | 61.8 |
| Disk space for working files, including the unzipped text (GiB) | 38 | 83 | 65 |
| Size of the Parquet files (GiB) | none | 1.26 | 0.71 |

DuckDB's peaks for the two 2003 files are almost the same: 61.78 GiB for 2003Q3 and 61.83 GiB for 2003Q2. That is why both appear as 61.8, and why the table above names 2003Q2 as the highest.

My method needs the most disk space, because it writes the pieces as text before converting them to Parquet.

### Do the results agree?

Each method's output is compared with the output of Fannie Mae's code, loan by loan and field by field, and then table by table.

| Compared with Fannie Mae's code | My 2022 method | DuckDB |
|---|---|---|
| Loans | 4,905,430, all present | 4,905,430, all present |
| Fields compared for each loan | 74 | 43 |
| Fields that differ | none, apart from rounding and one date (below) | none |
| Table cells that differ, of 678 | 0 | 0 |

- **Tables.** Two table values count as different when they are more than 0.0001% apart, measured as in Part 3. The largest difference here is 0.000001% for my method, and smaller for DuckDB.
- **Rounding.** 269 of 363 million values differ only in their last printed digits.
- **One date.** Fannie Mae's code gives every loan an acquisition date in December, because of the position in the file name where it looks for the quarter. My code uses the actual quarter, so this field differs for the two 2003 files. It does not affect the summary tables here.
- **43 fields.** The DuckDB program computes only what the summary tables need and a few related fields, not all 74. This saves it some work.

The official published tables cover all 106 files, so tables made from three files cannot be checked against them. Part 3 makes that check for the full release.

## Part 3: the full release

### The reference tables

On whole files, Fannie Mae's code needs a lot of time and memory. So the reference tables were made with the data divided into parts, in a separate run on 22 December 2026 (run 20261222_100139_ddd5f3). That run is not part of the timings here:

- A Python program cut each quarterly file into parts of about 2 GiB, never dividing a loan.
- Fannie Mae's loan statistics code ran unchanged on each part. An R script joined the parts of each quarter, and Fannie Mae's own export step then ran once on the whole quarter. This was tested on one quarter, 2010Q1: the result was identical, byte for byte, to a run on the undivided file.
- Fannie Mae's summary calculations then ran unchanged on all 106 quarters together. Only the lines around them were replaced: the published loop reads files up to 2023Q4, and the last month for the loss tables was set to March 2026, as in the PDF.

The result is four tables, by origination year or by year of disposition, with 261, 464, 391 and 368 values: 1,484 in total.

**How values are compared.** The difference is divided by the size of the reference value, or by 1 if the reference value is smaller than 1. So small ratios and zeros are compared by their plain difference. A value missing in both tables counts as equal, and a value missing in only one counts as different. The tolerance is 0.0001% (one part in a million).

### My 2022 method

All 106 files, one after another, on the same machine:

| Step | Counted time (min) | Share | Peak process memory (GiB) and when |
|---|---|---|---|
| Unzip | 163.0 | 40% | very small |
| Find cut points, split, write Parquet | 156.8 | 38% | 52.8, writing Parquet for 2003Q3 |
| Loan statistics | 66.2 | 16% | 53.1, 2003Q1 |
| Summary tables | 25.1 | 6% | 205.8, all loans together |
| **Total** | **411 (6 h 51 min)** | | **212 for the whole system** |

The 106 files were split into 3,460 pieces, and 902 GiB of text became 33.5 GiB of Parquet. The total is counted processing time, the sum of the steps. The run was paused once overnight, and the file being processed at that moment was done again from the start. The pause and the interrupted attempt are not counted.

**Agreement with Fannie Mae's code.** All 1,484 values agree with the reference tables within the tolerance. The largest relative difference is 0.0000004%.

### DuckDB

The DuckDB method was run on all 106 files on the same machine on 25 December 2026, in one unattended run from the ZIP file and Fannie Mae's official PDF of summary tables. Two files were converted at a time, each with 16 threads and a 64 GB (59.6 GiB) limit. The run was held to 32 of the server's 56 threads.

These settings were chosen for a computer with 32 threads, 192 GiB of memory and about 210 GiB of free fast storage, plus 61 GiB for the ZIP file. The full release can therefore be processed without a large server. On a larger machine, further tuning, such as converting more files at a time, could improve the speed.

| Step | Time (min) | Share | Peak process memory (GiB) |
|---|---|---|---|
| Check the input files | 3.6 | 1% | not recorded separately |
| Convert 106 files to Parquet, with checks | 219.1 | 89% | 64.1 for one of the two workers |
| Read every Parquet file again as a check | 3.1 | 1% | not recorded separately |
| Loan statistics | 18.9 | 8% | 42.5 |
| Summary tables and comparison with the PDF | 0.2 | less than 1% | 26.6 |
| **Total** | **245 (4 h 5 min)** | | **123.1 for the whole system** |

The whole-system figure was recorded every 30 seconds. 902 GiB of text became 19.3 GiB of Parquet.

**Agreement with Fannie Mae's code.** All 1,484 values agree with the same reference tables within the tolerance. The largest relative difference is 0.0000003%.

**Agreement with the official tables.** The DuckDB program also compares its results with every number in the four tables of Fannie Mae's published PDF, and with the PDF's four counts of loans with missing data. Each result is first rounded to the decimals the PDF prints. Where the PDF groups several years, the years are combined first.

| In the PDF | Compared | Equal as printed | Different |
|---|---|---|---|
| Four tables, without the credit score column | 1,294 | 1,294 | 0 |
| Credit score column | 29 | 29 | 0 |
| Counts of loans with missing data | 4 | 3 | 1 |
| **Total** | **1,327** | **1,326** | **1** |

The one difference is the number of loans with no credit score: 109,676 here and 109,680 in the PDF, 4 loans out of 58.2 million. I have not found the reason.

**The credit score column.** Fannie Mae's published 2026 code does not reproduce this column. It takes each loan's scores from its last month, and the public files no longer fill in those two columns from March 2026. The rule used here is my reconstruction, not one published by Fannie Mae:

- In each month, take the lower of the borrower and co-borrower scores, or the only one present.
- For each loan, take the lowest of these over all months.
- If a loan has neither score in any month, use column 111, "Origination Classic FICO". It is filled in only from December 2025.
- For each origination year, average over the loans that have a score, weighted by the original loan amount.

Column 111 is one reason the files are used here with all 114 columns.

### Side by side

| Full release | My 2022 method | DuckDB |
|---|---|---|
| Time, ZIP file to tables | 6 h 51 min (counted processing time) | 4 h 5 min (one unbroken run) |
| Files converted at the same time | 1 | 2 |
| Statistics and summary only, when the Parquet files already exist | 91 min | 19 min |
| Highest process memory, one step | 206 GiB, summary tables | 64 GiB, converting one file (two run at once) |
| Highest whole-system memory | 212 GiB | 123 GiB |
| Size of the Parquet files | 33.5 GiB | 19.3 GiB |

The times measure the two programs as they were set up for these runs. Unzipping one file after another is 40% of my method's time.

## What this shows

- **Dividing the data by loan greatly reduced peak memory.** With pieces of about 1 million rows, the largest file needed 53 GiB instead of 277 GiB. How much is needed still depends on the size of the pieces, the number of processes and the final summary step. The price is disk space and extra steps: finding cut points, splitting and converting took 18.6 of the 42 minutes.
- **It also makes parallel work possible.** Loan statistics fell from 187 to 4.6 minutes with 23 processes. Parallel work is not the only reason: this step also used less processor time, 106 minutes instead of 231. One difference is that it reads Parquet, while Fannie Mae's code reads text. This test does not separate the causes. Over the whole pipeline, processor time went up, from 253 to 399 minutes, because of the splitting and converting.
- **Converting to Parquet costs most of the time, but only once.** After that, a repeat of the statistics and tables for these files takes 6.5 minutes with my method and 1.3 with DuckDB.
- **DuckDB was the fastest in these tests, and simpler to run.** It needs no splitting into pieces, and its memory limit is a setting.
- **The last step of my method is not divided.** The summary loads the results for all loans at once. That needed 16 GiB for three files, but 206 GiB for the full release. This is now the step that limits how large a dataset my method can handle on a given machine. DuckDB did the same step with 27 GiB of process memory, in seconds.
- **Both methods process the full release on one machine in less than a working day.** Loading everything into one R table would need an estimated 5,800 GiB of memory.

## Limits of this comparison

- The timings come from one machine and one dataset. Each test was run once. The only repeat is my method on the three largest files, which are also part of the full run: 40.6 minutes there against 40.2 in Part 2, without the summary.
- The unzip times are not a fair comparison between methods, as explained in Part 2.
- DuckDB does not compute all 74 loan fields that the R methods do. The 43 compared include every field the summary tables use.
- Three files are not the whole release. The summary step handles 4.9 million loans here against 58.2 million, so its cost there is much lower than on the full release. Part 3 gives the full cost for my method and for DuckDB. Fannie Mae's code was not timed on the full release here.
- The methods use different numbers of cores, each as it was designed. Processor time is reported so this can be taken into account.
- DuckDB uses memory up to the limit it is given, so its peak shows that limit as much as its need. The limit covers most of DuckDB's memory but not all of it, so the measured peaks of 61 to 64 GiB are slightly above it.
- DuckDB's conversion includes checks that the R methods do not make. In Part 2 they are timed separately. In Part 3 they are part of the conversion time.
- In Part 3, DuckDB converted two files at a time and was held to 32 of the 56 threads. My method took one file at a time, with 14 to 25 processes and no such limit. Neither was tuned for this server, and further tuning could make either faster.

## Example code

The [`code`](code) folder has short examples of the step that makes the rest possible, turning one very large text file into Parquet:

- [`split_by_loan.R`](code/split_by_loan.R) shows the idea of my 2022 method: cut the file into pieces of about 1 million rows without dividing any loan.
- [`convert_with_duckdb.py`](code/convert_with_duckdb.py) converts the same file with DuckDB, under a memory limit.
- [`make_example_data.py`](code/make_example_data.py) writes a small file of made-up loans, so both can be tried without Fannie Mae's data.

These are simplified examples, not the programs timed in this note. They leave out the loan statistics and the summary tables, because those parts of both methods follow Fannie Mae's own code closely. The [README](README.md) explains how to run them.

## Acknowledgements

I wrote the divide-and-conquer method in R in 2022, to process a dataset that did not fit in memory. In 2026, I directed the benchmark work, ran the programs and reviewed the results.

Claude (Anthropic) assisted with the DuckDB implementation, the update of my R scripts to the 2026 definitions, the benchmark programs, the example code, the figures and the drafting of this note. ChatGPT (OpenAI) provided occasional technical review and feedback.

## Data source and terms

Source: Fannie Mae, [Single-Family Loan Performance Data](https://capitalmarkets.fanniemae.com/credit-risk-transfer/single-family-credit-risk-transfer/fannie-mae-single-family-loan-performance-data), October 2026 release. No Fannie Mae data are posted here: this note contains only file sizes, row and loan counts, timings, memory measurements and the results of comparing tables. The example code works on made-up loans and includes no copy of Fannie Mae's scripts. Fannie Mae has not reviewed or endorsed it.
