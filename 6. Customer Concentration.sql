/*
Analysis 5: Customer concentration
Question: How much revenue comes from the top customers, and how risky is that?
Tables: FactInternetSales, FactResellerSales, DimCustomer, DimReseller. 
Period: 2013 (latest full year). Online uses the calendar order date; reseller uses order date + 4 days (profiling II).
Rule: Group by CustomerKey / ResellerKey, never by name (two resellers share a name).
*/

-- I. Customer Totals (online sales)
-- Each internet customer's total spend and number of orders
DROP TABLE IF EXISTS #CustomerBase;
SELECT
    DC.CustomerKey,
    DC.FirstName + ' ' + DC.Lastname AS Customer,
    SUM(FIS.SalesAmount) AS TotalSpend,
    COUNT(DISTINCT FIS.SalesOrderNumber) AS NumOrders
INTO
    #CustomerBase
FROM
    DimCustomer AS DC
    RIGHT JOIN FactInternetSales AS FIS ON FIS.CustomerKey = DC.CustomerKey
WHERE
    FIS.OrderDate >= '2013-01-01'
    AND FIS.OrderDate < '2014-01-01'
GROUP BY
    DC.CustomerKey,
    DC.FirstName + ' ' + DC.Lastname;

-- Validation
SELECT
    COUNT(*) AS Customers,
    SUM(TotalSpend) AS TotalRevenue,
    SUM(NumOrders) AS TotalOrders,
    AVG(TotalSpend) AS AvgSpend,
    MAX(TotalSpend) AS LargestCustomer
FROM
    #CustomerBase;

/* Findings:
1. #CustomerBase: 17,429 online customers in 2013.
2. Online revenue is spread thinly: average spend per customer is about 938, and the largest single customer spent about 10.9K. 
Under 0.1% of online revenue.
*/

-- II. Quartiles (online sales)
-- one row per customer
WITH
    CTE_Quartile AS (
        SELECT
            CustomerKey,
            TotalSpend,
            NTILE(4) OVER (
                ORDER BY
                    TotalSpend DESC
            ) AS Quartile
        FROM
            #CustomerBase
    )
    -- One row per quartile
SELECT
    Quartile,
    COUNT(*) AS Customers,
    SUM(TotalSpend) AS TotalRevenue,
    AVG(TotalSpend) AS AvgSpend,
    CAST(
        SUM(TotalSpend) * 100.0 / SUM(SUM(TotalSpend)) OVER () AS DECIMAL(5, 1)
    ) AS PercofTotalSpend
FROM
    CTE_Quartile
GROUP BY
    Quartile
ORDER BY
    Quartile DESC;

/* Findings:
1. The top 25% of customers brought in 73.2% of online revenue; the next 25% brought 23.6%.
2. The bottom half of customers contributed only 3.2% of revenue.
3. Average spend falls sharply by quartile. A top-quartile customer spends about 100x a bottom-quartile one.
4. This likely reflects what customers buy: bikes cost hundreds or thousands,
while accessories and clothing cost tens so top-quartile customers are mostly bike buyers.
*/

-- III. Top 10% share (online sales)
-- one row per customer
WITH
    CTE_Decile AS (
        SELECT
            CustomerKey,
            TotalSpend,
            NTILE(10) OVER (
                ORDER BY
                    TotalSpend DESC
            ) AS Decile
        FROM
            #CustomerBase
    )
    -- Decile's % of revenue
SELECT
    Decile,
    COUNT(*) AS Customers,
    SUM(TotalSpend) AS TotalRevenue,
    AVG(TotalSpend) AS AvgSpend,
    CAST(
        SUM(TotalSpend) * 100.0 / SUM(SUM(TotalSpend)) OVER () AS DECIMAL(5, 1)
    ) AS PercofTotalSpend,
    CAST(
        SUM(SUM(TotalSpend)) OVER (
            ORDER BY
                Decile ROWS BETWEEN UNBOUNDED PRECEDING
                AND CURRENT ROW
        ) * 100.0 / SUM(SUM(TotalSpend)) OVER () AS DECIMAL(5, 1)
    ) AS CumulativePct
FROM
    CTE_Decile
GROUP BY
    Decile
ORDER BY
    Decile DESC;

/* Findings:
1. The top 10% of customers brought in 37.5% of online revenue.
2. The top 20% brought in 62.9%, somewhat less concentrated than the classic 80/20 rule.
3. The bottom 50% brought in 3.2%.
4. There is a sharp break between deciles 5 and 6: average spend drops from 558 to 133. 
   This is roughly where customers switch from buying bikes to buying only accessories and clothing.
*/

-- IV. Reseller concentration
-- Each resellers' total spend and number of orders
WITH
    CTE_ResellerBase AS (
        SELECT
            DR.ResellerKey,
            DR.ResellerName AS Reseller,
            SUM(FRS.SalesAmount) AS TotalSpend,
            COUNT(DISTINCT FRS.SalesOrderNumber) AS NumOrders
        FROM
            DimReseller AS DR
            RIGHT JOIN FactResellerSales AS FRS ON FRS.ResellerKey = DR.ResellerKey
        WHERE
            DATEADD(DAY, 4, FRS.OrderDate) >= '2013-01-01'
            AND DATEADD(DAY, 4, FRS.OrderDate) < '2014-01-01'
        GROUP BY
            DR.ResellerKey,
            DR.ResellerName
    ),
    CTE_RQuartile AS (
        SELECT
            ResellerKey,
            TotalSpend,
            NTILE(4) OVER (
                ORDER BY
                    TotalSpend DESC
            ) AS Quartile
        FROM
            CTE_ResellerBase
    )
-- One row per quartile
SELECT
    Quartile,
    COUNT(*) AS Resellers,
    SUM(TotalSpend) AS TotalRevenue,
    AVG(TotalSpend) AS AvgSpend,
    CAST(
        SUM(TotalSpend) * 100.0 / SUM(SUM(TotalSpend)) OVER () AS DECIMAL(5, 1)
    ) AS PercofTotalSpend
FROM
    CTE_RQuartile
GROUP BY
    Quartile
ORDER BY
    Quartile DESC;

/* Findings:
1. 493 resellers bought in 2013. The top 25% brought in 72.0% of reseller revenue, averaging 210.5K each. The bottom half brought in 3.9%.
2. By share, the two channels are almost equally concentrated: the top quartile brings ~72–73% of revenue in both channels.
3. By scale, resellers are far more concentrated: the reseller top quartile is 124 accounts averaging 210.5K, 
   against 4,358 online customers averaging 2.7K. Losing a single top reseller costs about as much revenue as losing ~75 top online customers.
4. So concentration risk sits in the reseller channel: a small number of resellers carry most of its revenue, 
   while online revenue is spread across thousands of buyers.
*/

-- V. Repeat buyers
-- one row per customer, labelled by number of orders
WITH
    CTE_Customers AS (
        SELECT
            CustomerKey,
            TotalSpend,
            CASE
                WHEN NumOrders = 1 THEN 'Single Order'
                ELSE 'Repeat Customer'
            END AS CustomerType
        FROM
            #CustomerBase
    )
    -- one row per buyer type
SELECT
    CustomerType,
    COUNT(*) AS NumOfCustomers,
    CAST(
        COUNT(*) * 100.00 / SUM(COUNT(*)) OVER () AS DECIMAL(5, 1)
    ) AS PercOfCustomers,
    CAST(SUM(TotalSpend) AS DECIMAL(18, 2)) AS TotalRevenue,
    CAST(
        SUM(TotalSpend) * 100.0 / SUM(SUM(TotalSpend)) OVER () AS DECIMAL(5, 1)
    ) AS PercOfRevenue,
    CAST(AVG(TotalSpend) AS DECIMAL(18, 2)) AS AvgSpend
FROM
    CTE_Customers
GROUP BY
    CustomerType
ORDER BY
    CustomerType;

/* Findings:
1. Most online customers ordered once: (84.7%) placed a single order in 2013 and brought in 72.4% of online revenue.
2. 2,665 customers ordered more than once and brought in 27.6% of revenue.
3. Repeat customers spend about twice as much on average.
4. Online revenue depends mainly on one-time buyers; a small repeat base spends more per head. 
   Improving retention would be a clear growth lever.
5. "Repeat" here means more than one order within 2013; customers who bought in earlier years but only once in 2013 count as single-order.
*/

/* SUMMARY
1. Online revenue is concentrated by share but spread across many people: 
   the top 25% of 17,429 customers brought in 73.2% of 2013 online revenue, and the top 10% brought in 37.5%. 
   The largest single customer spent about 10.9K.
2. The concentration reflects product mix: average spend drops sharply after the top half of customers 
   (bike buyers vs accessory and clothing buyers).
3. Reseller revenue is just as concentrated by share (top 25% = 72.0%) but far more concentrated by account: 
   124 resellers averaging 210.5K each. Losing one top reseller costs about as much as ~75 top online customers.
4. Most online customers buy once (84.7%, 72.4% of revenue); the 15.3% who buy again spend about twice as much. 
5. Implications: the main concentration risk is a small group of large resellers, though that channel earns almost no gross margin,
   so the exposure is to revenue more than profit. Online growth depends on new buyers, so retention is an opportunity.
*/