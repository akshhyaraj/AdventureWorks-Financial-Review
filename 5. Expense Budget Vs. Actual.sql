/*
Analysis 4: Expense budget vs actual
Question: Where did revenue and expenses land against budget, by department?
Tables:FactFinance, DimAccount, DimDepartmentGroup, DimScenario
Period:Jan–Dec 2011 (the 12 budget months). FactFinance records are dated on or up to 4 days before the month they belong to, so month and
year use Date + 4 days (profiling II).
Scope:Revenue and Expenditures accounts only (no balance sheet accounts); Actual and Budget scenarios only.
Note: Run the base table first in each session; later queries use #FinanceBase.
Rule: Revenue and expenditures are both positive amounts; never add them together. Net income = revenue − expenditures.
*/

/* Base temp table for Analysis 4
- one row per account per department per organization per scenario per month
*/
DROP TABLE IF EXISTS #FinanceBase;

SELECT
    CAST(FF.Date AS DATE) AS Date,
    CAST(DATEADD(DAY, 4, FF.Date) AS DATE) AS PeriodDate,
    YEAR(DATEADD(DAY, 4, FF.Date)) AS Year,
    MONTH(DATEADD(DAY, 4, FF.Date)) AS Month,
    FF.OrganizationKey,
    FF.AccountKey,
    DA.AccountDescription,
    DA.AccountType,
    DDG.DepartmentGroupName,
    DS.ScenarioName,
    FF.Amount
INTO
    #FinanceBase
FROM
    FactFinance AS FF
    JOIN DimDepartmentGroup AS DDG ON DDG.DepartmentGroupKey = FF.DepartmentGroupKey
    JOIN DimAccount AS DA ON DA.AccountKey = FF.AccountKey
    JOIN DimScenario AS DS ON DS.ScenarioKey = FF.ScenarioKey
WHERE
    DA.AccountType IN ('Revenue', 'Expenditures')
    AND DS.ScenarioName IN ('Budget', 'Actual')
    AND DATEADD(DAY, 4, FF.Date) >= '2011-01-01'
    AND DATEADD(DAY, 4, FF.Date) < '2012-01-01';

-- Validation: each scenario should have all 12 months of 2011
SELECT
    ScenarioName,
    COUNT(DISTINCT Month) AS Months,
    MIN(Date) AS FirstDate,
    MAX(Date) AS LastDate,
    COUNT(*) AS Rows
FROM
    #FinanceBase
GROUP BY
    ScenarioName;

/* Result:
- #FinanceBase: Actual 6,142 rows, Budget 4,846 rows; both cover all 12 months of 2011 (dated 2010-12-29 to 2011-11-29, shifted +4 days).
- Budget has fewer rows than Actual: it covers only part of the organizations and accounts (checked in 4.3).
*/

-- I. Actual vs budget by department and account type.
-- One row per account type per department, plus an all-departments total
SELECT
    AccountType,
    CASE
        WHEN GROUPING(DepartmentGroupName) = 1 THEN 'All Departments'
        ELSE DepartmentGroupName
    END AS DepartmentGroup,
    SUM(
        CASE
            WHEN ScenarioName = 'Budget' THEN Amount
            ELSE NULL
        END
    ) AS Budget,
    ROUND(
        SUM(
            CASE
                WHEN ScenarioName = 'Actual' THEN Amount
                ELSE NULL
            END
        ),
        2
    ) AS Actual
FROM
    #FinanceBase
GROUP BY
    AccountType,
    ROLLUP (DepartmentGroupName)
ORDER BY
    AccountType,
    GROUPING(DepartmentGroupName),
    DepartmentGroup;

/* Findings:
1. Expenditures: 18.46M actual vs 17.06M budget; every department went over budget. 
   Largest: R&D (13.37M vs 12.55M) and Corporate (3.53M vs 3.14M).
2. Revenue: 22.93M actual vs 25.35M budget. Revenue is budgeted only under R&D; the other six depts. record small actual revenue with no budget.
3. Without the date filter, actuals covered every month in FactFinance while budget covered only 2011, making actuals look ~5x budget.
*/

-- II. Variance & Flag
-- one row per account type per department, plus an all-departments total
-- Revenue above budget is favourable; expenditures above budget are unfavourable.
WITH
    CTE_AvB AS (
        SELECT
            AccountType,
            CASE
                WHEN GROUPING(DepartmentGroupName) = 1 THEN 'All Departments'
                ELSE DepartmentGroupName
            END AS DepartmentGroup,
            SUM(
                CASE
                    WHEN ScenarioName = 'Budget' THEN Amount
                    ELSE NULL
                END
            ) AS Budget,
            ROUND(
                SUM(
                    CASE
                        WHEN ScenarioName = 'Actual' THEN Amount
                        ELSE NULL
                    END
                ),
                2
            ) AS Actual,
            GROUPING(DepartmentGroupName) AS IsTotal
        FROM
            #FinanceBase
        GROUP BY
            AccountType,
            ROLLUP (DepartmentGroupName)
    )
SELECT
    AccountType,
    DepartmentGroup,
    CAST(Actual AS DECIMAL(18, 2)) AS Actual,
    CAST(Budget AS DECIMAL(18, 2)) AS Budget,
    CAST(Actual - Budget AS DECIMAL(18, 2)) AS VarianceUSD,
    CAST(
        (Actual - Budget) * 100.0 / NULLIF(Budget, 0) AS DECIMAL(6, 1)
    ) AS VariancePct,
    CASE
        WHEN Budget IS NULL THEN 'No Budget'
        WHEN Actual = Budget THEN 'On Budget'
        WHEN AccountType = 'Revenue'
        AND Actual > Budget THEN 'Favourable'
        WHEN AccountType = 'Expenditures'
        AND Actual < Budget THEN 'Favourable'
        ELSE 'Unfavourable'
    END AS VarianceLabel
FROM
    CTE_AvB
ORDER BY
    AccountType,
    IsTotal,
    DepartmentGroup;

/* Findings:
1. Expenditures: 1.40M (8.2%) over budget in total. On accounts that had a budget,
   spending was slightly under plan; the overspend comes from accounts with no budget.
2. Revenue: 2.42M (9.6%) below budget, all from R&D, the only department with a revenue budget (−2.46M, −9.7%).
3. Both variances are unfavourable: costs ran over while revenue fell short, so net income was well below plan (quantified in 4.5).
4. Six departments record small revenue with no budget (1.2K–25.2K each). 
   This is why the all-departments revenue shortfall (−2.42M) is slightly smaller than R&D's (−2.46M).
*/

-- III. Matched Scope
-- one row per account (account type kept so revenue and expenditures stay apart)
WITH
    CTE_AccountTotals AS (
        SELECT
            AccountType,
            AccountKey,
            AccountDescription,
            SUM(
                CASE
                    WHEN ScenarioName = 'Budget' THEN Amount
                    ELSE NULL
                END
            ) AS Budget,
            ROUND(
                SUM(
                    CASE
                        WHEN ScenarioName = 'Actual' THEN Amount
                        ELSE NULL
                    END
                ),
                2
            ) AS Actual
        FROM
            #FinanceBase
        GROUP BY
            AccountType,
            AccountKey,
            AccountDescription
    )
    -- comparison: All accounts vs budgeted accounts only
SELECT
    AccountType,
    COUNT(*) AS NumOfAcc,
    COUNT(Budget) AS NumOfBudgetedAcc,
    CAST(SUM(Actual) AS DECIMAL(10, 2)) AS Actuals,
    CAST(
        SUM(
            CASE
                WHEN Budget IS NOT NULL THEN Actual
            END
        ) AS DECIMAL(10, 2)
    ) AS ActualsBudgetAcc,
    CAST(
        SUM(
            CASE
                WHEN Budget IS NULL THEN Actual
            END
        ) AS DECIMAL(10, 2)
    ) AS ActualsNonBudgetedAcc,
    SUM(Budget) AS Budget
FROM
    CTE_AccountTotals
GROUP BY
    AccountType
ORDER BY
    AccountType;

/* Findings:
1. 28 of 34 accounts with actuals have a budget (26 of 29 expenditure accounts, 2 of 5 revenue accounts), matching the trap noted in profiling.
2. Expenditures on budgeted accounts: 16.78M actual vs 17.06M budget, about 0.28M UNDER budget. 
   As previously identified, the 1.40M overspend comes entirely from 1.68M spent on the 3 expenditure accounts with no budget.
3. Revenue on budgeted accounts: 22.87M actual vs 25.35M budget, a real shortfall of 2.48M; only 0.06M of revenue had no budget line.
4. So the expense problem is budget coverage (spending the budget didn't plan for), not departments exceeding their plans. 
   The revenue problem is a genuine shortfall against plan.
*/

-- IV. Unbudgeted Spend
-- one row per account (account type kept so revenue and expenditures stay apart)
WITH
    CTE_AccountTotals AS (
        SELECT
            AccountType,
            AccountKey,
            AccountDescription,
            SUM(
                CASE
                    WHEN ScenarioName = 'Budget' THEN Amount
                    ELSE NULL
                END
            ) AS Budget,
            ROUND(
                SUM(
                    CASE
                        WHEN ScenarioName = 'Actual' THEN Amount
                        ELSE NULL
                    END
                ),
                2
            ) AS Actual
        FROM
            #FinanceBase
        GROUP BY
            AccountType,
            AccountKey,
            AccountDescription
    )
    -- List accounts with actuals but no budget in the budget months, with their total actual amount.
SELECT
    AccountType,
    AccountKey,
    AccountDescription,
    Actual
FROM
    CTE_AccountTotals
WHERE
    Budget IS NULL
ORDER BY
    AccountType,
    Actual DESC;

/* Findings
1. Expenditures: 3 accounts, 1.68M in total. Almost all of it is Taxes (1.62M). 
   The rest is Interest Expense (0.05M) and Other Travel Related (0.01M).
2. Revenue: 3 accounts, 0.06M net: Other Income (63.8K), Interest Income (31.1K) and a loss on sale of assets (−38.2K).
3. The unbudgeted items are mostly non-operating (taxes, interest, asset sales). The budget appears to cover operating items only, 
   so the 1.40M "overspend" is essentially an unbudgeted tax bill, not departments overspending.
*/

-- V. Net Income View
WITH
    CTE_Monthly AS (
        SELECT
            Month,
            SUM(
                CASE
                    WHEN ScenarioName = 'Budget'
                    AND AccountType = 'Revenue' THEN Amount
                END
            ) AS BudgetedRevenue,
            SUM(
                CASE
                    WHEN ScenarioName = 'Budget'
                    AND AccountType = 'Expenditures' THEN Amount
                END
            ) AS BudgetedExpenses,
            SUM(
                CASE
                    WHEN ScenarioName = 'Actual'
                    AND AccountType = 'Revenue' THEN Amount
                END
            ) AS ActualRevenue,
            SUM(
                CASE
                    WHEN ScenarioName = 'Actual'
                    AND AccountType = 'Expenditures' THEN Amount
                END
            ) AS ActualExpenses
        FROM
            #FinanceBase
        GROUP BY
            Month
    )
    -- Revenue − expenditures for actual and budget, by month.
SELECT
    Month,
    CAST(ActualRevenue - ActualExpenses AS DECIMAL(18, 2)) AS ActualNetIncome,
    CAST(
        BudgetedRevenue - BudgetedExpenses AS DECIMAL(18, 2)
    ) AS BudgetNetIncome,
    CAST(
        (ActualRevenue - ActualExpenses) - (BudgetedRevenue - BudgetedExpenses) AS DECIMAL(18, 2)
    ) AS VarianceUSD
FROM
    CTE_Monthly
ORDER BY
    Month;

/* Findings
1. Full year: actual net income 4.47M vs budget 8.30M, a 3.83M shortfall. It comes from revenue 2.42M below budget 
   and expenditures 1.40M above, and most of the expenditure overrun is the unbudgeted 1.62M tax bill.
2. Actual net income was below budget in every month of 2011.
3. Four months were loss-making in actual terms: Jan, Jul, Oct and Dec. The budget expected losses only in Jan and Jul.
4. Net income is lumpy: the strongest months are May, Nov, Aug and Jun, because revenue varies a lot by month while costs stay fairly steady.
5. The largest monthly shortfalls against budget were June, August, February and May.
*/

/* SUMMARY:
1. Net income for 2011 was 4.47M against a budget of 8.30M, a 3.83M (46%) shortfall, and below budget in every month.
2. Revenue missed budget by 2.42M (9.6%), all in Research and Development, the only department with a revenue budget.
3. Expenditures ran 1.40M (8.2%) over budget in total, but on accounts that had a budget, spending was slightly under plan (16.78M vs 17.06M). 
   The overrun comes from 3 unbudgeted accounts, almost entirely Taxes (1.62M).
4. The budget covers only 28 of the accounts with activity and leaves out non-operating items (taxes, interest, asset sales).
5. Implication: the revenue shortfall is a real performance issue; the expense overrun is mainly a budgeting gap. 
   Future budgets should include taxes and interest so variances reflect performance, not missing lines.

DATA NOTES:
1. FactFinance months use Date + 4 days (records are dated up to 4 days before the month they belong to). 
   The budget covers all 12 months of 2011.
2. Revenue and expenditures are kept separate and never added together.
*/