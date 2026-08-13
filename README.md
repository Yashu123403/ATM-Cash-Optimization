# ATM Cash Demand & Replenishment Optimization

An analytics project using **MySQL and Excel** to forecast ATM cash demand and optimize cash replenishment decisions.

## Objective

The goal is to reduce ATM cash shortages while avoiding unnecessary excess cash and replenishment costs.

## Tools Used

* **MySQL** – Data generation, SQL analysis, segmentation, forecasting support, and optimization
* **Microsoft Excel** – Forecast analysis, accuracy evaluation, and business reporting

## Project Workflow

1. Created a MySQL database for ATM operations and cash demand.
2. Generated a 2-year daily dataset for **30 ATMs** across different location types.
3. Modelled demand patterns such as weekends, salary periods, festivals, and demand anomalies.
4. Calculated ATM demand statistics and performed **ABC-XYZ segmentation**.
5. Calculated **safety stock and reorder points**.
6. Developed an optimized cash **order-up-to level** using cost and service-level considerations.
7. Simulated ATM replenishment and daily cash operations.
8. Compared the **AS-IS** replenishment policy with the **OPTIMIZED** policy.
9. Used Excel to evaluate forecasting accuracy using measures such as **MAPE and RMSE**.

## Key Analysis

The project evaluates:

* Cash demand and demand variability
* Stockout days and unmet demand
* ATM fill rate
* Cash carrying cost
* Cash-in-transit (CIT) replenishment cost
* Overall network cost
* Impact of the optimized replenishment policy

## Files

* `ATM_Cash_Optimization.sql` – Complete MySQL database creation, data generation, analysis, and optimization workflow.
* `ATM_Cash_Optimization_Analysis.xlsx` – Excel-based forecasting analysis, accuracy metrics, and results.

## Outcome

The project demonstrates how **SQL-based analytics and Excel forecasting** can be combined to support data-driven ATM cash management and replenishment decisions.

AUTHOR 
YASHU A .B.
