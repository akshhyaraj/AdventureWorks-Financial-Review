/*
Analysis 3: Sales plan vs actual
Question: How did reseller sales perform against quota by quarter?
Tables:   FactSalesQuota, FactResellerSales, DimEmployee, DimSalesTerritory 
Period:   Q1 2011 to Q4 2013, all 12 quarters complete. Quota and reseller dates use date + 4 days (profiling II, III).
Note:     Run 3.1–3.3 first in each session; 3.4–3.6 read from #PVA.
Approach: Quota and sales are summarized separately to salesperson × quarter, then joined. The two fact tables are never joined row to row.
*/
-- I. Quarterly Quota
-- Creating a Temporary Table as the following info is required for future steps.
-- one row per salesperson per quarter (with adjusted quarters and years).
DROP TABLE IF EXISTS #QuotaBase;

SELECT
    YEAR(DATEADD(DAY, 4, Date)) AS Year,
    DATEPART(QUARTER, DATEADD(DAY, 4, Date)) AS Quarter,
    EmployeeKey AS Ekey,
    SUM(SalesAmountQuota) AS TotalQuota
INTO
    #QuotaBase
FROM
    FactSalesQuota
GROUP BY
    YEAR(DATEADD(DAY, 4, Date)),
    DATEPART(QUARTER, DATEADD(DAY, 4, Date)),
    EmployeeKey;

/* Result:
- #QuotaBase: 163 rows, one per salesperson per quarter, Q1 2011 to Q4 2013 (17 salespeople).
*/

--II. Quarterly Actuals
-- Creating a Temporary Table as the following info is required for future steps.
-- one row per salesperson per quarter.
DROP TABLE IF EXISTS #ResellerBase;

SELECT
    YEAR(DATEADD(DAY, 4, OrderDate)) AS Year,
    DATEPART(QUARTER, DATEADD(DAY, 4, OrderDate)) AS Quarter,
    EmployeeKey AS Ekey,
    SUM(SalesAmount) AS ActualResellerSales
INTO
    #ResellerBase
FROM
    FactResellerSales
WHERE
    DATEADD(DAY, 4, OrderDate) >= '2011-01-01'
    AND DATEADD(DAY, 4, OrderDate) < '2014-01-01'
GROUP BY
    YEAR(DATEADD(DAY, 4, OrderDate)),
    DATEPART(QUARTER, DATEADD(DAY, 4, OrderDate)),
    EmployeeKey;

/* Result:
- #ResellerBase: 163 rows, one per salesperson per quarter with reseller sales, Q1 2011 to Q4 2013.
*/

-- III. Plan Vs. Actual
-- Creating a Temporary Table as the following info is required for future steps.
DROP TABLE IF EXISTS #PVA;

SELECT
    COALESCE(QB.Year, RB.Year) AS Year,
    COALESCE(QB.Quarter, RB.Quarter) AS Quarter,
    COALESCE(QB.Ekey, RB.Ekey) AS EKey,
    DE.FirstName + ' ' + DE.LastName AS SalesPerson,
    DE.SalesTerritoryKey AS STKey,
    QB.TotalQuota AS Quota,
    RB.ActualResellerSales AS Actuals,
    (RB.ActualResellerSales - QB.TotalQuota) AS Variance$,
    CAST(
        RB.ActualResellerSales * 100.0 / NULLIF(QB.TotalQuota, 0) AS DECIMAL(5, 1)
    ) AS AttainmentPerc,
    CASE
        WHEN QB.Ekey IS NOT NULL
        AND RB.EKey IS NOT NULL THEN 'Both'
        WHEN QB.Ekey IS NULL
        AND RB.EKey IS NOT NULL THEN 'Sales Only'
        ELSE 'Quota Only'
    END AS Status
INTO
    #PVA
FROM
    #QuotaBase AS QB
    FULL OUTER JOIN #ResellerBase AS RB ON RB.EKey = QB.Ekey
    AND RB.Year = QB.YEAR
    AND RB.Quarter = QB.Quarter
    LEFT JOIN DimEmployee AS DE ON DE.EmployeeKey = COALESCE(QB.Ekey, RB.Ekey)
    AND DE.SalesPersonFlag = 1;

-- Validation 1: rows by status and period
SELECT
    Status,
    COUNT(*) AS SalespersonQuarters
FROM
    #PVA
GROUP BY
    Status
ORDER BY
    Status;

-- Validation 2: Every row has a name
SELECT
    COUNT(*) AS RowsWithoutName
FROM
    #PVA
WHERE
    SalesPerson IS NULL;

-- Validation 3: Totals match the base tables
SELECT
    'Quota' AS Measure,
    '#PVA' AS Source,
    SUM(Quota) AS Total
FROM
    #PVA
UNION ALL
SELECT
    'Quota' AS Measure,
    '#QuotaBase' AS Source,
    SUM(TotalQuota) AS Total
FROM
    #QuotaBase
UNION ALL
SELECT
    'Actuals' AS Measure,
    '#PVA' AS Source,
    SUM(Actuals) AS Total
FROM
    #PVA
UNION ALL
SELECT
    'Actuals' AS Measure,
    '#ResellerBase' AS Source,
    SUM(ActualResellerSales) AS Total
FROM
    #ResellerBase;

/* Findings:
1. #PVA: 163 rows, one per salesperson per quarter, Q1 2011 to Q4 2013. 
   All 163 have both a quota and reseller sales (no quota-only or sales-only quarters), so attainment can be calculated for every row.
2. Validation: every row has a name; total quota (95.71M) and actuals (80.45M) match #QuotaBase and #ResellerBase.
3. All 12 quarters are complete for both quotas and sales once dates are shifted +4 days, so no quarters are excluded.
4. Before the date shift was found, this step showed 4 sales-only quarters. With the shift, they fall in the same quarter as the first quota.
*/

-- IV. Company View
-- One row per quarter
WITH
    CTE_RollUp AS (
        SELECT
            Year,
            Quarter,
            SUM(Quota) AS Quota,
            SUM(Actuals) AS Actuals,
            (SUM(Actuals) - SUM(Quota)) AS Var$,
            CAST(
                SUM(Actuals) * 100.0 / NULLIF(SUM(Quota), 0) AS DECIMAL(5, 1)
            ) AS AttainmentPerc
        FROM
            #PVA
        GROUP BY
            Year,
            Quarter
    )
SELECT
    Year,
    Quarter,
    Quota,
    Actuals,
    Var$,
    AttainmentPerc,
    (
        AttainmentPerc - LAG(AttainmentPerc) OVER (
            ORDER BY
                Year,
                Quarter
        )
    ) AS QoQChngInAttainment
FROM
    CTE_RollUp
ORDER BY
    Year,
    Quarter;

/* Findings:
1. The team missed quota in all 12 quarters (Q1 2011–Q4 2013). Attainment ranged from 79.6% (Q1 2013) to 89.1% (Q3 2012).
2. Attainment is consistently in the low-to-high 80s; the best quarter each year is Q3 in 2012 (89.1%) and 2013 (88.2%), Q2 in 2011 (86.6%).
3. Quotas and actual sales follow the same seasonal shape: both are highest in Q1 (2013: quota 13.73M, actual 10.93M) 
   and lowest in Q3 (8.05M, 7.10M). The targets follow sales seasonality, but are consistently set 10–20% above what the team achieves.
4. Largest shortfalls: Q1 2013 (−2.81M), Q2 2013 (−1.82M), Q1 2012 (−1.66M) and Q2 2012 (−1.61M).
5. Before the date shift was found, quarterly actuals were about one month out of line with quotas, which created a false pattern .
*/

-- V. Salesperson Ranking
-- Attainment per Salesperson for 2012 & 2013.
WITH
    CTE_APS AS (
        SELECT
            Year,
            EKey,
            SalesPerson,
            COUNT(*) AS Quarters,
            SUM(Quota) AS Quota,
            SUM(Actuals) AS Actuals,
            CAST(
                SUM(Actuals) * 100.0 / NULLIF(SUM(Quota), 0) AS DECIMAL(5, 1)
            ) AS AttainmentPerc
        FROM
            #PVA
        WHERE
            Year IN (2012, 2013)
        GROUP BY
            Year,
            EKey,
            SalesPerson
    ),
    CTE_Status AS (
        SELECT
            *,
            CASE
                WHEN AttainmentPerc >= 100.0 THEN 'Above Plan'
                WHEN AttainmentPerc >= 90.0 THEN 'Near Plan'
                ELSE 'Below Plan'
            END AS PlanStatus
        FROM
            CTE_APS
    )
SELECT
    Year,
    SalesPerson,
    Quarters,
    Quota,
    Actuals,
    AttainmentPerc,
    PlanStatus,
    RANK() OVER (
        PARTITION BY
            Year
        ORDER BY
            AttainmentPerc DESC
    ) AS Rank
FROM
    CTE_Status
ORDER BY
    Year,
    Rank;

/* Findings:
1. No salesperson reached 100% of quota in 2012 or 2013. Attainment ranged from 80.2% to 90.8% in 2012 and from 78.3% to 95.9% in 2013.
2. 2012 (14 salespeople): 2 Near Plan, 12 Below Plan.
3. 2013 (17 salespeople): 2 Near Plan, 15 Below Plan.
4. Rankings shift drastically.
5. Larger quotas tend to have the lower attainment.
*/

-- VI. Territory View
SELECT
    Year,
    CASE
        WHEN GROUPING(DST.SalesTerritoryRegion) = 1 THEN 'Total'
        ELSE COALESCE(DST.SalesTerritoryRegion, 'No Territory')
    END AS Territory,
    COUNT(DISTINCT EKey) AS NumSalespeople,
    SUM(PVA.Quota) AS Quota,
    SUM(PVA.Actuals) AS Actuals,
    SUM(PVA.Actuals) - SUM(PVA.Quota) AS Variance$,
    CAST(
        SUM(PVA.Actuals) * 100.0 / NULLIF(SUM(PVA.Quota), 0) AS DECIMAL(5, 1)
    ) AS AttainmentPerc
FROM
    #PVA AS PVA
    LEFT JOIN DimSalesTerritory AS DST ON DST.SalesTerritoryKey = PVA.STKey
WHERE
    Year IN (2012, 2013)
GROUP BY
    Year,
    ROLLUP (DST.SalesTerritoryRegion)
ORDER BY
    Year,
    GROUPING(DST.SalesTerritoryRegion),
    AttainmentPerc DESC;

/* Findings:
1. Company attainment: 84.2% in 2012 and 83.8% in 2013. No territory reached plan in either period.
2. 2012: territories are tightly grouped (80.2%–87.6%); best Southeast 87.6%, worst Central 80.2% and United Kingdom 81.6%, 
    which also had the largest shortfalls (−1.02M and −0.99M).
3. 2013: best Northwest 90.2%, the only territory Near Plan; worst Germany 78.3%, France 79.3% and United Kingdom 80.1%. 
   Largest shortfalls: Southwest (−1.07M) and United Kingdom (−1.02M).
4. Most territories have one salesperson, so territory results largely mirror individual results (3.5). 
   Australia and Germany appear only in 2013, with that year's new hires.
5. 'NA' is the sales managers' territory.
6. Totals match the company view and reseller revenue.
*/

/* SUMMARY
1. The sales team consistently misses plan: company attainment 84.2% in 2012 and 83.8% in 2013. All 12 quarters (Q1 2011–Q4 2013) fell short, 
   ranging from 79.6% to 89.1%, and no salesperson or territory reached 100% in 2012 or 2013.
2. Quotas follow the right seasonal shape (highest in Q1, lowest in Q3, like actual sales), 
   but are consistently set 10–20% above what the team achieves. The issue is the level of the targets, not their timing.
3. Performance is tightly grouped (most salespeople and territories at 80–90%). It points to target-setting as much as individual performance. 
   Larger quotas tend to have lower attainment, with Linda Mitchell the main exception.
4. Data handling: quota and reseller dates use date + 4 days, so every salesperson-quarter has both a quota and sales (163 of 163). 
   Before this was found, misaligned dates created a false seasonal pattern and four false "sales-only" quarters. 
5. Implication: review how quota levels are set before judging individual performance; a team-wide shortfall of ~15% suggests targets, not people.
*/