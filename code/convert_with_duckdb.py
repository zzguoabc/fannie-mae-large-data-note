"""convert_with_duckdb.py

Convert one large quarterly file to a single Parquet file with DuckDB, under a
memory limit.

  python convert_with_duckdb.py INPUT.csv OUTPUT.parquet [--memory 8GB] [--threads 4]

A simplified example of the conversion step described in the note.
Input: text, fields separated by "|", no header, loan number in column 2 and
month (MMYYYY) in column 3.
"""
import argparse
import os
import tempfile

import duckdb


def text(value):
    """A value as an SQL string."""
    return "'" + value.replace("'", "''") + "'"


parser = argparse.ArgumentParser(description="Convert one quarterly file to Parquet.")
parser.add_argument("input")
parser.add_argument("output")
parser.add_argument("--memory", default="8GB", help="DuckDB's memory limit")
parser.add_argument("--threads", type=int, default=4)
args = parser.parse_args()

if os.path.exists(args.output):
    raise SystemExit("The output file already exists: " + args.output)

# Every column stays text, so leading zeros are kept.
with open(args.input, encoding="utf-8") as f:
    n_columns = f.readline().count("|") + 1
names = ["V%d" % i for i in range(1, n_columns + 1)]
names[1:3] = ["LOAN_ID", "ACT_PERIOD"]
columns = "{%s}" % ", ".join("'%s': 'VARCHAR'" % n for n in names)
source = ("read_csv(%s, delim='|', header=false, quote='', escape='', "
          "auto_detect=false, columns=%s)" % (text(args.input), columns))

out_dir = os.path.dirname(os.path.abspath(args.output))
os.makedirs(out_dir, exist_ok=True)

# Sorting may need more memory than the limit. DuckDB then uses this temporary
# folder, on the same disk as the output.
with tempfile.TemporaryDirectory(dir=out_dir) as tmp:
    db = duckdb.connect()
    db.execute("SET memory_limit = %s" % text(args.memory))
    db.execute("SET threads = %d" % args.threads)
    db.execute("SET temp_directory = %s" % text(tmp))
    db.execute("SET preserve_insertion_order = false")

    db.execute("""
        COPY (
            SELECT * FROM %s
            ORDER BY LOAN_ID, right(ACT_PERIOD, 4), left(ACT_PERIOD, 2)
        ) TO %s (FORMAT parquet, COMPRESSION zstd)
    """ % (source, text(args.output)))

    # Check the Parquet file against the text file.
    count = "SELECT count(*), count(DISTINCT LOAN_ID) FROM "
    before = db.execute(count + source).fetchone()
    after = db.execute(count + "read_parquet(%s)" % text(args.output)).fetchone()
    db.close()

if before != after:
    raise SystemExit("The Parquet file does not match the text file.")
print("%d rows, %d loans, %.1f MiB of Parquet." % (
    after[0], after[1], os.path.getsize(args.output) / 2**20))
