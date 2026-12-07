/* =====================================================================
   UKTrainRides_Full_Setup.sql
   Builds the whole UKTrainRides database from railway.csv:
     1) Database + schemas      (stg = staging, dw = final tables)
     2) Load raw CSV            -> stg.railway_raw
     3) Cleaning view           -> stg.railway_clean
     4) Dimension tables        -> dw.[Dim ...]
     5) Fact table              -> dw.Fact
     6) Capacity table          -> dw.Capacity
     7) Final checks

   HOW TO RUN
     - Open in SSMS, change the CSV path below (only place to edit).
     - Press F5 once. Safe to re-run (it rebuilds everything).
   ===================================================================== */

/* >>>>>>>>>>>>>>>>>>>>  EDIT ONLY THIS LINE  <<<<<<<<<<<<<<<<<<<< */
EXEC sp_set_session_context @key = N'csv_path',
     @value = N'D:\Depi Gradation Project\UK Train Rides\UK Train Rides\railway.csv';
/* >>>>>>>>>>>>>>>>>>>>>>>>>>>>>>>>>>>>>>>>>>>>>>>>>>>>>>>>>>>>>> */
GO
SET NOCOUNT ON;          -- hide "(n rows affected)" messages
SET LANGUAGE us_english; -- fixed date/month-name behaviour
GO

/* ---------------------------------------------------------------------
   1) DATABASE + SCHEMAS
   --------------------------------------------------------------------- */
IF DB_ID(N'UKTrainRides') IS NULL CREATE DATABASE UKTrainRides;
GO
USE UKTrainRides;
GO
IF SCHEMA_ID(N'stg') IS NULL EXEC('CREATE SCHEMA stg');
GO
IF SCHEMA_ID(N'dw')  IS NULL EXEC('CREATE SCHEMA dw');
GO

/* ---------------------------------------------------------------------
   2) LOAD RAW CSV  (everything stored as text, no cleaning yet)
   --------------------------------------------------------------------- */
DROP TABLE IF EXISTS stg.railway_raw;
GO
CREATE TABLE stg.railway_raw (
    RowNum                INT IDENTITY(1,1) NOT NULL PRIMARY KEY,
    [Transaction ID]      NVARCHAR(100),
    [Date of Purchase]    NVARCHAR(50),
    [Time of Purchase]    NVARCHAR(50),
    [Purchase Type]       NVARCHAR(50),
    [Payment Method]      NVARCHAR(50),
    [Railcard]            NVARCHAR(50),
    [Ticket Class]        NVARCHAR(50),
    [Ticket Type]         NVARCHAR(50),
    [Price]               NVARCHAR(50),
    [Departure Station]   NVARCHAR(100),
    [Arrival Destination] NVARCHAR(100),
    [Date of Journey]     NVARCHAR(50),
    [Departure Time]      NVARCHAR(50),
    [Arrival Time]        NVARCHAR(50),
    [Actual Arrival Time] NVARCHAR(50),
    [Journey Status]      NVARCHAR(50),
    [Reason for Delay]    NVARCHAR(100),
    [Refund Request]      NVARCHAR(50)
);
GO
-- The view hides RowNum so BULK INSERT can match the 18 CSV columns.
CREATE OR ALTER VIEW stg.railway_load AS
SELECT [Transaction ID],[Date of Purchase],[Time of Purchase],[Purchase Type],[Payment Method],
       [Railcard],[Ticket Class],[Ticket Type],[Price],[Departure Station],[Arrival Destination],
       [Date of Journey],[Departure Time],[Arrival Time],[Actual Arrival Time],[Journey Status],
       [Reason for Delay],[Refund Request]
FROM stg.railway_raw;
GO
-- BULK INSERT cannot take a variable, so the statement is built as text.
DECLARE @csv NVARCHAR(500) = CAST(SESSION_CONTEXT(N'csv_path') AS NVARCHAR(500));
IF @csv IS NULL THROW 50001, 'csv_path is not set. Run the EXEC sp_set_session_context line at the top first.', 1;
DECLARE @sql NVARCHAR(MAX) =
    N'BULK INSERT stg.railway_load FROM ''' + REPLACE(@csv, '''', '''''') + N'''
      WITH (FORMAT = ''CSV'', FIRSTROW = 2, FIELDTERMINATOR = '','', ROWTERMINATOR = ''0x0d0a'',
            CODEPAGE = ''65001'', TABLOCK);';
EXEC (@sql);
GO

/* ---------------------------------------------------------------------
   3) CLEANING VIEW  (types, trimming, reason names, actions)
   --------------------------------------------------------------------- */
CREATE OR ALTER VIEW stg.railway_clean AS
WITH t AS (
    SELECT
        RowNum,
        [Transaction ID]                                   AS TransactionID,
        CAST([Date of Purchase] AS date)                   AS DateOfPurchase,
        CAST([Time of Purchase] AS time(0))                AS TimeOfPurchase,
        [Purchase Type]                                    AS PurchaseType,
        [Payment Method]                                   AS PaymentMethod,
        [Railcard]                                         AS Railcard,
        [Ticket Class]                                     AS TicketClass,
        [Ticket Type]                                      AS TicketType,
        CAST([Price] AS int)                               AS Price,
        [Departure Station]                                AS DepartureStation,
        [Arrival Destination]                              AS ArrivalDestination,
        CAST([Date of Journey] AS date)                    AS DateOfJourney,
        CAST([Departure Time] AS time(0))                  AS DepartureTime,
        CAST([Arrival Time] AS time(0))                    AS ArrivalTime,
        CAST(NULLIF(LTRIM(RTRIM([Actual Arrival Time])), '') AS time(0)) AS ActualArrivalTime,
        [Journey Status]                                   AS JourneyStatus,
        [Refund Request]                                   AS RefundRequest,
        LOWER(LTRIM(RTRIM(ISNULL([Reason for Delay], '')))) AS ReasonKey,
        LTRIM(RTRIM(ISNULL([Reason for Delay], '')))        AS ReasonRaw
    FROM stg.railway_raw
), r AS (
    SELECT t.*,
        CASE ReasonKey
            WHEN ''                   THEN 'No Delay'
            WHEN 'weather'            THEN 'Weather'
            WHEN 'weather conditions' THEN 'Weather'
            WHEN 'signal failure'     THEN 'Signal Failure'
            WHEN 'technical issue'    THEN 'Technical Issue'
            WHEN 'staffing'           THEN 'Staffing'
            WHEN 'staff shortage'     THEN 'Staff Shortage'
            WHEN 'traffic'            THEN 'Traffic'
            ELSE ReasonRaw
        END AS ReasonForDelay
    FROM t
)
SELECT r.*,
    CASE
        WHEN JourneyStatus = 'On Time' THEN 'No Action Needed'
        WHEN RefundRequest = 'Yes' THEN CASE WHEN JourneyStatus = 'Delayed' THEN 'Delay refund' ELSE 'Full refund' END
        ELSE                            CASE WHEN JourneyStatus = 'Delayed' THEN 'Delay voucher' ELSE 'Free rebooking' END
    END AS CustomerAction,
    CASE
        WHEN JourneyStatus = 'On Time'            THEN 'No Follow-up Required'
        WHEN ReasonForDelay = 'Technical Issue'   THEN 'Maintenance follow-up'
        WHEN ReasonForDelay = 'Signal Failure'    THEN 'Signalling incident report'
        WHEN ReasonForDelay = 'Weather'           THEN 'Weather alert'
        WHEN ReasonForDelay = 'Staffing'          THEN 'Rostering review'
        WHEN ReasonForDelay = 'Staff Shortage'    THEN 'Reserve crew deployment'
        ELSE                                           'Timetable review'
    END AS FollowUpAction
FROM r;
GO

/* ---------------------------------------------------------------------
   4) DIMENSION TABLES
   --------------------------------------------------------------------- */
DROP TABLE IF EXISTS dw.Capacity;   -- depends on Fact/Dim Station, so dropped first
DROP TABLE IF EXISTS dw.Feedback;
DROP TABLE IF EXISTS dw.Fact;
DROP TABLE IF EXISTS dw.[Dim Purchase], dw.[Dim Payment], dw.[Dim Railcard], dw.[Dim Ticket Class],
                     dw.[Dim Ticket Type], dw.[Dim Departure Station], dw.[Dim Arrival Station], dw.[Dim Status], dw.[Dim Refund],
                     dw.[Dim Reason], dw.[Dim customer Action], dw.[Dim Follow-up-Action],
                     dw.[Dim Date], dw.[Dim Time], dw.[Dim Delay Bucket];
GO

CREATE TABLE dw.[Dim Purchase]  ([Purchase Type]  NVARCHAR(50)  NOT NULL, [Purchase ID]  INT NOT NULL PRIMARY KEY);
CREATE TABLE dw.[Dim Payment]   ([Payment Method] NVARCHAR(50)  NOT NULL, [Payment ID]   INT NOT NULL PRIMARY KEY);
CREATE TABLE dw.[Dim Railcard]  ([Railcard]       NVARCHAR(50)  NOT NULL, [Railcard ID]  INT NOT NULL PRIMARY KEY);
CREATE TABLE dw.[Dim Ticket Class] ([Ticket Class] NVARCHAR(50) NOT NULL, [Ticket Class ID] INT NOT NULL PRIMARY KEY);
CREATE TABLE dw.[Dim Ticket Type]  ([Ticket Type]  NVARCHAR(50) NOT NULL, [Ticket Type ID]  INT NOT NULL PRIMARY KEY);
CREATE TABLE dw.[Dim Departure Station] ([Departure Station] NVARCHAR(100) NOT NULL, [Departure Station ID] INT NOT NULL PRIMARY KEY);
CREATE TABLE dw.[Dim Arrival Station]   ([Arrival Station]   NVARCHAR(100) NOT NULL, [Arrival Station ID]   INT NOT NULL PRIMARY KEY);
CREATE TABLE dw.[Dim Status]    ([Journey Status] NVARCHAR(50)  NOT NULL, [Status ID]    INT NOT NULL PRIMARY KEY);
CREATE TABLE dw.[Dim Refund]    ([Refund Request] NVARCHAR(50)  NOT NULL, [Refund ID]    INT NOT NULL PRIMARY KEY);
CREATE TABLE dw.[Dim customer Action]   ([Customer Action]  NVARCHAR(100) NOT NULL, [Customer Action ID] INT NOT NULL PRIMARY KEY);
CREATE TABLE dw.[Dim Follow-up-Action]  ([Follow-up Action] NVARCHAR(100) NOT NULL, [Follow Action ID]    INT NOT NULL PRIMARY KEY);
GO

-- Each dimension = distinct values, numbered in order of first appearance.
INSERT dw.[Dim Purchase]  SELECT PurchaseType,  ROW_NUMBER() OVER (ORDER BY MIN(RowNum)) FROM stg.railway_clean GROUP BY PurchaseType;
INSERT dw.[Dim Payment]   SELECT PaymentMethod, ROW_NUMBER() OVER (ORDER BY MIN(RowNum)) FROM stg.railway_clean GROUP BY PaymentMethod;
INSERT dw.[Dim Railcard]  SELECT Railcard,      ROW_NUMBER() OVER (ORDER BY MIN(RowNum)) FROM stg.railway_clean GROUP BY Railcard;
INSERT dw.[Dim Ticket Class] SELECT TicketClass, ROW_NUMBER() OVER (ORDER BY MIN(RowNum)) FROM stg.railway_clean GROUP BY TicketClass;
INSERT dw.[Dim Ticket Type]  SELECT TicketType,  ROW_NUMBER() OVER (ORDER BY MIN(RowNum)) FROM stg.railway_clean GROUP BY TicketType;
INSERT dw.[Dim Status]    SELECT JourneyStatus,  ROW_NUMBER() OVER (ORDER BY MIN(RowNum)) FROM stg.railway_clean GROUP BY JourneyStatus;
INSERT dw.[Dim Refund]    SELECT RefundRequest,  ROW_NUMBER() OVER (ORDER BY MIN(RowNum)) FROM stg.railway_clean GROUP BY RefundRequest;
INSERT dw.[Dim customer Action]  SELECT CustomerAction,   ROW_NUMBER() OVER (ORDER BY MIN(RowNum)) FROM stg.railway_clean GROUP BY CustomerAction;
INSERT dw.[Dim Follow-up-Action] SELECT FollowUpAction,   ROW_NUMBER() OVER (ORDER BY MIN(RowNum)) FROM stg.railway_clean GROUP BY FollowUpAction;
GO

-- Each station dimension has its OWN numbering (Departure 1..12, Arrival 1..32),
-- in order of first appearance in the data.
INSERT dw.[Dim Departure Station]
SELECT DepartureStation, ROW_NUMBER() OVER (ORDER BY MIN(RowNum)) FROM stg.railway_clean GROUP BY DepartureStation;
INSERT dw.[Dim Arrival Station]
SELECT ArrivalDestination, ROW_NUMBER() OVER (ORDER BY MIN(RowNum)) FROM stg.railway_clean GROUP BY ArrivalDestination;
GO

-- Department / solution are typed by hand. Success Rate is NOT typed: it is calculated
-- from customer feedback after the Fact table is built (see section 5b).
CREATE TABLE dw.[Dim Reason] (
    [Reason for Delay]   NVARCHAR(50)  NOT NULL,
    [Department]         NVARCHAR(100) NOT NULL,
    [Proposed Solution]  NVARCHAR(200) NOT NULL,
    [Reason ID]          INT           NOT NULL PRIMARY KEY,
    [Feedback Responses] INT           NOT NULL DEFAULT 0,   -- filled from dw.Feedback (5b)
    [Resolved Responses] INT           NOT NULL DEFAULT 0,   -- filled from dw.Feedback (5b)
    [Success Rate]       DECIMAL(3,2)  NOT NULL              -- = Resolved / Feedback (5b)
);
INSERT dw.[Dim Reason] ([Reason for Delay],[Department],[Proposed Solution],[Success Rate],[Reason ID]) VALUES
 (N'No Delay',       N'None',                        N'No action needed',                                0.00, 1),
 (N'Signal Failure', N'Signalling & Infrastructure', N'Preventive signal maintenance and backup system', 0.00, 2),
 (N'Technical Issue',N'Maintenance & Engineering',   N'Scheduled inspection and predictive maintenance', 0.00, 3),
 (N'Weather',        N'Network Planning',            N'Early warning and alternative schedules',         0.00, 4),
 (N'Staffing',       N'Operations Control',          N'Better crew rostering and shift allocation',      0.00, 5),
 (N'Staff Shortage', N'HR & Workforce Planning',     N'Reserve crew and recruitment planning',           0.00, 6),
 (N'Traffic',        N'Operations Control',          N'Route management and peak-hour planning',         0.00, 7);
GO

-- Delay buckets (typed by hand; IDs 1-6 are used by the Fact table).
CREATE TABLE dw.[Dim Delay Bucket] (
    [Delay Bucket ID] INT          NOT NULL PRIMARY KEY,
    [Delay Bucket]    NVARCHAR(20) NOT NULL
);
INSERT dw.[Dim Delay Bucket] VALUES
 (1, N'On Time'), (2, N'1-15 min'), (3, N'16-30 min'),
 (4, N'31-60 min'), (5, N'60+ min'), (6, N'Cancelled');
GO

CREATE TABLE dw.[Dim Date] (
    [Date]         DATE         NOT NULL PRIMARY KEY,
    [Year]         INT          NOT NULL,
    [Month]        INT          NOT NULL,
    [Month name]   NVARCHAR(20) NOT NULL,
    [Quarter]      INT          NOT NULL,
    [Week of year] INT          NOT NULL,
    [Day]          INT          NOT NULL,
    [Day name]     NVARCHAR(20) NOT NULL
);
WITH d AS (
    SELECT DateOfPurchase AS d FROM stg.railway_clean
    UNION
    SELECT DateOfJourney  AS d FROM stg.railway_clean
)
INSERT dw.[Dim Date]
SELECT d, YEAR(d), MONTH(d), DATENAME(MONTH, d), DATEPART(QUARTER, d),
       DATEPART(WEEK, d), DAY(d), DATENAME(WEEKDAY, d)
FROM d;
GO

-- One row per minute of the day (0..1439).
CREATE TABLE dw.[Dim Time] (
    [Time Key] INT NOT NULL PRIMARY KEY,
    [Hour]     INT NOT NULL,
    [Minute]   INT NOT NULL,
    [Time]     CHAR(5) NOT NULL
);
WITH n AS (
    SELECT TOP (1440) ROW_NUMBER() OVER (ORDER BY (SELECT NULL)) - 1 AS k
    FROM sys.all_objects a CROSS JOIN sys.all_objects b
)
INSERT dw.[Dim Time]
SELECT k, k / 60, k % 60,
       RIGHT('0' + CAST(k / 60 AS varchar(2)), 2) + ':' + RIGHT('0' + CAST(k % 60 AS varchar(2)), 2)
FROM n;
GO

/* ---------------------------------------------------------------------
   5) FACT TABLE  (one row per ticket; only IDs + numbers + times)
   --------------------------------------------------------------------- */
CREATE TABLE dw.Fact (
    [Transaction ID]       NVARCHAR(100) NOT NULL PRIMARY KEY,
    [Date of Purchase]     DATE    NOT NULL,
    [Time of Purchase]     TIME(0) NOT NULL,
    [Price]                INT     NOT NULL,
    [Date of Journey]      DATE    NOT NULL,
    [Departure Time]       TIME(0) NOT NULL,
    [Arrival Time]         TIME(0) NOT NULL,
    [Actual Arrival Time]  TIME(0) NULL,
    [Purchase ID]          INT NOT NULL,
    [Payment ID]           INT NOT NULL,
    [Railcard ID]          INT NOT NULL,
    [Ticket Class ID]      INT NOT NULL,
    [Ticket Type ID]       INT NOT NULL,
    [Departure Station ID] INT NOT NULL,
    [Arrival Station ID]   INT NOT NULL,
    [Status ID]            INT NOT NULL,
    [Refund ID]            INT NOT NULL,
    [Reason ID]            INT NOT NULL,
    [Customer Action ID]   INT NOT NULL,
    [Follow Action ID]     INT NOT NULL,
    [Delay Minutes]        INT NULL,
    [Delay Bucket ID]      INT NOT NULL,   -- -> Dim Delay Bucket
    [Departure Time Key]   INT NOT NULL,   -- -> Dim Time (minute of day)
    [Capacity Key]         INT NOT NULL    -- -> Capacity (station*100 + hour)
);
GO
WITH f AS (
    SELECT c.*,
           pu.[Purchase ID], pa.[Payment ID], rc.[Railcard ID], tc.[Ticket Class ID], tt.[Ticket Type ID],
           sd.[Departure Station ID] AS DepStationID, sa.[Arrival Station ID] AS ArrStationID,
           st.[Status ID], rf.[Refund ID], rs.[Reason ID], ca.[Customer Action ID], fu.[Follow Action ID],
           x.d AS RawDelay
    FROM stg.railway_clean c
    LEFT JOIN dw.[Dim Purchase]         pu ON pu.[Purchase Type]    = c.PurchaseType
    LEFT JOIN dw.[Dim Payment]          pa ON pa.[Payment Method]   = c.PaymentMethod
    LEFT JOIN dw.[Dim Railcard]         rc ON rc.[Railcard]         = c.Railcard
    LEFT JOIN dw.[Dim Ticket Class]     tc ON tc.[Ticket Class]     = c.TicketClass
    LEFT JOIN dw.[Dim Ticket Type]      tt ON tt.[Ticket Type]      = c.TicketType
    LEFT JOIN dw.[Dim Departure Station] sd ON sd.[Departure Station] = c.DepartureStation
    LEFT JOIN dw.[Dim Arrival Station]   sa ON sa.[Arrival Station]   = c.ArrivalDestination
    LEFT JOIN dw.[Dim Status]           st ON st.[Journey Status]   = c.JourneyStatus
    LEFT JOIN dw.[Dim Refund]           rf ON rf.[Refund Request]   = c.RefundRequest
    LEFT JOIN dw.[Dim Reason]           rs ON rs.[Reason for Delay] = c.ReasonForDelay
    LEFT JOIN dw.[Dim customer Action]  ca ON ca.[Customer Action]  = c.CustomerAction
    LEFT JOIN dw.[Dim Follow-up-Action] fu ON fu.[Follow-up Action] = c.FollowUpAction
    -- delay in minutes = actual arrival - planned arrival
    CROSS APPLY (SELECT CASE WHEN c.ActualArrivalTime IS NULL THEN NULL
                             ELSE CAST(ROUND(DATEDIFF(SECOND, c.ArrivalTime, c.ActualArrivalTime) / 60.0, 0) AS int) END AS d) x
), g AS (
    SELECT f.*,
           -- trips that cross midnight give a big negative number: add 24h back
           CASE WHEN RawDelay IS NULL THEN NULL
                WHEN RawDelay < -720 THEN RawDelay + 1440
                ELSE RawDelay END AS DelayMin
    FROM f
)
INSERT dw.Fact
SELECT TransactionID, DateOfPurchase, TimeOfPurchase, Price, DateOfJourney, DepartureTime, ArrivalTime, ActualArrivalTime,
       [Purchase ID], [Payment ID], [Railcard ID], [Ticket Class ID], [Ticket Type ID],
       DepStationID, ArrStationID, [Status ID], [Refund ID], [Reason ID], [Customer Action ID], [Follow Action ID],
       DelayMin,
       CASE WHEN JourneyStatus = 'Cancelled' THEN 6
            WHEN DelayMin IS NULL OR DelayMin <= 0 THEN 1
            WHEN DelayMin <= 15 THEN 2
            WHEN DelayMin <= 30 THEN 3
            WHEN DelayMin <= 60 THEN 4
            ELSE 5 END,
       DATEPART(HOUR, DepartureTime) * 60 + DATEPART(MINUTE, DepartureTime),
       DepStationID * 100 + DATEPART(HOUR, DepartureTime)
FROM g;
GO

/* ---------------------------------------------------------------------
   5b) CUSTOMER FEEDBACK  ->  Success Rate per reason
   Success Rate = resolved answers / all answers (calculated, not typed).
   --------------------------------------------------------------------- */
CREATE TABLE dw.Feedback (
    [Feedback ID]        INT           NOT NULL PRIMARY KEY,
    [Transaction ID]     NVARCHAR(100) NOT NULL,   -- the affected trip (Fact)
    [Reason ID]          INT           NOT NULL,   -- why it was affected (Dim Reason)
    [Issue Resolved]     NVARCHAR(3)   NOT NULL,   -- 'Yes' / 'No'
    [Satisfaction Score] INT           NOT NULL    -- 1 (bad) .. 5 (excellent)
);
GO
-- SIMULATED SURVEY (the CSV has no feedback). Only the numbers in the VALUES list below are
-- assumptions: the share of survey answers that say "issue resolved", per reason. Change them freely.
-- Everything else is rule-based and repeatable (same result on every run).
WITH resp AS (            -- 70% of Delayed/Cancelled customers answered the survey
    SELECT f.[Transaction ID], f.[Reason ID]
    FROM dw.Fact f
    JOIN dw.[Dim Status] st ON st.[Status ID] = f.[Status ID]
    WHERE st.[Journey Status] IN ('Delayed','Cancelled')
      AND ABS(CHECKSUM(f.[Transaction ID], N'resp')) % 100 < 70
), ranked AS (
    SELECT p.*,
           ROW_NUMBER() OVER (PARTITION BY p.[Reason ID]
                              ORDER BY CHECKSUM(p.[Transaction ID], N'res'), p.[Transaction ID]) AS rn,
           COUNT(*) OVER (PARTITION BY p.[Reason ID]) AS n
    FROM resp p
), flagged AS (
    SELECT k.*, CASE WHEN k.rn <= ROUND(k.n * a.Rate, 0) THEN 1 ELSE 0 END AS Resolved
    FROM ranked k
    JOIN dw.[Dim Reason] r ON r.[Reason ID] = k.[Reason ID]
    JOIN (VALUES (N'Signal Failure', 0.40), (N'Technical Issue', 0.50), (N'Weather', 0.10),
                 (N'Staffing', 0.45), (N'Staff Shortage', 0.60), (N'Traffic', 0.35))
         a([Reason for Delay], Rate) ON a.[Reason for Delay] = r.[Reason for Delay]
)
INSERT dw.Feedback
SELECT ROW_NUMBER() OVER (ORDER BY [Transaction ID]), [Transaction ID], [Reason ID],
       CASE WHEN Resolved = 1 THEN 'Yes' ELSE 'No' END,
       CASE WHEN Resolved = 1 THEN 4 + CASE WHEN ABS(CHECKSUM([Transaction ID], N'sc')) % 100 < 55 THEN 1 ELSE 0 END
            ELSE 1 + ABS(CHECKSUM([Transaction ID], N'sc')) % 3 END
FROM flagged;
GO
UPDATE r
SET [Feedback Responses] = x.n,
    [Resolved Responses] = x.s,
    [Success Rate]       = CAST(x.s * 1.0 / x.n AS DECIMAL(3,2))
FROM dw.[Dim Reason] r
JOIN (SELECT [Reason ID], COUNT(*) AS n,
             SUM(CASE WHEN [Issue Resolved] = 'Yes' THEN 1 ELSE 0 END) AS s
      FROM dw.Feedback GROUP BY [Reason ID]) x ON x.[Reason ID] = r.[Reason ID];
GO

/* ---------------------------------------------------------------------
   6) CAPACITY TABLE  (avg tickets per station per hour + load level)
   --------------------------------------------------------------------- */
CREATE TABLE dw.Capacity (
    [Departure Station ID] INT           NOT NULL,
    [Departure Station]    NVARCHAR(100) NOT NULL,
    [Departure Hour]       INT           NOT NULL,
    [AVG Tickets]          FLOAT         NOT NULL,
    [Load Index]           FLOAT         NOT NULL,
    [Load Category]        NVARCHAR(20)  NOT NULL,
    [Capacity Key]         INT           NOT NULL UNIQUE,
    CONSTRAINT PK_Capacity PRIMARY KEY ([Departure Station ID], [Departure Hour])
);
GO
WITH daily AS (
    SELECT [Departure Station ID], [Date of Journey],
           DATEPART(HOUR, [Departure Time]) AS h,
           COUNT(*) AS Tickets
    FROM dw.Fact
    GROUP BY [Departure Station ID], [Date of Journey], DATEPART(HOUR, [Departure Time])
), avgd AS (
    SELECT [Departure Station ID], h, AVG(CAST(Tickets AS float)) AS AvgTickets
    FROM daily
    GROUP BY [Departure Station ID], h
), idx AS (
    SELECT a.*, a.AvgTickets / MAX(a.AvgTickets) OVER () AS LoadIndex
    FROM avgd a
)
INSERT dw.Capacity
SELECT i.[Departure Station ID], s.[Departure Station], i.h, i.AvgTickets, i.LoadIndex,
       CASE WHEN i.LoadIndex < 0.1 THEN 'Empty'
            WHEN i.LoadIndex < 0.2 THEN 'Balanced'
            ELSE 'Crowded' END,
       i.[Departure Station ID] * 100 + i.h
FROM idx i
JOIN dw.[Dim Departure Station] s ON s.[Departure Station ID] = i.[Departure Station ID];
GO

/* ---------------------------------------------------------------------
   7) FINAL CHECKS  (compare with the expected values)
   --------------------------------------------------------------------- */
SELECT 'fact_rows (expect 31653)'          AS check_name, COUNT(*)            AS result FROM dw.Fact
UNION ALL SELECT 'total_revenue (expect 741921)',          SUM(CAST(Price AS bigint)) FROM dw.Fact
UNION ALL SELECT 'capacity_rows (expect 199)',             COUNT(*)            FROM dw.Capacity
UNION ALL SELECT 'delayed_trips (expect 2292)',            COUNT(*) FROM dw.Fact f JOIN dw.[Dim Status] s ON s.[Status ID] = f.[Status ID] WHERE s.[Journey Status] = 'Delayed'
UNION ALL SELECT 'cancelled_trips (expect 1880)',          COUNT(*) FROM dw.Fact f JOIN dw.[Dim Status] s ON s.[Status ID] = f.[Status ID] WHERE s.[Journey Status] = 'Cancelled'
UNION ALL SELECT 'orphan_capacity_keys (expect 0)',        COUNT(*) FROM dw.Fact f LEFT JOIN dw.Capacity c ON c.[Capacity Key] = f.[Capacity Key] WHERE c.[Capacity Key] IS NULL;

SELECT [Reason for Delay], [Feedback Responses], [Resolved Responses], [Success Rate] FROM dw.[Dim Reason] ORDER BY [Reason ID];

SELECT b.[Delay Bucket], COUNT(*) AS trips   -- expect 27499 / 432 / 505 / 1014 / 323 / 1880
FROM dw.Fact f JOIN dw.[Dim Delay Bucket] b ON b.[Delay Bucket ID] = f.[Delay Bucket ID]
GROUP BY b.[Delay Bucket], b.[Delay Bucket ID] ORDER BY b.[Delay Bucket ID];
GO
