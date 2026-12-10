/*
Analysis 1: Revenue overview
Question: How did revenue grow by year, channel (online vs reseller) and category?
Tables:   FactInternetSales, FactResellerSales, DimProduct, DimProductSubcategory, DimProductCategory
Period:   Full years 2011, 2012, 2013. Online uses the order date; reseller uses order date + 4 days (date shift, see profiling II).
Note:     1.1 creates the view dbo.vw_SalesBase; run it once. Later queries use it.
*/

-- I. Combined Sales Base
-- one row per order line, both channels, 2011-01-01 to 2013-12-31
-- PeriodDate = the date used for year, quarter and month. (Matters in Reseller sales, it exists in internet sales to enable Union All.)
-- Online = OrderDate
-- Reseller = OrderDate + 4 days (reseller batches are dated up to 4 days early)
GO
CREATE OR ALTER VIEW dbo.vw_SalesBase AS
SELECT
    CAST(OrderDate AS DATE) AS OrderDate,
    CAST(OrderDate AS DATE) AS PeriodDate,
    YEAR(OrderDate) AS Year,
    DATEPART(QUARTER, OrderDate) AS Quarter,
    MONTH(OrderDate) AS Month,
    SalesOrderNumber,
    SalesOrderLineNumber,
    ProductKey,
    SalesAmount,
    TotalProductCost,
    'Online' AS Channel
FROM
    FactInternetSales
WHERE
    OrderDate >= '2011-01-01'
    AND OrderDate < '2014-01-01'
UNION ALL
SELECT
    CAST(OrderDate AS DATE),
    CAST(DATEADD(DAY, 4, OrderDate) AS DATE),
    YEAR(DATEADD(DAY, 4, OrderDate)),
    DATEPART(QUARTER, DATEADD(DAY, 4, OrderDate)),
    MONTH(DATEADD(DAY, 4, OrderDate)),
    SalesOrderNumber,
    SalesOrderLineNumber,
    ProductKey,
    SalesAmount,
    TotalProductCost,
    'Reseller'
FROM
    FactResellerSales
WHERE
    DATEADD(DAY, 4, OrderDate) >= '2011-01-01'
    AND DATEADD(DAY, 4, OrderDate) < '2014-01-01';

GO
-- Validation: order lines and revenue per channel in vw_SalesBase
-- should match each fact table queried directly with the same dates.
SELECT
    Channel,
    COUNT(*) NumOfRows,
    SUM(SalesAmount) AS SalesAmount
FROM
    dbo.vw_SalesBase
GROUP BY
    Channel
UNION ALL
SELECT
    'Online Source',
    COUNT(*),
    SUM(SalesAmount)
FROM
    FactInternetSales
WHERE
    OrderDate >= '2011-01-01'
    AND OrderDate < '2014-01-01'
UNION ALL
SELECT
    'Reseller Source',
    COUNT(*),
    SUM(SalesAmount)
FROM
    FactResellerSales
WHERE
    DATEADD(DAY, 4, OrderDate) >= '2011-01-01'
    AND DATEADD(DAY, 4, OrderDate) < '2014-01-01';

/* Findings
1. dbo.vw_SalesBase: 119,269 order lines (Online 58,414; Reseller 60,855), full years 2011–2013. 
Reseller periods use order date + 4 days.
2. Order lines and revenue match the source tables for both channels: online 29.27M, reseller 80.45M.
3. Every reseller order now falls inside the period (all 60,855); the old version dropped the 2010-12-29 batch (January 2011).
*/

-- II. Revenue by period & channel
SELECT
    Year,
    SUM(
        CASE
            WHEN Channel = 'Online' THEN SalesAmount
        END
    ) AS Online,
    SUM(
        CASE
            WHEN Channel = 'Reseller' THEN SalesAmount
        END
    ) AS Reseller,
    SUM(SalesAmount) AS Total,
    CAST(
        SUM(
            CASE
                WHEN Channel = 'Online' THEN SalesAmount
            END
        ) * 100.0 / NULLIF(SUM(SalesAmount), 0) AS DECIMAL(5, 1)
    ) AS OnlinePercOfTotal,
    CAST(
        SUM(
            CASE
                WHEN Channel = 'Reseller' THEN SalesAmount
            END
        ) * 100.0 / NULLIF(SUM(SalesAmount), 0) AS DECIMAL(5, 1)
    ) AS ResellerPercOfTotal
FROM
    dbo.vw_SalesBase
GROUP BY
    Year
ORDER BY
    Year;

/* Findings:
1. Reseller is the main channel: 69.7% of revenue in 2011, 82.7% in 2012, 68.9% in 2013.
2. The online share fell in 2012 (30.3% to 17.3%) and recovered in 2013 (31.1%).
3. Revenue: 23.36M (2011), 33.76M (2012), 52.59M (2013). Online: 7.08M, 5.84M, 16.35M. Reseller: 16.29M, 27.92M, 36.24M.
4. All three years are complete for both channels (reseller periods use order date + 4 days), so years can be compared directly.
*/

-- III. YoY growth
-- one row per year
WITH
    CTE_AnnualTotals AS (
        SELECT
            Year,
            SUM(
                CASE
                    WHEN Channel = 'Online' THEN SalesAmount
                END
            ) AS OnlineSales,
            SUM(
                CASE
                    WHEN Channel = 'Reseller' THEN SalesAmount
                END
            ) AS ResaleSales,
            SUM(SalesAmount) AS TotalSales
        FROM
            dbo.vw_SalesBase
        GROUP BY
            Year
    ),
    -- one row per year, with prior-year figures
    CTE_PYFigures AS (
        SELECT
            Year,
            OnlineSales,
            LAG(OnlineSales) OVER (
                ORDER BY
                    Year
            ) AS PYOnline,
            ResaleSales,
            LAG(ResaleSales) OVER (
                ORDER BY
                    Year
            ) AS PYResale,
            TotalSales,
            LAG(TotalSales) OVER (
                ORDER BY
                    Year
            ) AS PYTotal
        FROM
            CTE_AnnualTotals
    )
    -- Growth rates
SELECT
    Year,
    OnlineSales,
    PYOnline,
    (OnlineSales - PYOnline) AS OnlineGrowthUSD,
    CAST(
        (OnlineSales - PYOnline) * 100.0 / NULLIF(PYOnline, 0) AS DECIMAL(6, 1)
    ) AS OnlineGrowthPerc,
    ResaleSales,
    PYResale,
    (ResaleSales - PYResale) AS ResaleGrowthUSD,
    CAST(
        (ResaleSales - PYResale) * 100.0 / NULLIF(PYResale, 0) AS DECIMAL(6, 1)
    ) AS ResaleGrowthPerc,
    TotalSales,
    PYTotal,
    (TotalSales - PYTotal) AS TotalGrowthUSD,
    CAST(
        (TotalSales - PYTotal) * 100.0 / NULLIF(PYTotal, 0) AS DECIMAL(6, 1)
    ) AS TotalGrowthPerc
FROM
    CTE_PYFigures
ORDER BY
    Year;

/* Findings:
1. 2012: total revenue +44.5% (+10.40M). Reseller +71.4% (+11.63M); online fell 17.4% (−1.23M).
2. 2013: total revenue +55.8% (+18.83M). Online +179.9% (+10.51M); reseller +29.8% (+8.32M).
3. Growth leadership switched: reseller drove 2012's growth, online drove 2013's (10.51M of the 18.83M increase, 
despite being under a third of revenue).
*/

-- IV. Category Mix
--All three years are complete for both channels, so both category shares and category dollars can be compared across years.
-- Annual Categorical Revenue
WITH
    CTE_CategoricalTotals AS (
        SELECT
            SB.Year,
            COALESCE(DPC.EnglishProductCategoryName, 'Uncategorized') AS Category,
            SUM(
                CASE
                    WHEN SB.Channel = 'Online' THEN SB.SalesAmount
                END
            ) AS OnlineSales,
            SUM(
                CASE
                    WHEN SB.Channel = 'Reseller' THEN SB.SalesAmount
                END
            ) AS ResaleSales,
            SUM(SB.SalesAmount) AS TotalSales
        FROM
            dbo.vw_SalesBase AS SB
            LEFT JOIN DimProduct AS DP ON DP.ProductKey = SB.ProductKey
            LEFT JOIN DimProductSubcategory AS DPS ON DPS.ProductSubcategoryKey = DP.ProductSubcategoryKey
            LEFT JOIN DimProductCategory AS DPC ON DPC.ProductCategoryKey = DPS.ProductCategoryKey
        GROUP BY
            SB.Year,
            COALESCE(DPC.EnglishProductCategoryName, 'Uncategorized')
    )
SELECT
    Year,
    Category,
    OnlineSales,
    CAST(
        OnlineSales * 100.0 / NULLIF(
            SUM(OnlineSales) OVER (
                PARTITION BY
                    Year
            ),
            0
        ) AS DECIMAL(15, 2)
    ) AS OnlineCatshare,
    ResaleSales,
    CAST(
        ResaleSales * 100.0 / NULLIF(
            SUM(ResaleSales) OVER (
                PARTITION BY
                    Year
            ),
            0
        ) AS DECIMAL(15, 2)
    ) AS ResaleCatshare,
    TotalSales,
    CAST(
        TotalSales * 100.0 / NULLIF(
            SUM(TotalSales) OVER (
                PARTITION BY
                    Year
            ),
            0
        ) AS DECIMAL(15, 2)
    ) AS TotalCatshare
FROM
    CTE_CategoricalTotals
ORDER BY
    Year,
    TotalSales DESC;

/* Findings:
1. Bikes dominate: 94.6% of revenue in 2011, 83.7% in 2012, 84.1% in 2013.
2. The mix broadened in 2012: components rose from 5.0% to 13.7% of revenue (1.17M to 4.63M), and clothing from 0.3% to 2.4%. 
Both are sold almost entirely through resellers (components 7.2% to 16.6% of reseller revenue).
3. Online sold bikes only until 2013 (100% of online revenue in 2011, 99.95% in 2012). 
In 2013, accessories (4.1%, 0.67M) and clothing (2.0%, 0.32M) appear, matching the jump in lines per order from Dec 2012.
4. Accessories grew from 0.2% (2011) to 2.1% (2013) of total revenue, mainly from the online store.
5. Components are sold only through resellers: 16.6% of reseller revenue in both 2012 and 2013.
6. Online was bikes-only in 2011 and 2012, so the 2012 online drop (1.3) was not a category shift; 
it happened within bikes (7.08M to 5.84M).
7. Every product sold has a category (no 'Uncategorized' rows).
*/

-- V. Monthly Trend - 3Month Moving Average
-- Monthly Revenue
WITH
    CTE_MonthlyRevenue AS (
        SELECT
            Year,
            Month,
            SUM(
                CASE
                    WHEN Channel = 'Online' THEN SalesAmount
                END
            ) AS OnlineSales,
            SUM(
                CASE
                    WHEN Channel = 'Reseller' THEN SalesAmount
                END
            ) AS ResaleSales,
            SUM(SalesAmount) AS TotalSales
        FROM
            dbo.vw_SalesBase
        GROUP BY
            Year,
            Month
    )
SELECT
    Year,
    Month,
    OnlineSales,
    AVG(OnlineSales) OVER (
        ORDER BY
            Year,
            Month ROWS BETWEEN 2 PRECEDING
            AND CURRENT ROW
    ) AS OnlineMA3,
    ResaleSales,
    AVG(ResaleSales) OVER (
        ORDER BY
            Year,
            Month ROWS BETWEEN 2 PRECEDING
            AND CURRENT ROW
    ) AS ResellerMA3,
    TotalSales,
    AVG(TotalSales) OVER (
        ORDER BY
            Year,
            Month ROWS BETWEEN 2 PRECEDING
            AND CURRENT ROW
    ) AS TotalMA3
FROM
    CTE_MonthlyRevenue
ORDER BY
    Year,
    Month;

/* Findings:
1. The moving averages for Jan and Feb 2011 use only 1 and 2 months (start of data).
2. Online: flat at ~0.38–0.68M a month through 2012, then climbs steadily through 2013; 
the 3-month average rises from 0.67M (Jan 2013) to 1.78M (Dec 2013).
3. Reseller: large month-to-month swings. The first month of each quarter is usually the weakest. 
The 3-month average rises from 1.06M (Mar 2011) to a peak of 3.64M (Mar 2013), then eases to 2.98M (Dec 2013).
4. Total: the 3-month average roughly triples, from 1.54M (Mar 2011) to 4.76M (Dec 2013). 
In 2013, online's steady rise offset the reseller slowdown in the second half of the year.
*/

/* SUMMARY:
1. Strong growth: revenue rose 44.5% in 2012 (23.36M to 33.76M) and 55.8% in 2013 (to 52.59M), more than doubling in two years.
2. Online is the 2013 growth engine: online revenue nearly tripled (+179.9%, +10.51M) and delivered more than half of 2013's 18.83M 
increase while being under a third of revenue. The turning point was Dec 2012, when the online store began selling accessories and 
clothing alongside bikes.
3. Reseller is the backbone: 69–83% of revenue every year. It drove 2012's growth (+71.4%) and grew more slowly in 2013 (+29.8%). 
Its 3-month average peaked in Mar 2013 and eased through the rest of the year.
4. 2012 was a soft year for online: revenue fell 17.4% while orders rose; the drop was within bikes, not a shift in category.
5. Bikes are ~84% of revenue in 2012–2013 (94.6% in 2011). The mix broadened in 2012 as resellers bought more components 
(5.0% to 13.7% of revenue), and in 2013 as the online store added accessories and clothing.

DATA CAVEATS:
1. Reseller orders are dated on or up to 4 days before the month they belong to; reseller year, quarter and month use 
order date + 4 days (profiling II). Online uses calendar dates, so a few days' online orders sit next to a month boundary.
2. Before the date shift was found, 2011 looked like it was missing three reseller months. 
A "comparable months" comparison built on that showed 2012 growth of only +7.4%; with every month assigned correctly it is +44.5%. 

OPEN QUESTION:
Why did online bike revenue fall in 2012 while orders rose? 
- Likely a shift to lower-priced bikes checking bike subcategory or price would confirm it.
*/