/*
Analysis 2: Profitability
Question: What's the gross margin by category and channel, and which products pull margin down? 
Tables: FactInternetSales, FactResellerSales, DimProduct, DimProductSubcategory, DimProductCategory
Period: Full years 2011, 2012, 2013. Sections III–V use 2013 (latest full year).
Note: Requires dbo.vw_SalesBase (Analysis 1.1). This section creates dbo.vw_MarginBase; run it once.
Rule: Gross margin % is always recomputed from summed totals, never averaged across lines.
*/
-- I. Margin Base
-- one row per order line, both channels, 2011–2013, with gross margin
-- Built on vw_SalesBase, so reseller dates already use order date + 4 days.
GO
CREATE OR ALTER VIEW dbo.vw_MarginBase AS
SELECT
    *,
    SalesAmount - TotalProductCost AS GrossMargin
FROM
    dbo.vw_SalesBase;

GO
-- Validation: order lines, sales and cost per channel in the view
-- should match each fact table queried directly with the same rules.
SELECT
    Channel,
    COUNT(*) AS OrderLines,
    SUM(SalesAmount) AS Sales,
    SUM(TotalProductCost) AS COGS
FROM
    dbo.vw_MarginBase
GROUP BY
    Channel
UNION ALL
SELECT
    'Online source',
    COUNT(*),
    SUM(SalesAmount),
    SUM(TotalProductCost)
FROM
    FactInternetSales
WHERE
    OrderDate >= '2011-01-01'
    AND OrderDate < '2014-01-01'
UNION ALL
SELECT
    'Reseller source',
    COUNT(*),
    SUM(SalesAmount),
    SUM(TotalProductCost)
FROM
    FactResellerSales
WHERE
    DATEADD(DAY, 4, OrderDate) >= '2011-01-01'
    AND DATEADD(DAY, 4, OrderDate) < '2014-01-01';

/* Findings:
1. dbo.vw_MarginBase: 119,269 order lines (Online 58,414; Reseller 60,855), full years 2011–2013. 
Sales and cost match the source tables.
2. Reseller cost is very close to reseller sales (79.98M vs 80.45M); margin by channel is calculated in II.
*/
-- II. Margin by channel and period
SELECT
    Year,
    COALESCE(Channel, 'Total') AS Channel,
    SUM(SalesAmount) AS Sales,
    SUM(TotalProductCost) AS COGS,
    SUM(GrossMargin) AS GM,
    CAST(
        SUM(GrossMargin) * 100.0 / NULLIF(SUM(SalesAmount), 0) AS DECIMAL(15, 2)
    ) AS GMPerc
FROM
    dbo.vw_MarginBase
GROUP BY
    Year,
    ROLLUP (Channel)
ORDER BY
    Year,
    Channel;

/* Findings:
1. Company gross margin: 12.1% (2011), 10.6% (2012), 11.6% (2013).
2. That blended figure hides two very different channels: Online is stable at 40.2% / 41.6% / 41.4%.
Reseller is near zero: −0.1% (2011), 4.1% (2012), −1.9% (2013).
3. Reseller sold below cost in 2011 and 2013. In 2013, online's 6.77M of gross margin more than covered the whole company's 6.09M.
4. Reseller revenue grew 71.4% in 2012 and 29.8% in 2013 but added almost no gross margin; 
company margin % stayed between 10.6% and 12.1% despite revenue more than doubling.
5. Caveat: a near-zero margin across a whole channel is unusual. 
In practice I'd confirm reseller cost data with finance before reporting.
*/
-- III. Margin by category (2013)
SELECT
    COALESCE(MB.Channel, 'Total') AS Channel,
    COALESCE(DPC.EnglishProductCategoryName, 'Uncategorized') AS Category,
    SUM(SalesAmount) AS Sales,
    SUM(TotalProductCost) AS COGS,
    SUM(GrossMargin) AS GM,
    CAST(
        SUM(GrossMargin) * 100.0 / NULLIF(SUM(SalesAmount), 0) AS DECIMAL(5, 1)
    ) AS GMPerc
FROM
    dbo.vw_MarginBase AS MB
    LEFT JOIN DimProduct AS DP ON DP.ProductKey = MB.ProductKey
    LEFT JOIN DimProductSubcategory AS DPS ON DPS.ProductSubcategoryKey = DP.ProductSubcategoryKey
    LEFT JOIN DimProductCategory AS DPC ON DPC.ProductCategoryKey = DPS.ProductCategoryKey
WHERE
    MB.Year = 2013
GROUP BY
    ROLLUP (MB.Channel),
    COALESCE(DPC.EnglishProductCategoryName, 'Uncategorized')
ORDER BY
    Channel,
    GMPerc DESC;

/* Findings:
1. Reseller bikes are sold below cost: −4.3% margin, a 1.23M loss on 28.87M of sales. 
This is the main reason reseller margin is near zero.
2. The same products earn very different margins by channel: bikes make 40.5% online but −4.3% through resellers, 
so the problem is reseller pricing, not product cost.
3. Online margins are healthy in every category: accessories 62.6%, bikes 40.5%, clothing 40.0%.
4. Other reseller categories are thin but positive: accessories 35.3%, clothing 6.2%, components 5.9%.
5. The highest-margin category (accessories, 52.2% overall) is small: 1.08M of 52.59M sales.
*/
-- IV. Lowest-Margin products
SELECT
    TOP 10 MB.Channel AS Channel,
    DP.ProductAlternateKey AS AltPKey,
    MAX(DP.EnglishProductName) AS Product,
    SUM(SalesAmount) AS Sales,
    SUM(TotalProductCost) AS COGS,
    SUM(GrossMargin) AS GM,
    CAST(
        SUM(GrossMargin) * 100.0 / NULLIF(SUM(SalesAmount), 0) AS DECIMAL(15, 2)
    ) AS GMPerc
FROM
    dbo.vw_MarginBase AS MB
    LEFT JOIN DimProduct AS DP ON DP.ProductKey = MB.ProductKey
WHERE
    MB.Year = 2013
GROUP BY
    MB.Channel,
    DP.ProductAlternateKey
HAVING
    SUM(MB.SalesAmount) >= 50000
ORDER BY
    GMPerc;

/* Findings:
1. Threshold: products with at least $50,000 of sales in the year, so small products with little business impact are excluded.
2. All 10 lowest-margin products are sold below cost, all through resellers.
3. Worst by margin %: reseller jerseys at about −31% to −34%.
4. Largest losses in dollars: Touring-1000 Yellow bikes. Four sizes appear at −19.5% to −21.9%.
5. Touring bikes (1000 and 3000 series) make up 7 of the 10, consistent with reseller bikes being the main source of losses.
6. Each size is a separate product (its own ProductAlternateKey).
*/
-- V. Negative-margin check
-- Assigning Margin Flag
WITH
    CTE_MarginFlag AS (
        SELECT
            MB.Channel,
            DP.ProductAlternateKey AS AltPKey,
            SUM(MB.SalesAmount) AS Sales,
            SUM(MB.GrossMargin) AS GM,
            CASE
                WHEN SUM(MB.GrossMargin) < 0 THEN 'Below cost'
                ELSE 'Profitable'
            END AS MarginFlag
        FROM
            dbo.vw_MarginBase AS MB
            LEFT JOIN DimProduct AS DP ON DP.ProductKey = MB.ProductKey
        WHERE
            MB.Year = 2013
        GROUP BY
            MB.Channel,
            DP.ProductAlternateKey
    )
SELECT
    Channel,
    MarginFlag,
    COUNT(*) AS Products,
    SUM(Sales) AS Sales,
    SUM(GM) AS GM
FROM
    CTE_MarginFlag
GROUP BY
    Channel,
    MarginFlag
ORDER BY
    Channel,
    MarginFlag;

/* Findings:
1. Channel: reseller was below cost in 2011 and 2013. Online is profitable in every year.
2. Category: reseller bikes are the only channel–category combination below cost.
3. Product (no threshold, one row per product per channel): Online: all 102 products profitable. 
Reseller: 71 of 167 products sold below cost, losing 2.09M. The other 96 earn 1.42M, not enough to offset the losses.
*/
/* SUMMARY:
1. Company gross margin is ~11–12% (12.1% in 2011, 10.6% in 2012, 11.6% in 2013), but this blends two very different channels.
2. Online is consistently profitable at ~40–42%, in every category and for every product.
3. Reseller makes almost no gross margin: −0.1% in 2011, 4.1% in 2012, and −1.9% in 2013 (a 0.67M loss on 36.24M of sales).
4. The problem is reseller pricing, not product cost: bikes earn 40.5% online but −4.3% through resellers. 
71 of 167 reseller products were sold below cost in 2013, led by Touring-1000 Yellow bikes and reseller jerseys.
5. Implication: reseller revenue growth (+71.4% in 2012, +29.8% in 2013) adds no profit.
Reseller pricing and discounts should be reviewed.

CAVEAT:
- A whole channel near zero margin is unusual; in practice I'd confirm reseller cost and discount data with finance before reporting.
*/