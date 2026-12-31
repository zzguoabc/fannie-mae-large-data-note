"""make_example_data.py

Write a small file of MADE-UP loans, so the two examples can be tried without
Fannie Mae's data. It has the same general shape: 114 fields separated by "|",
no header, one row per loan per month. Nothing in it comes from real loans.

  python make_example_data.py OUTPUT.csv [LOANS]
"""
import random
import sys

if len(sys.argv) < 2:
    raise SystemExit("Usage: python make_example_data.py OUTPUT.csv [LOANS]")
output = sys.argv[1]
n_loans = int(sys.argv[2]) if len(sys.argv) > 2 else 5000

random.seed(1)
rows = 0
with open(output, "x", encoding="utf-8", newline="\n") as f:
    for i in range(n_loans):
        loan_id = "%012d" % (i + 1)
        balance = random.randrange(50, 700) * 1000
        rate = "%.3f" % random.uniform(3, 8)
        for m in range(random.randint(1, 120)):
            fields = [""] * 114
            fields[1] = loan_id
            fields[2] = "%02d%d" % (m % 12 + 1, 2003 + m // 12)
            fields[7] = rate
            fields[9] = "%d.00" % balance
            fields[11] = "%.2f" % (balance * (1 - m / 360))
            fields[39] = "%02d" % random.choice([0] * 30 + [1, 2, 3])
            f.write("|".join(fields) + "\n")
            rows += 1
print("%d made-up loans, %d rows." % (n_loans, rows))
