import csv
import os
import psycopg2

# Configure PostgreSQL connection via environment variables.
# Set PGHOST, PGPORT, PGDATABASE, PGUSER, PGPASSWORD before running.
conn = psycopg2.connect(
    host=os.getenv("PGHOST", "localhost"),
    port=int(os.getenv("PGPORT", "5432")),
    database=os.getenv("PGDATABASE", "dslib_pmo"),
    user=os.getenv("PGUSER", "postgres"),
    password=os.getenv("PGPASSWORD", "")
)
conn.autocommit = True
cur = conn.cursor()

# Base directory for CSV files — relative to this script's location (sql/raw/ → project root).
# Go up 3 levels: sql/raw/ → sql/ → project root
project_root = os.path.dirname(os.path.dirname(os.path.dirname(os.path.abspath(__file__))))
base = os.path.join(project_root, "data", "raw")

tables = {
    "projects_master": "00_projects_master.csv",
    "baseline_schedule": "01_baseline_schedule.csv",
    "resources": "02_resources.csv",
    "risk_analysis": "03_risk_analysis.csv",
    "tracking_evm": "04_tracking_evm.csv",
}

for table, fname in tables.items():
    fpath = os.path.join(base, fname)
    print(f"Loading {table} from {fname}...")

    with open(fpath, 'r', encoding='utf-8') as f:
        reader = csv.reader(f)
        rows = list(reader)

    header = rows[0]
    data_rows = rows[1:]
    max_cols = max(len(r) for r in rows)

    while len(header) < max_cols:
        header.append(f"column_{len(header)+1}")

    # Clean column names for PostgreSQL (quote them)
    clean_header = [h.replace(' ', '_').replace('/', '_').replace('(', '').replace(')', '').replace('#', 'num').replace('.', '').replace('-', '_').lower() for h in header]

    # Quote column names for SQL
    quoted_header = [f'"{h}"' for h in clean_header]

    cols_def = ", ".join([f"{qh} TEXT" for qh in quoted_header])
    # Check if table already exists BEFORE creating — avoid silent data destruction
    cur.execute(f"SELECT COUNT(*) FROM information_schema.tables WHERE table_name = '{table}';")
    table_exists_before = cur.fetchone()[0] > 0
    if table_exists_before:
        print(f"  SKIPPED: table '{table}' already exists — not replacing existing data.")
        print(f"         Drop the table manually in PostgreSQL if you want to reload from scratch.")
        continue
    cur.execute(f"CREATE TABLE {table} ({cols_def});")

    placeholders = ", ".join(["%s"] * max_cols)
    insert_sql = f"INSERT INTO {table} ({', '.join(quoted_header)}) VALUES ({placeholders})"

    for row in data_rows:
        padded = row + [''] * (max_cols - len(row))
        cur.execute(insert_sql, padded)

    cur.execute(f"SELECT COUNT(*) FROM {table};")
    count = cur.fetchone()[0]
    print(f"  -> {count} rows loaded")

cur.close()
conn.close()
print("All done!")
