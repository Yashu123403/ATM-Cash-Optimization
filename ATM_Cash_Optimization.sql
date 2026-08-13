DROP DATABASE IF EXISTS atm_cash_optimization;
CREATE DATABASE atm_cash_optimization CHARACTER SET utf8mb4;
USE atm_cash_optimization;

SET SESSION cte_max_recursion_depth = 5000;


CREATE TABLE dim_calendar (
    calendar_date   DATE PRIMARY KEY,
    day_seq         INT NOT NULL UNIQUE,              
    day_name        VARCHAR(10) NOT NULL,
    day_of_week     TINYINT NOT NULL,                 
    is_weekend      TINYINT NOT NULL DEFAULT 0,
    month_num       TINYINT NOT NULL,
    month_name      VARCHAR(10) NOT NULL,
    quarter_num     TINYINT NOT NULL,
    year_num        SMALLINT NOT NULL,
    day_of_month    TINYINT NOT NULL,
    is_salary_period TINYINT NOT NULL DEFAULT 0,       
    is_festival     TINYINT NOT NULL DEFAULT 0,
    festival_name   VARCHAR(40) NULL,
    is_holiday      TINYINT NOT NULL DEFAULT 0
) ENGINE=InnoDB;

CREATE TABLE dim_atm (
    atm_id                  INT PRIMARY KEY,
    atm_code                VARCHAR(15) NOT NULL UNIQUE,
    location_type           VARCHAR(20) NOT NULL,      
    cluster_id              TINYINT NOT NULL,
    city                    VARCHAR(30) NOT NULL,
    region                  VARCHAR(20) NOT NULL,
    installed_date          DATE NOT NULL,
    base_daily_demand       DECIMAL(12,2) NOT NULL,    
    demand_cv               DECIMAL(5,3) NOT NULL,      
    weekend_uplift_pct      DECIMAL(5,3) NOT NULL,
    salary_spike_pct        DECIMAL(5,3) NOT NULL,
    festival_spike_pct      DECIMAL(5,3) NOT NULL,
    replenishment_cycle_days TINYINT NOT NULL,         
    max_cash_capacity       DECIMAL(14,2) NOT NULL,   
    as_is_order_up_to       DECIMAL(14,2) NOT NULL DEFAULT 0, 
    lead_time_days          TINYINT NOT NULL DEFAULT 1  
) ENGINE=InnoDB;

CREATE TABLE fact_demand_true (
    atm_id          INT NOT NULL,
    calendar_date   DATE NOT NULL,
    demand_true     DECIMAL(14,2) NOT NULL,   
    is_anomaly      TINYINT NOT NULL DEFAULT 0,
    anomaly_type    VARCHAR(20) NULL,
    PRIMARY KEY (atm_id, calendar_date),
    CONSTRAINT fk_fdt_atm FOREIGN KEY (atm_id) REFERENCES dim_atm(atm_id),
    CONSTRAINT fk_fdt_cal FOREIGN KEY (calendar_date) REFERENCES dim_calendar(calendar_date)
) ENGINE=InnoDB;

CREATE TABLE cost_parameters (
    param_name      VARCHAR(40) PRIMARY KEY,
    param_value     DECIMAL(14,6) NOT NULL,
    description     VARCHAR(150) NOT NULL
) ENGINE=InnoDB;

CREATE TABLE fact_replenishment (
    replenishment_id   BIGINT AUTO_INCREMENT PRIMARY KEY,
    atm_id              INT NOT NULL,
    calendar_date       DATE NOT NULL,
    policy_name         VARCHAR(15) NOT NULL,     
    cycle_id             INT NOT NULL,
    order_up_to_level    DECIMAL(14,2) NOT NULL,
    cash_loaded          DECIMAL(14,2) NOT NULL,
    cit_trip_cost        DECIMAL(10,2) NOT NULL,
    UNIQUE KEY uq_repl (atm_id, calendar_date, policy_name),
    CONSTRAINT fk_repl_atm FOREIGN KEY (atm_id) REFERENCES dim_atm(atm_id)
) ENGINE=InnoDB;

CREATE TABLE fact_daily_operations (
    atm_id                      INT NOT NULL,
    calendar_date               DATE NOT NULL,
    policy_name                 VARCHAR(15) NOT NULL,  
    cycle_id                    INT NOT NULL,
    cash_available_start_of_day DECIMAL(14,2) NOT NULL,
    demand_true                 DECIMAL(14,2) NOT NULL,
    cash_dispensed              DECIMAL(14,2) NOT NULL,  
    cash_out_flag               TINYINT NOT NULL,
    unmet_demand                DECIMAL(14,2) NOT NULL,
    cash_remaining_end_of_day   DECIMAL(14,2) NOT NULL,
    PRIMARY KEY (atm_id, calendar_date, policy_name)
) ENGINE=InnoDB;

CREATE INDEX idx_fdo_policy ON fact_daily_operations (policy_name, atm_id, calendar_date);



INSERT INTO dim_calendar (calendar_date, day_seq, day_name, day_of_week, is_weekend,
                           month_num, month_name, quarter_num, year_num, day_of_month,
                           is_salary_period)
WITH RECURSIVE date_spine AS (
    SELECT DATE('2024-01-01') AS d, 1 AS seq
    UNION ALL
    SELECT d + INTERVAL 1 DAY, seq + 1
    FROM date_spine
    WHERE d < '2025-12-31'
)
SELECT
    d,
    seq,
    DATE_FORMAT(d, '%W'),
    DAYOFWEEK(d),
    CASE WHEN DAYOFWEEK(d) IN (1,7) THEN 1 ELSE 0 END,   -- Sun=1, Sat=7
    MONTH(d),
    DATE_FORMAT(d, '%M'),
    QUARTER(d),
    YEAR(d),
    DAY(d),
    CASE WHEN DAY(d) <= 3 OR DAY(d) >= 28 THEN 1 ELSE 0 END
FROM date_spine;



UPDATE dim_calendar SET is_holiday=1, is_festival=1, festival_name='New Year' WHERE calendar_date IN ('2024-01-01','2025-01-01');
UPDATE dim_calendar SET is_holiday=1, festival_name='Republic Day' WHERE calendar_date IN ('2024-01-26','2025-01-26');
UPDATE dim_calendar SET is_holiday=1, is_festival=1, festival_name='Holi' WHERE calendar_date IN ('2024-03-25','2025-03-14');
UPDATE dim_calendar SET is_holiday=1, festival_name='Independence Day' WHERE calendar_date IN ('2024-08-15','2025-08-15');
UPDATE dim_calendar SET is_holiday=1, is_festival=1, festival_name='Raksha Bandhan' WHERE calendar_date IN ('2024-08-19','2025-08-09');
UPDATE dim_calendar SET is_holiday=1, is_festival=1, festival_name='Ganesh Chaturthi' WHERE calendar_date IN ('2024-09-07','2025-08-27');
UPDATE dim_calendar SET is_holiday=1, festival_name='Gandhi Jayanti' WHERE calendar_date IN ('2024-10-02','2025-10-02');
UPDATE dim_calendar SET is_holiday=1, is_festival=1, festival_name='Dussehra' WHERE calendar_date IN ('2024-10-12','2025-10-02');
UPDATE dim_calendar SET is_holiday=1, is_festival=1, festival_name='Diwali' WHERE calendar_date IN ('2024-10-31','2025-10-20');
UPDATE dim_calendar SET is_holiday=1, is_festival=1, festival_name='Christmas' WHERE calendar_date IN ('2024-12-25','2025-12-25');

SELECT COUNT(*) AS calendar_rows_loaded FROM dim_calendar;


INSERT INTO dim_atm (atm_id, atm_code, location_type, cluster_id, city, region,
                      installed_date, base_daily_demand, demand_cv, weekend_uplift_pct,
                      salary_spike_pct, festival_spike_pct, replenishment_cycle_days,
                      max_cash_capacity, lead_time_days)
WITH RECURSIVE n AS (
    SELECT 1 AS atm_id
    UNION ALL
    SELECT atm_id + 1 FROM n WHERE atm_id < 30
),
cluster_lookup AS (
    SELECT 1 AS cluster_id, 'Airport'     AS location_type, 700000 AS base_lo, 1000000 AS base_hi, 0.20 AS cv, 0.25 AS wknd,  0.30 AS sal, 0.30 AS fest, 3 AS cycle_days, 'Bengaluru'  AS city UNION ALL
    SELECT 2, 'Mall',        500000, 800000, 0.18,  0.35, 0.28, 0.50, 4, 'Mumbai'    UNION ALL
    SELECT 3, 'Metro',       400000, 600000, 0.15, -0.10, 0.32, 0.20, 5, 'Delhi'     UNION ALL
    SELECT 4, 'Corporate',   450000, 650000, 0.12, -0.30, 0.35, 0.10, 5, 'Hyderabad' UNION ALL
    SELECT 5, 'Residential', 250000, 400000, 0.15,  0.20, 0.30, 0.40, 6, 'Pune'      UNION ALL
    SELECT 6, 'Highway',     100000, 250000, 0.30,  0.10, 0.20, 0.15, 7, 'Nagpur'
)
SELECT
    n.atm_id,
    CONCAT('ATM-', LPAD(n.atm_id,3,'0')),
    cl.location_type,
    cl.cluster_id,
    cl.city,
    CASE WHEN cl.cluster_id IN (1,2) THEN 'South' WHEN cl.cluster_id IN (3,4) THEN 'North' ELSE 'West' END,
    DATE('2022-01-01') + INTERVAL FLOOR(RAND(n.atm_id*17)*700) DAY,
    ROUND(cl.base_lo + RAND(n.atm_id*31)*(cl.base_hi-cl.base_lo), -2),
    cl.cv,
    cl.wknd,
    cl.sal,
    cl.fest,
    cl.cycle_days,
    0,   
    CASE WHEN cl.cluster_id = 6 THEN 2 ELSE 1 END
FROM n
JOIN cluster_lookup cl ON cl.cluster_id = ((n.atm_id - 1) % 6) + 1;


UPDATE dim_atm
SET max_cash_capacity = ROUND(base_daily_demand * replenishment_cycle_days * 2.5, -3),
    as_is_order_up_to  = ROUND(base_daily_demand * replenishment_cycle_days * 1.15, -3)
WHERE atm_id > 0;

SELECT COUNT(*) AS atms_loaded
FROM dim_atm;



INSERT INTO cost_parameters (param_name, param_value, description) VALUES
('cost_of_capital_annual',        0.0800, 'Opportunity cost of cash locked in ATMs (annualized, as fraction)'),
('cash_out_penalty_per_incident', 9000.00, 'INR cost per stockout-day: lost interchange fee + SLA penalty + brand damage proxy'),
('cit_trip_fixed_cost',            900.00, 'Fixed cost per cash-in-transit replenishment visit (INR)'),
('cit_variable_cost_per_lakh',      35.00, 'Variable CIT cost per INR 1,00,000 transported (insurance+handling)'),
('target_service_level',          0.9500, 'Target probability of NOT stocking out in a cycle (critical ratio input)');

SELECT * FROM cost_parameters;



INSERT INTO fact_demand_true (atm_id, calendar_date, demand_true, is_anomaly, anomaly_type)
SELECT
    a.atm_id,
    c.calendar_date,
    GREATEST(0, ROUND(
        a.base_daily_demand
        * (1 + a.weekend_uplift_pct * c.is_weekend)
        * (1 + a.salary_spike_pct   * c.is_salary_period)
        * (1 + a.festival_spike_pct * c.is_festival)
        * (1 + a.demand_cv * (
              ( RAND(a.atm_id*100000 + c.day_seq*10 + 1)
              + RAND(a.atm_id*100000 + c.day_seq*10 + 2)
              + RAND(a.atm_id*100000 + c.day_seq*10 + 3)
              + RAND(a.atm_id*100000 + c.day_seq*10 + 4)
              + RAND(a.atm_id*100000 + c.day_seq*10 + 5)
              + RAND(a.atm_id*100000 + c.day_seq*10 + 6)
              - 3) / SQRT(0.5)
          ))
        -- demand-shock anomaly: ~1% of days get a 2x-3x local-event spike
        * (CASE WHEN RAND(a.atm_id*100000 + c.day_seq*10 + 8) < 0.01
                THEN 2 + RAND(a.atm_id*100000 + c.day_seq*10 + 9)
                ELSE 1 END)
        -- technical-outage anomaly: ~0.5% of days the ATM is down (zero true demand captured as 0 here,
        -- but the true unconstrained demand is retained as a % of normal so we can still study lost demand)
        * (CASE WHEN RAND(a.atm_id*100000 + c.day_seq*10 + 7) < 0.005 THEN 0 ELSE 1 END)
    , -2)),
    CASE WHEN RAND(a.atm_id*100000 + c.day_seq*10 + 8) < 0.01 THEN 1
         WHEN RAND(a.atm_id*100000 + c.day_seq*10 + 7) < 0.005 THEN 1
         ELSE 0 END,
    CASE WHEN RAND(a.atm_id*100000 + c.day_seq*10 + 8) < 0.01 THEN 'demand_shock'
         WHEN RAND(a.atm_id*100000 + c.day_seq*10 + 7) < 0.005 THEN 'technical_outage'
         ELSE NULL END
FROM dim_atm a
CROSS JOIN dim_calendar c;

SELECT COUNT(*) AS demand_rows_loaded, SUM(is_anomaly) AS anomaly_days FROM fact_demand_true;



DROP FUNCTION IF EXISTS fn_norm_s_inv;

DELIMITER $$

CREATE FUNCTION fn_norm_s_inv(p DOUBLE) RETURNS DOUBLE
DETERMINISTIC
NO SQL
BEGIN
    DECLARE a1 DOUBLE DEFAULT -3.969683028665376e+01;
    DECLARE a2 DOUBLE DEFAULT  2.209460984245205e+02;
    DECLARE a3 DOUBLE DEFAULT -2.759285104469687e+02;
    DECLARE a4 DOUBLE DEFAULT  1.383577518672690e+02;
    DECLARE a5 DOUBLE DEFAULT -3.066479806614716e+01;
    DECLARE a6 DOUBLE DEFAULT  2.506628277459239e+00;

    DECLARE b1 DOUBLE DEFAULT -5.447609879822406e+01;
    DECLARE b2 DOUBLE DEFAULT  1.615858368580409e+02;
    DECLARE b3 DOUBLE DEFAULT -1.556989798598866e+02;
    DECLARE b4 DOUBLE DEFAULT  6.680131188771972e+01;
    DECLARE b5 DOUBLE DEFAULT -1.328068155288572e+01;

    DECLARE c1 DOUBLE DEFAULT -7.784894002430293e-03;
    DECLARE c2 DOUBLE DEFAULT -3.223964580411365e-01;
    DECLARE c3 DOUBLE DEFAULT -2.400758277161838e+00;
    DECLARE c4 DOUBLE DEFAULT -2.549732539343734e+00;
    DECLARE c5 DOUBLE DEFAULT  4.374664141464968e+00;
    DECLARE c6 DOUBLE DEFAULT  2.938163982698783e+00;

    DECLARE d1 DOUBLE DEFAULT  7.784695709041462e-03;
    DECLARE d2 DOUBLE DEFAULT  3.224671290700398e-01;
    DECLARE d3 DOUBLE DEFAULT  2.445134137142996e+00;
    DECLARE d4 DOUBLE DEFAULT  3.754408661907416e+00;

    DECLARE p_low  DOUBLE DEFAULT 0.02425;
    DECLARE p_high DOUBLE;
    DECLARE q DOUBLE;
    DECLARE r DOUBLE;
    DECLARE x DOUBLE;

    SET p_high = 1 - p_low;

    IF p <= 0 THEN
        RETURN -999.0;
    ELSEIF p >= 1 THEN
        RETURN 999.0;
    ELSEIF p < p_low THEN
        SET q = SQRT(-2 * LN(p));
        SET x = (((((c1*q+c2)*q+c3)*q+c4)*q+c5)*q+c6) /
                ((((d1*q+d2)*q+d3)*q+d4)*q+1);
    ELSEIF p <= p_high THEN
        SET q = p - 0.5;
        SET r = q*q;
        SET x = (((((a1*r+a2)*r+a3)*r+a4)*r+a5)*r+a6)*q /
                (((((b1*r+b2)*r+b3)*r+b4)*r+b5)*r+1);
    ELSE
        SET q = SQRT(-2 * LN(1-p));
        SET x = -(((((c1*q+c2)*q+c3)*q+c4)*q+c5)*q+c6) /
                 ((((d1*q+d2)*q+d3)*q+d4)*q+1);
    END IF;

    RETURN x;
END$$

DELIMITER ;

-- Sanity checks: should return ~ -1.6449, 0, 1.6449, 1.9600, 2.3263
SELECT fn_norm_s_inv(0.05) AS p05, fn_norm_s_inv(0.50) AS p50, fn_norm_s_inv(0.95) AS p95,
       fn_norm_s_inv(0.975) AS p975, fn_norm_s_inv(0.99) AS p99;



CREATE TABLE atm_policy_level (
    atm_id              INT NOT NULL,
    policy_name         VARCHAR(15) NOT NULL,
    order_up_to_level   DECIMAL(14,2) NOT NULL,
    PRIMARY KEY (atm_id, policy_name),
    CONSTRAINT fk_apl_atm FOREIGN KEY (atm_id) REFERENCES dim_atm(atm_id)
) ENGINE=InnoDB;

INSERT INTO atm_policy_level (atm_id, policy_name, order_up_to_level)
SELECT atm_id, 'AS_IS', as_is_order_up_to FROM dim_atm;

-- Replenishment trip log (CIT visits + cost) for AS-IS: one visit at the start of every cycle
INSERT INTO fact_replenishment (atm_id, calendar_date, policy_name, cycle_id, order_up_to_level, cash_loaded, cit_trip_cost)
SELECT
    a.atm_id,
    c.calendar_date,
    'AS_IS',
    FLOOR((c.day_seq - 1) / a.replenishment_cycle_days),
    pl.order_up_to_level,
    pl.order_up_to_level,
    (SELECT param_value FROM cost_parameters WHERE param_name = 'cit_trip_fixed_cost')
      + pl.order_up_to_level / 100000 * (SELECT param_value FROM cost_parameters WHERE param_name = 'cit_variable_cost_per_lakh')
FROM dim_atm a
JOIN dim_calendar c ON (c.day_seq - 1) % a.replenishment_cycle_days = 0
JOIN atm_policy_level pl ON pl.atm_id = a.atm_id AND pl.policy_name = 'AS_IS';

SELECT COUNT(*) AS as_is_replenishment_trips, SUM(cit_trip_cost) AS as_is_total_cit_cost
FROM fact_replenishment WHERE policy_name = 'AS_IS';



INSERT INTO fact_daily_operations
    (atm_id, calendar_date, policy_name, cycle_id, cash_available_start_of_day,
     demand_true, cash_dispensed, cash_out_flag, unmet_demand, cash_remaining_end_of_day)
WITH sim AS (
    SELECT
        dt.atm_id,
        dt.calendar_date,
        FLOOR((dc.day_seq - 1) / a.replenishment_cycle_days) AS cycle_id,
        pl.order_up_to_level,
        dt.demand_true,
        SUM(dt.demand_true) OVER (
            PARTITION BY dt.atm_id, FLOOR((dc.day_seq - 1) / a.replenishment_cycle_days)
            ORDER BY dc.day_seq
            ROWS UNBOUNDED PRECEDING
        ) AS cum_demand_incl_today
    FROM fact_demand_true dt
    JOIN dim_calendar dc ON dc.calendar_date = dt.calendar_date
    JOIN dim_atm a       ON a.atm_id = dt.atm_id
    JOIN atm_policy_level pl ON pl.atm_id = dt.atm_id AND pl.policy_name = 'AS_IS'
)
SELECT
    atm_id, calendar_date, 'AS_IS', cycle_id,
    GREATEST(order_up_to_level - (cum_demand_incl_today - demand_true), 0)                                   AS cash_available_start_of_day,
    demand_true,
    LEAST(demand_true, GREATEST(order_up_to_level - (cum_demand_incl_today - demand_true), 0))               AS cash_dispensed,
    CASE WHEN demand_true > GREATEST(order_up_to_level - (cum_demand_incl_today - demand_true), 0)
         THEN 1 ELSE 0 END                                                                                   AS cash_out_flag,
    GREATEST(demand_true - GREATEST(order_up_to_level - (cum_demand_incl_today - demand_true), 0), 0)        AS unmet_demand,
    GREATEST(order_up_to_level - cum_demand_incl_today, 0)                                                   AS cash_remaining_end_of_day
FROM sim;

-- Quick sanity check: AS-IS network-wide fill rate and stockout rate
SELECT
    ROUND(100 * SUM(cash_dispensed) / SUM(demand_true), 2)      AS fill_rate_pct,
    ROUND(100 * AVG(cash_out_flag), 2)                          AS stockout_day_rate_pct,
    ROUND(SUM(unmet_demand), 0)                                 AS total_unmet_demand_inr
FROM fact_daily_operations
WHERE policy_name = 'AS_IS';


CREATE OR REPLACE VIEW v_forecast_moving_avg AS
SELECT
    atm_id,
    calendar_date,
    demand_true,
    AVG(demand_true) OVER (PARTITION BY atm_id ORDER BY calendar_date
                            ROWS BETWEEN 7 PRECEDING AND 1 PRECEDING)  AS fcst_ma7,
    AVG(demand_true) OVER (PARTITION BY atm_id ORDER BY calendar_date
                            ROWS BETWEEN 28 PRECEDING AND 1 PRECEDING) AS fcst_ma28,
    LAG(demand_true, 1) OVER (PARTITION BY atm_id ORDER BY calendar_date) AS fcst_naive_lag1
FROM fact_demand_true;

-- ---------------------------------------------------------------------------
-- 9.2  Exponential smoothing (alpha = 0.3) -- worked example for one ATM via
--      a recursive CTE (the recurrence L_t = alpha*D_t + (1-alpha)*L_(t-1)
--      genuinely needs row-to-row state, hence the recursion; for all 30 ATMs
--      wrap this same pattern in a stored procedure with a cursor over atm_id).
-- ---------------------------------------------------------------------------
WITH RECURSIVE ewma AS (
    SELECT dt.atm_id, dt.calendar_date, dt.demand_true, dt.demand_true AS smoothed_level, dc.day_seq
    FROM fact_demand_true dt
    JOIN dim_calendar dc ON dc.calendar_date = dt.calendar_date
    WHERE dt.atm_id = 1 AND dc.day_seq = 1
    UNION ALL
    SELECT dt.atm_id, dt.calendar_date, dt.demand_true,
           0.3 * dt.demand_true + 0.7 * e.smoothed_level,
           dc.day_seq
    FROM ewma e
    JOIN dim_calendar dc ON dc.day_seq = e.day_seq + 1
    JOIN fact_demand_true dt ON dt.calendar_date = dc.calendar_date AND dt.atm_id = e.atm_id
)
SELECT atm_id, calendar_date, demand_true, ROUND(smoothed_level,0) AS ewma_alpha_0_3
FROM ewma
ORDER BY calendar_date
LIMIT 30;   -- preview only; remove LIMIT to materialize the full series

-- ---------------------------------------------------------------------------
-- 9.3  Forecast accuracy backtest: MAPE & MAD per ATM, MA7 vs MA28 vs naive
-- ---------------------------------------------------------------------------
CREATE OR REPLACE VIEW v_forecast_accuracy AS
SELECT
    atm_id,
    ROUND(AVG(ABS(demand_true - fcst_ma7)  / NULLIF(demand_true,0)) * 100, 2) AS mape_ma7_pct,
    ROUND(AVG(ABS(demand_true - fcst_ma28) / NULLIF(demand_true,0)) * 100, 2) AS mape_ma28_pct,
    ROUND(AVG(ABS(demand_true - fcst_naive_lag1) / NULLIF(demand_true,0)) * 100, 2) AS mape_naive_pct,
    ROUND(AVG(ABS(demand_true - fcst_ma7)), 0)  AS mad_ma7,
    ROUND(AVG(ABS(demand_true - fcst_ma28)), 0) AS mad_ma28
FROM v_forecast_moving_avg
WHERE fcst_ma28 IS NOT NULL
GROUP BY atm_id;

SELECT
    ROUND(AVG(mape_ma7_pct),2)   AS network_mape_ma7,
    ROUND(AVG(mape_ma28_pct),2)  AS network_mape_ma28,
    ROUND(AVG(mape_naive_pct),2) AS network_mape_naive
FROM v_forecast_accuracy;

CREATE OR REPLACE VIEW v_anomaly_detection AS
WITH stats AS (
    SELECT atm_id, AVG(demand_true) AS mu, STDDEV_SAMP(demand_true) AS sigma
    FROM fact_demand_true
    GROUP BY atm_id
)
SELECT
    dt.atm_id, dt.calendar_date, dt.demand_true,
    ROUND((dt.demand_true - s.mu) / NULLIF(s.sigma,0), 2) AS z_score,
    dt.is_anomaly AS injected_anomaly_flag,
    CASE WHEN ABS((dt.demand_true - s.mu) / NULLIF(s.sigma,0)) > 2.5 THEN 1 ELSE 0 END AS detected_anomaly_flag
FROM fact_demand_true dt
JOIN stats s ON s.atm_id = dt.atm_id;

-- Confusion matrix: how well does a simple |z|>2.5 rule recover the injected anomalies?
SELECT
    SUM(CASE WHEN injected_anomaly_flag=1 AND detected_anomaly_flag=1 THEN 1 ELSE 0 END) AS true_positive,
    SUM(CASE WHEN injected_anomaly_flag=0 AND detected_anomaly_flag=1 THEN 1 ELSE 0 END) AS false_positive,
    SUM(CASE WHEN injected_anomaly_flag=1 AND detected_anomaly_flag=0 THEN 1 ELSE 0 END) AS false_negative,
    SUM(CASE WHEN injected_anomaly_flag=0 AND detected_anomaly_flag=0 THEN 1 ELSE 0 END) AS true_negative
FROM v_anomaly_detection;


CREATE OR REPLACE VIEW v_abc_segmentation AS
WITH atm_totals AS (
    SELECT atm_id, SUM(demand_true) AS total_volume
    FROM fact_demand_true
    GROUP BY atm_id
),
ranked AS (
    SELECT atm_id, total_volume,
           SUM(total_volume) OVER (ORDER BY total_volume DESC ROWS UNBOUNDED PRECEDING)
             / SUM(total_volume) OVER () AS cum_pct
    FROM atm_totals
)
SELECT atm_id, total_volume, ROUND(cum_pct*100,2) AS cum_volume_pct,
       CASE WHEN cum_pct <= 0.80 THEN 'A' WHEN cum_pct <= 0.95 THEN 'B' ELSE 'C' END AS abc_class
FROM ranked;

CREATE OR REPLACE VIEW v_xyz_segmentation AS
WITH cv_calc AS (
    SELECT
        atm_id,
        AVG(demand_true) AS avg_demand,
        STDDEV_SAMP(demand_true) AS std_demand,
        STDDEV_SAMP(demand_true) / NULLIF(AVG(demand_true),0) AS cv
    FROM fact_demand_true
    GROUP BY atm_id
),
tiled AS (
    SELECT atm_id, avg_demand, std_demand, cv,
           NTILE(3) OVER (ORDER BY cv ASC) AS cv_tercile
    FROM cv_calc
)
SELECT
    atm_id,
    ROUND(avg_demand,0) AS avg_demand,
    ROUND(std_demand,0) AS std_demand,
    ROUND(cv,3) AS cv,
    CASE cv_tercile WHEN 1 THEN 'X' WHEN 2 THEN 'Y' ELSE 'Z' END AS xyz_class
FROM tiled;

CREATE OR REPLACE VIEW v_abc_xyz_matrix AS
SELECT
    ab.atm_id, da.location_type, ab.abc_class, xy.xyz_class,
    CONCAT(ab.abc_class, xy.xyz_class) AS segment,
    CASE
        WHEN ab.abc_class='A' AND xy.xyz_class IN ('X','Y') THEN 'Tight control: daily monitoring, 98% service level'
        WHEN ab.abc_class='A' AND xy.xyz_class='Z'          THEN 'High value + volatile: dynamic safety stock, weekly review'
        WHEN ab.abc_class='C' AND xy.xyz_class='X'           THEN 'Low touch: extend replenishment cycle, minimal safety stock'
        ELSE 'Standard monitoring: default 95% service level'
    END AS recommended_policy
FROM v_abc_segmentation ab
JOIN v_xyz_segmentation xy ON xy.atm_id = ab.atm_id
JOIN dim_atm da ON da.atm_id = ab.atm_id;

SELECT segment, COUNT(*) AS atm_count FROM v_abc_xyz_matrix GROUP BY segment ORDER BY segment;

-- ---------------------------------------------------------------------------
-- 9.8  Safety stock & reorder point (classical statistical inventory theory)
-- ---------------------------------------------------------------------------
CREATE OR REPLACE VIEW v_atm_demand_stats AS
SELECT
    da.atm_id, da.location_type, da.replenishment_cycle_days, da.max_cash_capacity,
    AVG(f.demand_true) AS avg_daily_demand,
    STDDEV_SAMP(f.demand_true) AS std_daily_demand
FROM dim_atm da
JOIN fact_demand_true f ON f.atm_id = da.atm_id
GROUP BY da.atm_id, da.location_type, da.replenishment_cycle_days, da.max_cash_capacity;

CREATE OR REPLACE VIEW v_safety_stock AS
SELECT
    s.atm_id, s.location_type, s.replenishment_cycle_days AS lead_time_days,
    ROUND(s.avg_daily_demand,0) AS avg_daily_demand,
    ROUND(s.std_daily_demand,0) AS std_daily_demand,
    ROUND(fn_norm_s_inv(tsl.param_value) * s.std_daily_demand * SQRT(s.replenishment_cycle_days), 0) AS safety_stock,
    ROUND(s.avg_daily_demand * s.replenishment_cycle_days
          + fn_norm_s_inv(tsl.param_value) * s.std_daily_demand * SQRT(s.replenishment_cycle_days), 0) AS reorder_point
FROM v_atm_demand_stats s
CROSS JOIN (SELECT param_value FROM cost_parameters WHERE param_name='target_service_level') tsl;

SELECT * FROM v_safety_stock ORDER BY atm_id;




CREATE OR REPLACE VIEW v_newsvendor_optimal AS
SELECT
    s.atm_id, s.location_type, s.replenishment_cycle_days, s.max_cash_capacity,
    ROUND(s.avg_daily_demand,0) AS avg_daily_demand,
    ROUND(s.std_daily_demand,0) AS std_daily_demand,
    ROUND(cp_cu.param_value / NULLIF(s.avg_daily_demand,0), 6) AS cu_underage_cost,
    ROUND(cp_cc.param_value/365 * s.replenishment_cycle_days, 6) AS co_overage_cost,
    ROUND(
      (cp_cu.param_value / NULLIF(s.avg_daily_demand,0))
      / NULLIF( (cp_cu.param_value / NULLIF(s.avg_daily_demand,0)) + (cp_cc.param_value/365 * s.replenishment_cycle_days), 0)
    , 4) AS critical_ratio,
    ROUND(fn_norm_s_inv(
      (cp_cu.param_value / NULLIF(s.avg_daily_demand,0))
      / NULLIF( (cp_cu.param_value / NULLIF(s.avg_daily_demand,0)) + (cp_cc.param_value/365 * s.replenishment_cycle_days), 0)
    ), 4) AS z_value,
    ROUND(
      LEAST(
        GREATEST(
          s.avg_daily_demand * s.replenishment_cycle_days
          + fn_norm_s_inv(
              (cp_cu.param_value / NULLIF(s.avg_daily_demand,0))
              / NULLIF( (cp_cu.param_value / NULLIF(s.avg_daily_demand,0)) + (cp_cc.param_value/365 * s.replenishment_cycle_days), 0)
            ) * s.std_daily_demand * SQRT(s.replenishment_cycle_days)
        , 0)
      , s.max_cash_capacity)
    , -3) AS optimal_order_up_to_level
FROM v_atm_demand_stats s
CROSS JOIN (SELECT param_value FROM cost_parameters WHERE param_name='cash_out_penalty_per_incident') cp_cu
CROSS JOIN (SELECT param_value FROM cost_parameters WHERE param_name='cost_of_capital_annual') cp_cc;

SELECT atm_id, location_type, critical_ratio, z_value, max_cash_capacity, optimal_order_up_to_level
FROM v_newsvendor_optimal
ORDER BY atm_id;

INSERT INTO atm_policy_level (atm_id, policy_name, order_up_to_level)
SELECT atm_id, 'OPTIMIZED', optimal_order_up_to_level FROM v_newsvendor_optimal;

INSERT INTO fact_replenishment (atm_id, calendar_date, policy_name, cycle_id, order_up_to_level, cash_loaded, cit_trip_cost)
SELECT
    a.atm_id,
    c.calendar_date,
    'OPTIMIZED',
    FLOOR((c.day_seq - 1) / a.replenishment_cycle_days),
    pl.order_up_to_level,
    pl.order_up_to_level,
    (SELECT param_value FROM cost_parameters WHERE param_name = 'cit_trip_fixed_cost')
      + pl.order_up_to_level / 100000 * (SELECT param_value FROM cost_parameters WHERE param_name = 'cit_variable_cost_per_lakh')
FROM dim_atm a
JOIN dim_calendar c ON (c.day_seq - 1) % a.replenishment_cycle_days = 0
JOIN atm_policy_level pl ON pl.atm_id = a.atm_id AND pl.policy_name = 'OPTIMIZED';

INSERT INTO fact_daily_operations
    (atm_id, calendar_date, policy_name, cycle_id, cash_available_start_of_day,
     demand_true, cash_dispensed, cash_out_flag, unmet_demand, cash_remaining_end_of_day)
WITH sim AS (
    SELECT
        dt.atm_id,
        dt.calendar_date,
        FLOOR((dc.day_seq - 1) / a.replenishment_cycle_days) AS cycle_id,
        pl.order_up_to_level,
        dt.demand_true,
        SUM(dt.demand_true) OVER (
            PARTITION BY dt.atm_id, FLOOR((dc.day_seq - 1) / a.replenishment_cycle_days)
            ORDER BY dc.day_seq
            ROWS UNBOUNDED PRECEDING
        ) AS cum_demand_incl_today
    FROM fact_demand_true dt
    JOIN dim_calendar dc ON dc.calendar_date = dt.calendar_date
    JOIN dim_atm a       ON a.atm_id = dt.atm_id
    JOIN atm_policy_level pl ON pl.atm_id = dt.atm_id AND pl.policy_name = 'OPTIMIZED'
)
SELECT
    atm_id, calendar_date, 'OPTIMIZED', cycle_id,
    GREATEST(order_up_to_level - (cum_demand_incl_today - demand_true), 0)                             AS cash_available_start_of_day,
    demand_true,
    LEAST(demand_true, GREATEST(order_up_to_level - (cum_demand_incl_today - demand_true), 0))         AS cash_dispensed,
    CASE WHEN demand_true > GREATEST(order_up_to_level - (cum_demand_incl_today - demand_true), 0)
         THEN 1 ELSE 0 END                                                                              AS cash_out_flag,
    GREATEST(demand_true - GREATEST(order_up_to_level - (cum_demand_incl_today - demand_true), 0), 0)   AS unmet_demand,
    GREATEST(order_up_to_level - cum_demand_incl_today, 0)                                              AS cash_remaining_end_of_day
FROM sim;

-- ---------------------------------------------------------------------------
-- 9.11  POLICY COMPARISON -- THE BUSINESS CASE (AS-IS vs OPTIMIZED)
-- ---------------------------------------------------------------------------
CREATE OR REPLACE VIEW v_policy_comparison AS
WITH carrying AS (
    SELECT policy_name, SUM(cash_remaining_end_of_day) AS total_end_balance_rupee_days
    FROM fact_daily_operations GROUP BY policy_name
),
service AS (
    SELECT policy_name,
           SUM(cash_out_flag) AS stockout_days,
           SUM(unmet_demand) AS total_unmet_demand,
           ROUND(100 * SUM(cash_dispensed) / SUM(demand_true), 3) AS fill_rate_pct
    FROM fact_daily_operations GROUP BY policy_name
),
cit AS (
    SELECT policy_name, COUNT(*) AS trips, SUM(cit_trip_cost) AS total_cit_cost
    FROM fact_replenishment GROUP BY policy_name
)
SELECT
    c.policy_name,
    ROUND(c.total_end_balance_rupee_days * cc.param_value / 365, 0) AS idle_cash_carrying_cost,
    sv.stockout_days,
    sv.fill_rate_pct,
    ROUND(sv.total_unmet_demand,0) AS total_unmet_demand,
    ROUND(sv.stockout_days * pen.param_value, 0) AS stockout_penalty_cost,
    ci.trips AS cit_trips,
    ROUND(ci.total_cit_cost,0) AS cit_cost,
    ROUND(
        c.total_end_balance_rupee_days * cc.param_value / 365
        + sv.stockout_days * pen.param_value
        + ci.total_cit_cost
    , 0) AS total_network_cost
FROM carrying c
JOIN service sv ON sv.policy_name = c.policy_name
JOIN cit ci ON ci.policy_name = c.policy_name
CROSS JOIN (SELECT param_value FROM cost_parameters WHERE param_name='cost_of_capital_annual') cc
CROSS JOIN (SELECT param_value FROM cost_parameters WHERE param_name='cash_out_penalty_per_incident') pen;

SELECT * FROM v_policy_comparison;


SELECT
    a.fill_rate_pct AS as_is_fill_rate_pct,
    o.fill_rate_pct AS optimized_fill_rate_pct,
    ROUND(o.fill_rate_pct - a.fill_rate_pct, 2) AS fill_rate_improvement_pp,
    a.stockout_days AS as_is_stockout_days,
    o.stockout_days AS optimized_stockout_days,
    ROUND(100.0 * (a.stockout_days - o.stockout_days) / a.stockout_days, 1) AS stockout_reduction_pct,
    a.total_network_cost AS as_is_total_cost,
    o.total_network_cost AS optimized_total_cost,
    ROUND(a.total_network_cost - o.total_network_cost, 0) AS annualized_2yr_savings,
    ROUND(100.0 * (a.total_network_cost - o.total_network_cost) / a.total_network_cost, 2) AS pct_cost_reduction
FROM v_policy_comparison a
JOIN v_policy_comparison o ON a.policy_name='AS_IS' AND o.policy_name='OPTIMIZED';