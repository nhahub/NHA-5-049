# Implementation — UK Train Rides Analytics

DEPI Graduation Project · Track: Junior Data Analyst · Team NHA-5-049

This folder contains everything needed to rebuild the data layer and open the dashboard:
a SQL Server database built from `railway.csv`, and the Power BI report that reads it.

## 1. What is built

```
railway.csv  ──►  stg (staging, raw text)  ──►  stg.railway_clean (view)  ──►  dw (star schema)  ──►  Power BI
```

| Layer | Where | What it does |
|---|---|---|
| Staging | `stg.railway_raw`, `stg.railway_load` | Loads the CSV as text, no changes |
| Cleaning | `stg.railway_clean` (view) | Trims, types and standardises every column |
| Data warehouse | `dw.*` | Star schema: 1 fact table, 15 dimension tables, Feedback, Capacity |
| Dashboard | `UK-Train-Rides-Dashboard.pbix` | Reads `dw.*` only; DAX measures, no Power Query transformations |

All transformations are done in SQL. Power BI only models and visualises.

### Tables in the `dw` schema (18)
`Fact`, `Capacity`, `Feedback`, `Dim Reason`, `Dim Departure Station`, `Dim Arrival Station`,
`Dim Date`, `Dim Time`, `Dim Status`, `Dim Refund`, `Dim Purchase`, `Dim Payment`, `Dim Railcard`,
`Dim Ticket Class`, `Dim Ticket Type`, `Dim customer Action`, `Dim Follow-up-Action`, `Dim Delay Bucket`.

See `ERD_Star_Schema.png` for the diagram.

### Important: Feedback is simulated
The CSV has no customer feedback. `dw.Feedback` is a **simulated survey**: 70% of delayed or
cancelled customers "answered", and the share answering "issue resolved" per cause is an assumed value
(editable in the script). `Dim Reason[Success Rate]` = resolved answers ÷ all answers per cause.
All "money saved" and "after the fix" numbers in the dashboard are therefore **estimates**.
Everything else comes directly from `railway.csv`.

## 2. System requirements
- Windows with **SQL Server** (Express edition is enough) and **SSMS** (or `sqlcmd`)
- **Power BI Desktop** (latest)
- Permission for `BULK INSERT` on the SQL Server instance, and read access to the folder holding `railway.csv`

## 3. Installation (database)
1. Put `railway.csv` somewhere the SQL Server service can read (for example `D:\UK Train Rides\railway.csv`).
2. Open `UKTrainRides_Full_Setup.sql` in SSMS.
3. Edit **only one line** near the top: the path in `sp_set_session_context @key = N'csv_path', @value = N'...'`.
4. Press **F5**. The script creates the database `UKTrainRides`, loads and cleans the data, builds all tables and runs final checks. It is safe to re-run (it rebuilds everything).

Expected check values printed at the end:

| Check | Expected |
|---|---|
| Trips (rows in `dw.Fact`) | 31,653 |
| Total revenue | £741,921 |
| Delayed / Cancelled trips | 2,292 / 1,880 |
| Capacity rows | 199 |
| Departure / Arrival stations | 12 / 32 |
| Orphan keys | 0 |

## 4. Configuration (Power BI)
1. Open `UK-Train-Rides-Dashboard.pbix`.
2. **Home → Transform data → Data source settings**, change the server name to your instance (for example `.\SQLEXPRESS`) and the database to `UKTrainRides`.
3. Use SQL Server (Basic) credentials or Windows authentication, then **Refresh**.

## 5. Execution guide
- Open the `.pbix` in Power BI Desktop and refresh. Pages: Cover, Delays, Cancellations, Refunds, Peak Hours.
- Slicers (Month, stations, ticket class/type) filter the page.
- To publish: **Home → Publish**, choose the workspace, then **Replace** the existing report.

## 6. Testing
`Test-FullSetup.ps1` builds the whole script on a separate database (`UKTrainRides_Test`), then compares row counts,
column sums and success rates with the real database. It never changes the real database.

```powershell
powershell -ExecutionPolicy Bypass -File .\Test-FullSetup.ps1 -SqlFile ".\UKTrainRides_Full_Setup.sql"
```

A passing run ends with `VERDICT: ALL MATCH`. The report is saved as `test_report.txt`.

## 6.1 Troubleshooting
| Problem | Fix |
|---|---|
| `Cannot bulk load` / file not found | The SQL Server service account must be able to read the CSV folder; check the path |
| `certificate chain not trusted` (sqlcmd) | Add `-C` to the sqlcmd command |
| Power BI shows Navigation errors | Use Basic authentication for SQL Server |
| Numbers differ after changing the CSV | Re-run the full script, then refresh the report |

## 7. Folder content (recommended)
```
05-Implementation/
├─ README.md
├─ UKTrainRides_Full_Setup.sql      (database build, one script)
├─ Test-FullSetup.ps1               (automatic comparison test)
├─ UK-Train-Rides-Dashboard.pbix    (latest report)
├─ railway.csv                      (source data)
└─ ERD_Star_Schema.png
```

## 8. Naming conventions
- Schemas: `stg` (staging) and `dw` (final).
- Dimensions: `Dim <Name>` with `<Name> ID` as primary key; the fact table stores only IDs, numbers and times.
- DAX measures live in `_Measures`, grouped in display folders per page (`P2 Delay`, `P3 Cancel`, `P4 Refund`, `P5 Peak Hours`, `Shared`).
- Colours: red = problem, blue = normal, green = fix / opportunity.
