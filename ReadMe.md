# AdventureWorks Financial Performance Review (SQL)

## Summary
I analyzed three years of sales, quotas, budget and customer data (2011–2013) for Adventure Works Cycles, Microsoft's fictional bike manufacturer that sells online and through resellers, using SQL Server. Revenue more than doubled in two years (23.36M to 52.59M), but resellers, who bring in 69–83% of revenue every year, earn almost no gross margin (−1.9% in 2013, against ~40% online). Salespeople missed quota in all 12 quarters
(about 84% attainment), and 2011 net income came in 46% below budget.

## Business questions
1. How has revenue grown by year, channel and product category?
2. Which channels and products are profitable, and which are not?
3. How did salespeople and territories perform against quota?
4. How did 2011 actual income and expenses compare with budget?
5. How concentrated is revenue among customers and resellers?

## Data and approach
- **Source:** AdventureWorksDW2022 on SQL Server, queried in VS Code. 
  Tables: FactInternetSales, FactResellerSales, FactSalesQuota, FactFinance, DimProduct, DimProductCategory, DimProductSubcategory, DimEmployee, DimSalesTerritory, DimCustomer, DimReseller, DimAccount, DimDepartmentGroup, DimScenario.
- **Periods:** full calendar years 2011–2013. Online data runs from Dec 2010 to Jan 2014. But both edge months are partial. 
  So they were left out to enable YoY analysis. The budget only exists for Jan–Dec 2011, so Analysis 4 covers 2011. Analysis 2 and 5
  focus on 2013, the latest full year.
  
- **Data issues found and how I handled them:**

| Issue | What I found | How I handled it |
|---|---|---|
| Shifted dates | Reseller sales (monthly), quotas (quarterly) and finance (monthly) are dated up to 4 days before the period they belong to (e.g. 28 Aug for September). Grouped by calendar month, Feb, Apr and Jun 2011 look empty | Added 4 days to these dates before taking year, quarter and month. Online sales use the calendar date |
| Wrong quota columns | The year and quarter columns stored in FactSalesQuota are wrong because of the shift | Calculated year and quarter from the shifted date instead |
| Partial months | Dec 2010 (3 days) and Jan 2014 (to the 28th) online data are incomplete | Excluded; full years only |
| Duplicate names and versions | Two resellers share a name; products and employees have several rows each | Grouped by key (ResellerKey, ProductAlternateKey, EmployeeKey), showed names for display |
| Mixed scenarios | FactFinance holds Actual and Budget, and balance sheet and P&L accounts, in one table | Filtered by scenario and account type; never added revenue and expenses together |
| Row duplication | Joining two fact tables directly multiplies rows | Summarized each table to the same grain (salesperson × quarter) before joining |

- **Validation:** every base table was reconciled to the source totals (online 29.27M, reseller 80.45M, quota 95.71M).
  Grain checks confirmed one row per period; all 163 salesperson-quarters have both a quota and sales; online + reseller always equal the
  total; and each finance scenario has all 12 months of 2011.

## Findings

**1. Revenue growth**
Revenue grew 44.5% in 2012 (23.36M to 33.76M) and 55.8% in 2013 (to 52.59M). Resellers drove 2012 (+71.4%), and online drove 2013: online revenue nearly tripled (+179.9%) after the online store started selling accessories and clothing in Dec 2012. Bikes are still ~84% of revenue (94.6% in 2011).

**2. Profitability**
Company gross margin is only ~11–12% because it blends two very different channels. Online earns ~40–42% on every category and product. Resellers earn almost nothing (−1.9% in 2013, a 0.67M loss on 36.24M of sales). It's a pricing problem, not a cost problem: bikes earn 40.5% online but −4.3% through resellers, and 71 of 167 reseller products were sold below cost in 2013.

**3. Sales vs quota**
The team reached 84.2% of quota in 2012 and 83.8% in 2013, and all 12 quarters fell short (79.6% to 89.1%). Quotas follow the right seasonal shape but are set 10–20% above what the team achieves, and no salesperson or territory reached 100% in 2012 or 2013. A team-wide shortfall this consistent points to how targets are set, not just individual performance.

**4. Budget vs actual (2011)**
Net income was 4.47M against a budget of 8.30M, a 46% shortfall, and below budget in every month. Revenue missed by 2.42M (9.6%), a real performance gap. Expenses ran 1.40M over, but accounts with a budget were slightly under plan (16.78M vs 17.06M); the overrun is almost entirely taxes (1.62M), which were never budgeted.

**5. Customer concentration (2013)**
Online revenue is concentrated by share but spread across many people: the top 25% of 17,429 customers brought in 73.2%, and no single customer spent more than about 10.9K. Resellers are just as concentrated by share (top 25% = 72.0%) but far more by account: 124 resellers averaging 210.5K each. Most online customers bought only once (84.7%), while repeat buyers spent about twice as much.

## Recommendations
1. **Review reseller pricing and discounts.** Resellers bring in most of the revenue but no profit, 
  so reseller growth doesn't help the bottom line. Starting with the products sold below cost would have the quickest effect.
2. **Reset sales quotas before judging individuals.** Attainment has been stuck around 84% for three years across the whole team. 
  Targets closer to what's achievable would make forecasts more reliable and performance reviews fairer.
3. **Fix budget gaps and grow repeat online buyers.** Include taxes and interest in the budget so variances reflect performance, 
  not missing lines. Online, where repeat buyers spend twice as much and margins are ~40%, a retention program is the best growth lever.

## Limitations
- AdventureWorks is a fictional sample dataset, so the patterns are realistic but not real.
- The 4-day date shift is a pattern I observed in the data; the reason for it isn't documented.
- A whole channel near zero margin is unusual. In practice I'd confirm reseller cost and discount data with finance before reporting it.
- The budget only covers 2011 and 28 of the active accounts, so budget performance can't be tracked over time.
- "Repeat customer" only counts orders within 2013, so customers who also bought in earlier years may be undercounted.
- Open question: online bike revenue fell 17.4% in 2012 while orders rose, probably a shift to cheaper bikes. 
  Checking bike subcategory or price would confirm it.

## Files

| File | Contents |
|---|---|
| `1. Data Profiling.sql` | Row counts, date coverage, date shift checks, grain checks, profiling notes |
| `2. Revenue Overview.sql` | Sales base view, revenue by year and channel, YoY growth, category mix, monthly trend |
| `3. Profitability.sql` | Margin view, gross margin by channel, category and product |
| `4. Sales Plan Vs. Actual.sql` | Quota vs actuals by salesperson-quarter, rankings, territory totals |
| `5. Expense Budget Vs. Actual.sql` | 2011 actual vs budget by account type and department, unbudgeted accounts |
| `6. Customer Concentration.sql` | Customer quartiles and deciles, reseller concentration, repeat buyers |