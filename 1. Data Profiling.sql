/*
Step 0: Data profiling
Question: What does the data cover, and can it be trusted, before any analysis?
Tables: FactInternetSales, FactResellerSales, FactSalesQuota, DimEmployee
*/

-- I. Data Coverage - 
SELECT
    'FactInternetSales' AS TableName,
    MIN(CAST(OrderDate AS DATE)) AS FirstDate,
    MAX(CAST(OrderDate AS DATE)) AS LastDate,
    COUNT(
        DISTINCT CONCAT(YEAR(OrderDate), MONTH(OrderDate))
    ) AS YearMonths
FROM
    FactInternetSales
UNION ALL
SELECT
    'FactResellerSales',
    MIN(CAST(OrderDate AS DATE)),
    MAX(CAST(OrderDate AS DATE)),
    COUNT(
        DISTINCT CONCAT(YEAR(OrderDate), MONTH(OrderDate))
    )
FROM
    FactResellerSales
UNION ALL
SELECT
    'FactSalesQuota',
    MIN(CAST(Date AS DATE)),
    MAX(CAST(Date AS DATE)),
    COUNT(DISTINCT CONCAT(YEAR(Date), MONTH(Date)))
FROM
    FactSalesQuota;

/* Findings:
1. Internet sales: 2010-12-29 to 2014-01-28, 38 of 38 months present.
2. Reseller sales: 2010-12-29 to 2013-11-29, 33 months. Reseller orders fall on one date per month (see II). 
With +4 days they cover Jan 2011 to Dec 2013 (36 months), so no months are missing.
3. Sales quota: 2010-12-29 to 2013-09-29, 12 dates, one per quarter.
4. Partial years: 2010 (3 days of December) in all tables; 2014 (January,internet only). 
Reseller and quota have none once dates are shifted.
*/

-- II. Monthly Row Counts
-- a. Calendar months (shows the empty Feb, Apr, Jun 2011 for reseller)
SELECT
    'InternetSales' AS SalesChannel,
    YEAR(OrderDate) AS OrderYear,
    MONTH(OrderDate) AS OrderMonth,
    COUNT(*) AS OrderLines,
    COUNT(DISTINCT SalesOrderNumber) AS Orders
FROM
    FactInternetSales
GROUP BY
    YEAR(OrderDate),
    MONTH(OrderDate)
UNION ALL
SELECT
    'ResellerSales',
    YEAR(OrderDate),
    MONTH(OrderDate),
    COUNT(*),
    COUNT(DISTINCT SalesOrderNumber)
FROM
    FactResellerSales
GROUP BY
    YEAR(OrderDate),
    MONTH(OrderDate)
ORDER BY
    SalesChannel,
    OrderYear,
    OrderMonth;

-- b. Date check: reseller order dates in 2011
SELECT
    CAST(OrderDate AS DATE) AS OrderDate,
    CAST(DATEADD(DAY, 4, OrderDate) AS DATE) AS ShiftedDate,
    COUNT(DISTINCT SalesOrderNumber) AS Orders
FROM
    FactResellerSales
WHERE
    OrderDate < '2012-01-01'
GROUP BY
    CAST(OrderDate AS DATE),
    CAST(DATEADD(DAY, 4, OrderDate) AS DATE)
ORDER BY
    OrderDate;

-- c. Validation: shifted months with more than one order date
-- Result: Sep–Dec 2013 each have a second date one day earlier (the 28th)
-- with 1–2 orders; both fall in the same shifted month, so the shift holds.
SELECT
    YEAR(DATEADD(DAY, 4, OrderDate)) AS ShiftedYear,
    MONTH(DATEADD(DAY, 4, OrderDate)) AS ShiftedMonth,
    COUNT(DISTINCT CAST(OrderDate AS DATE)) AS OrderDates
FROM
    FactResellerSales
GROUP BY
    YEAR(DATEADD(DAY, 4, OrderDate)),
    MONTH(DATEADD(DAY, 4, OrderDate))
HAVING
    COUNT(DISTINCT CAST(OrderDate AS DATE)) > 1;

-- d. Monthly Row Counts with Shifted months
SELECT
    'InternetSales' AS SalesChannel,
    YEAR(OrderDate) AS OrderYear,
    MONTH(OrderDate) AS OrderMonth,
    COUNT(*) AS OrderLines,
    COUNT(DISTINCT SalesOrderNumber) AS Orders
FROM
    FactInternetSales
GROUP BY
    YEAR(OrderDate),
    MONTH(OrderDate)
UNION ALL
SELECT
    'ResellerSales',
    YEAR(DATEADD(DAY, 4, OrderDate)),
    MONTH(DATEADD(DAY, 4, OrderDate)),
    COUNT(*),
    COUNT(DISTINCT SalesOrderNumber)
FROM
    FactResellerSales
GROUP BY
    YEAR(DATEADD(DAY, 4, OrderDate)),
    MONTH(DATEADD(DAY, 4, OrderDate))
ORDER BY
    SalesChannel,
    OrderYear,
    OrderMonth;

-- e. Investigation of Sep–Dec 2013 dates
SELECT
    CAST(OrderDate AS DATE) AS OrderDate,
    CAST(DATEADD(DAY, 4, OrderDate) AS DATE) AS ShiftedDate,
    COUNT(DISTINCT SalesOrderNumber) AS Orders,
    COUNT(*) AS OrderLines
FROM
    FactResellerSales AS frs
WHERE
    OrderDate >= '2013-06-01'
GROUP BY
    CAST(OrderDate AS DATE),
    CAST(DATEADD(DAY, 4, OrderDate) AS DATE)
ORDER BY
    OrderDate;

/* Findings:
1. Reseller orders fall on one date per month, on or up to 4 days before the 1st of the month they belong to (e.g. 2011-03-31 = April).
Calendar-month grouping therefore puts two months into Mar, May and Aug 2011 and leaves Feb, Apr and Jun empty. 
No months are missing with dates shifted +4 days, reseller data covers every month from Jan 2011 to Dec 2013. 
FactSalesQuota (III) and FactFinance have the same shift.
2. From Sep 2013, 2 orders per month are dated one day before the main monthly batch; 
both dates land in the same month after the shift.
3. Online orders fall on every day, so the shift moves only a few days' orders across month boundaries; online uses calendar dates.
4. Partial months: online only, Dec 2010 (3 days) and Jan 2014 (to the 28th). Reseller has none once dates are shifted.
5. Online: one product per order until Nov 2012. From Dec 2012, orders and lines per order both rise sharply.
By late 2013 ~2,100 orders/month at ~2.5 lines per order.
6. Reseller: many lines per order throughout. Order counts are lowest in the first month of each quarter, at about half the
other months, in all three years.
*/

-- III. Grain Checks
-- FactInternetSales: one row per order line
SELECT
    SalesOrderNumber,
    SalesOrderLineNumber,
    COUNT(*) AS RowsPerGroup
FROM
    FactInternetSales
GROUP BY
    SalesOrderNumber,
    SalesOrderLineNumber
HAVING
    COUNT(*) > 1;

-- RESULT: PASS (0 rows)
-- FactResellerSales: one row per order line
SELECT
    SalesOrderNumber,
    SalesOrderLineNumber,
    COUNT(*) AS RowsPerGroup
FROM
    FactResellerSales
GROUP BY
    SalesOrderNumber,
    SalesOrderLineNumber
HAVING
    COUNT(*) > 1;

-- RESULT: PASS (0 rows)
-- FactSalesQuota: one row per salesperson per quarter (stored columns)
SELECT
    EmployeeKey,
    CalendarYear AS Year,
    CalendarQuarter AS Quarter,
    COUNT(*) AS RowsPerGroup
FROM
    FactSalesQuota
GROUP BY
    EmployeeKey,
    CalendarYear,
    CalendarQuarter
HAVING
    COUNT(*) > 1;

-- RESULT: FAIL (10 rows: every original salesperson has 2 quotas in Q3 2011)
-- i. Investigation: one example group
SELECT
    *
FROM
    FactSalesQuota
WHERE
    (
        EmployeeKey = 272
        OR EmployeeKey BETWEEN 281 AND 289
    )
    AND CalendarYear = 2011
    AND CalendarQuarter = 3
ORDER BY
    DateKey;

-- Each salesperson has two quotas labeled Q3 2011: 2011-07-01 and 2011-09-29.
-- ii. Investigation: every quota date
SELECT
    DateKey,
    COUNT(*) AS SalespeopleWithQuota,
    SUM(SalesAmountQuota) AS TotalQuota
FROM
    FactSalesQuota
GROUP BY
    DateKey
ORDER BY
    DateKey;

-- 12 dates, one per quarter, each on or up to 4 days before the quarter it is for. Similar to FactResellerSales.
-- iii. Grain check with year and quarter from Date + 4 days
SELECT
    EmployeeKey,
    YEAR(DATEADD(DAY, 4, Date)) AS QuotaYear,
    DATEPART(QUARTER, DATEADD(DAY, 4, Date)) AS QuotaQuarter,
    COUNT(*) AS RowsPerGroup
FROM
    FactSalesQuota
GROUP BY
    EmployeeKey,
    YEAR(DATEADD(DAY, 4, Date)),
    DATEPART(QUARTER, DATEADD(DAY, 4, Date))
HAVING
    COUNT(*) > 1;

-- RESULT: PASS (0 rows)

/* Findings:
1. FactInternetSales: one row per order line. Confirmed (0 rows).
2. FactResellerSales: one row per order line. Confirmed (0 rows).
3. FactSalesQuota: the stored CalendarYear / CalendarQuarter are wrong for 11 of 12 quota dates, 
because each quota is dated on or up to 4 days before the quarter it is for (the same date shift as reseller orders). 
With year and quarter derived from Date + 4 days, the grain holds: one row per salesperson per quarter. 
Later steps use the derived quarter, never the stored columns.
*/

-- IV. Quota Coverage
-- i. Quotas per salesperson
SELECT
    DE.EmployeeKey AS EKey,
    DE.FirstName + ' ' + DE.LastName AS Salesperson,
    COUNT(FSQ.SalesQuotaKey) AS QuotaQuarters,
    CAST(MIN(FSQ.Date) AS DATE) AS FirstQuotaDate,
    CAST(MAX(FSQ.Date) AS DATE) AS LastQuotaDate
FROM
    DimEmployee AS DE
    LEFT OUTER JOIN FactSalesQuota AS FSQ ON FSQ.EmployeeKey = DE.EmployeeKey
WHERE
    DE.SalesPersonFlag = 1
GROUP BY
    DE.EmployeeKey,
    DE.FirstName,
    DE.LastName
ORDER BY
    QuotaQuarters,
    Salesperson;

-- ii. Quota vs reseller sales, salesperson level
-- one row per salesperson with a quota
WITH
    CTE_QuotaSP AS (
        SELECT
            EmployeeKey,
            COUNT(*) AS QuotaQuarters
        FROM
            FactSalesQuota
        GROUP BY
            EmployeeKey
    ),
    -- one row per salesperson with reseller sales
    CTE_ResellerSP AS (
        SELECT
            EmployeeKey,
            COUNT(DISTINCT SalesOrderNumber) AS ResellerOrders
        FROM
            FactResellerSales
        GROUP BY
            EmployeeKey
    )
SELECT
    COALESCE(QSP.EmployeeKey, RSP.EmployeeKey) AS EKey,
    QSP.QuotaQuarters,
    RSP.ResellerOrders,
    CASE
        WHEN QSP.EmployeeKey IS NOT NULL
        AND RSP.EmployeeKey IS NOT NULL THEN 'Both'
        WHEN QSP.EmployeeKey IS NULL
        AND RSP.EmployeeKey IS NOT NULL THEN 'Sales Only'
        ELSE 'Quota Only'
    END AS CoverageStatus
FROM
    CTE_QuotaSP AS QSP
    FULL OUTER JOIN CTE_ResellerSP AS RSP ON RSP.EmployeeKey = QSP.EmployeeKey
ORDER BY
    CoverageStatus,
    EKey;

-- iii. Quota vs reseller sales, salesperson × quarter level
-- Both sides use date + 4 days for year and quarter.
-- one row per salesperson per quarter with a quota
WITH
    CTE_QuotaQuarter AS (
        SELECT
            EmployeeKey,
            YEAR(DATEADD(DAY, 4, Date)) AS Year,
            DATEPART(QUARTER, DATEADD(DAY, 4, Date)) AS Quarter
        FROM
            FactSalesQuota
    ),
    -- one row per salesperson per quarter with reseller sales
    CTE_ResellerQuarter AS (
        SELECT
            EmployeeKey,
            YEAR(DATEADD(DAY, 4, OrderDate)) AS Year,
            DATEPART(QUARTER, DATEADD(DAY, 4, OrderDate)) AS Quarter
        FROM
            FactResellerSales
        GROUP BY
            EmployeeKey,
            YEAR(DATEADD(DAY, 4, OrderDate)),
            DATEPART(QUARTER, DATEADD(DAY, 4, OrderDate))
    ),
    -- one row per salesperson per quarter, either side
    CTE_Combine AS (
        SELECT
            COALESCE(QQ.EmployeeKey, RQ.EmployeeKey) AS EKey,
            COALESCE(QQ.Year, RQ.Year) AS Year,
            COALESCE(QQ.Quarter, RQ.Quarter) AS Quarter,
            CASE
                WHEN QQ.EmployeeKey IS NOT NULL
                AND RQ.EmployeeKey IS NOT NULL THEN 'Both'
                WHEN QQ.EmployeeKey IS NULL
                AND RQ.EmployeeKey IS NOT NULL THEN 'Sales Only'
                ELSE 'Quota Only'
            END AS CoverageStatus
        FROM
            CTE_QuotaQuarter AS QQ
            FULL OUTER JOIN CTE_ResellerQuarter AS RQ ON RQ.EmployeeKey = QQ.EmployeeKey
            AND RQ.Year = QQ.Year
            AND RQ.Quarter = QQ.Quarter
    )
SELECT -- one row per coverage status
    CoverageStatus,
    COUNT(*) AS SalespersonQuarters
FROM
    CTE_Combine
GROUP BY
    CoverageStatus;

-- RESULT: 163 Both, 0 Quota Only, 0 Sales Only.

/* Findings:
1. Quota start: 10 from Q1 2011, 3 from Q1 2012, 1 from Q2 2012, 3 from Q1 2013; all have quotas through Q4 2013 (i). 
   The team grows from 10 to 17, so later steps compare attainment %, not total quota, across years.
2. Salesperson level: all 17 salespeople have both a quota and reseller sales.
3. Salesperson × quarter level, with both sides shifted +4 days: 163 salesperson-quarters, all Both; 
no quarter has a quota without sales or sales without a quota (iii).
4. Before the date shift was found, this check showed 13 sales-only quarters. 9 were the 2010-12-29 batch (initially out of bounds) and
   4 were new salespeople's 29 December batches (the quarter before their first quota started). 
   However, with +4 days, all of them were within our bounds and matched with a quota.
*/

-- V. Profiling notes
/*
DATA SCOPE
1. Internet sales: 2010-12-29 to 2014-01-28, every calendar month present.
2. Reseller sales: one order date per month, 2010-12-29 to 2013-11-29; with +4 days, Jan 2011 to Dec 2013 (36 months, none missing).
3. Sales quota: 12 quarterly quotas, Q1 2011 to Q4 2013, 17 salespeople.

ISSUES (found in profiling)
1. Date shift: reseller orders, quotas and finance records are dated on or up to 4 days before the month or quarter they belong to.
Therefore, derive month, quarter and year from date + 4 days.
2. Quota CalendarYear and CalendarQuarter are wrong because of the shift (III). Therefore, never use the stored columns.
3. Online partial months: Dec 2010 (3 days) and Jan 2014 (to the 28th). Therefore, Reporting period runs 2011-01-01 to 2013-12-31.
4. Quota coverage is complete once dates are shifted: 163 salesperson- quarters, all with both quota and sales. 

POSSIBLE TRAPS
1. FactFinance: budget covers Jan–Dec 2011 (12 months, dates shifted) and only part of the organizations and accounts; 
   mixes balance sheet and P&L accounts.
2. DimProduct has several versions per product. Therefore, group by key.
3. Two resellers share a name. Therefore, group by ResellerKey.
4. DimEmployee has several rows per person. Therefore, use CurrentFlag = 1 when listing.
5. DimGeography. Therefore, join only on GeographyKey.
6. Never join two fact tables row to row. Therefore, summarize each to a shared grain first, then join.

DECISIONS
1. Reseller months, quarters and years come from OrderDate + 4 days; online from the calendar order date.
2. Reporting period: full years 2011, 2012, 2013 (through 2013-12-31). No partial periods remain for either channel.
3. Analysis 3: all 12 quarters (Q1 2011–Q4 2013) complete.
4. Analysis 4: FactFinance months from Date + 4 days; budget covers Jan–Dec 2011 (12 months).
*/