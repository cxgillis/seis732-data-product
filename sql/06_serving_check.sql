-- ----------------------------------------------------------------------------------------------------
-- 1. Advanced C3: Benchmark including vs excluding the hospital itself (i.e. peer_ratio IS NOT NULL)
--              This is to attempt the Advanced case: Investigate a consequential pipeline alternative
--              or source constraint and verify why the chosen treatment preserves analytical meaning.
-- ----------------------------------------------------------------------------------------------------

-- First compare by payment share of the hospital compared to the rest of the state
SELECT share_bucket
     , COUNT(*) AS rows_with_peers, COUNTIF(sign_flips) AS sign_flips, COUNTIF(diff_over_10pct) AS diff_over_10pct
     , COUNTIF(lost_much_higher) AS lost_much_higher, COUNTIF(lost_much_lower) AS lost_much_lower
  FROM (SELECT CASE WHEN hospital_payment_share < 0.10 THEN '1: <10%'
                    WHEN hospital_payment_share < 0.50 THEN '2: 10-50%'
                    ELSE '3: >=50%' END AS share_bucket
             , ((ratio_vs_state > 1) != (ratio_vs_peers > 1)) AS sign_flips
             , (ABS(ratio_vs_peers / ratio_vs_state - 1) > 0.10) AS diff_over_10pct
             , (ratio_vs_peers >= 1.5 AND ratio_vs_state < 1.5) AS lost_much_higher
             , (ratio_vs_peers <= 1/1.5 AND ratio_vs_state > 1/1.5) AS lost_much_lower
          FROM `seis732-508701.seis732_project.inpatient_charges_totals_and_ratios`
         WHERE peer_ratio IS NOT NULL) by_share
GROUP BY share_bucket ORDER BY share_bucket;
-- share_bucket	rows_with_peers	sign_flips	diff_over_10pct	lost_much_higher	lost_much_lower
-- 1: <10%	785886	0	628	4006	3829
-- 2: 10-50%	79297	0	11314	3769	3142
-- 3: >=50%	5978	0	3917	641	945

-- Next calculate the same thing but compare by how many hospitals are in the state
SELECT state_size_bucket
     , COUNT(*) AS rows_with_peers, COUNTIF(sign_flips) AS sign_flips, COUNTIF(diff_over_10pct) AS diff_over_10pct
     , COUNTIF(lost_much_higher) AS lost_much_higher, COUNTIF(lost_much_lower) AS lost_much_lower
  FROM (SELECT CASE WHEN hospitals_in_state = 2 THEN '1: 2'
                    WHEN hospitals_in_state BETWEEN 3 AND 5 THEN '2: 3-5'
                    WHEN hospitals_in_state BETWEEN 6 AND 20 THEN '3: 6-20'
                    ELSE '4: > 20' END AS state_size_bucket
             , ((ratio_vs_state > 1) != (ratio_vs_peers > 1)) AS sign_flips
             , (ABS(ratio_vs_peers / ratio_vs_state - 1) > 0.10) AS diff_over_10pct
             , (ratio_vs_peers >= 1.5 AND ratio_vs_state < 1.5) AS lost_much_higher
             , (ratio_vs_peers <= 1/1.5 AND ratio_vs_state > 1/1.5) AS lost_much_lower
          FROM `seis732-508701.seis732_project.inpatient_charges_totals_and_ratios`
         WHERE peer_ratio IS NOT NULL) by_size
GROUP BY state_size_bucket ORDER BY state_size_bucket;
-- state_size_bucket	rows_with_peers	sign_flips	diff_over_10pct	lost_much_higher	lost_much_lower
-- 1: 2	8564	0	5014	1162	993
-- 2: 3-5	28421	0	6981	1760	1531
-- 3: 6-20	149859	0	3570	2825	2598
-- 4: > 20	684317	0	294	2669	2794

-- ----------------------------------------------------------------------------------------------------
-- 2. Check if any inconsistencies between hospital state when using lookup vs charges source
-- ----------------------------------------------------------------------------------------------------

SELECT h.lookup_source
     , COUNT(*)                                AS compared_rows
     , COUNTIF(s.provider_state != h.state)    AS mismatched_rows
  FROM `seis732-508701.seis732_project.union_charges_stg` s
  JOIN `seis732-508701.seis732_project.hospital_dim` h
    ON s.provider_id_std = h.provider_id_std
 WHERE NOT (s.rej_missing_key OR s.rej_drg_pattern OR s.rej_missing_measure OR s.rej_nonpositive_payment)
GROUP BY h.lookup_source;
-- lookup_source	compared_rows	mismatched_rows
-- lookup	845701	0
-- charges	33243	0

-- ----------------------------------------------------------------------------------------------------
-- 3. Check one number: independent recalculation of ratio_vs_peers from Raw snapshot (2011, 240080, DRG 292)
--
--  Rules re-implemented from Raw to Serving:
--    total_discharges          = source
--    average_covered_charges   = source
--    average_medicare_payments = source
--    total_covered_charges     = total_discharges * average_covered_charges
--    total_medicare_payments   = total_discharges * average_medicare_payments
--    state_covered_charges     = SUM(total_covered_charges) OVER (PARTITION BY state, drg_code, `year`)
--    state_medicare_payments   = SUM(total_medicare_payments) OVER (PARTITION BY state, drg_code, `year`)
--    charge_to_payment_ratio   = SAFE_DIVIDE(total_covered_charges, total_medicare_payments)
--    peer_ratio                = SAFE_DIVIDE(state_covered_charges - total_covered_charges, state_medicare_payments - total_medicare_payments)
--             (direct calc)    = SAFE_DIVIDE(SUM(total_discharges * average_covered_charges), SUM(total_discharges * average_medicare_payments))
--    ratio_vs_peers            = SAFE_DIVIDE(charge_to_payment_ratio, peer_ratio)
-- ----------------------------------------------------------------------------------------------------

-- Serving view values
SELECT year, provider_id_std, drg_code, hospitals_in_state, peer_ratio, ratio_vs_peers
  FROM `seis732-508701.seis732_project.inpatient_charges_totals_and_ratios`
 WHERE year = 2011 AND provider_id_std = '240080' AND drg_code = '292';
-- year	provider_id_std	drg_code	hospitals_in_state	peer_ratio	ratio_vs_peers
-- 2011	240080	292	47	3.0896367208043256	0.9544009041617163

WITH src AS (
    SELECT 2011 AS year, LPAD(provider_id, 6, '0') AS provider_id_std, SUBSTR(drg_definition, 1, 3) AS drg_code
         , provider_state AS state, total_discharges, average_covered_charges, average_medicare_payments
      FROM `seis732-508701.seis732_project.inpatient_charges_2011_snapshot`
     WHERE SUBSTR(drg_definition, 1, 3) = '292' AND provider_state = 'MN'
),
st AS (
    SELECT year, provider_id_std, drg_code
         , total_discharges * average_covered_charges AS total_covered_charges
         , total_discharges * average_medicare_payments AS total_medicare_payments
         , SUM (total_discharges * average_covered_charges) OVER (PARTITION BY state, drg_code, `year`) AS state_covered_charges
         , SUM (total_discharges * average_medicare_payments) OVER (PARTITION BY state, drg_code, `year`) AS state_medicare_payments
      FROM src
),
pr AS (
  SELECT SAFE_DIVIDE(SUM(total_discharges * average_covered_charges),
                    SUM(total_discharges * average_medicare_payments)) AS peer_ratio_direct
    FROM src
   WHERE provider_id_std != '240080'
),
rt AS (
    SELECT year, provider_id_std, drg_code, COUNT(DISTINCT provider_id_std) OVER () AS hospitals_in_state
         , SAFE_DIVIDE(total_covered_charges, total_medicare_payments) AS charge_to_payment_ratio
         , SAFE_DIVIDE(state_covered_charges - total_covered_charges, state_medicare_payments - total_medicare_payments) AS peer_ratio
      FROM st
)
SELECT year, provider_id_std, drg_code, hospitals_in_state, peer_ratio_direct, peer_ratio
     , SAFE_DIVIDE(charge_to_payment_ratio, peer_ratio) AS ratio_vs_peers
  FROM rt
  CROSS JOIN pr
 WHERE provider_id_std = '240080';
-- year	provider_id_std	drg_code	hospitals_in_state	peer_ratio_direct	peer_ratio	ratio_vs_peers
-- 2011	240080	292	47	3.0896367208043256	3.0896367208043256	0.9544009041617163

-- ----------------------------------------------------------------------------------------------------
-- 4. Advanced C5: Effect of the inferred hospitals (lookup_source = 'charges') on comparisons
--    P2 didn't measure this: do inferred hospitals charge differently, and would excluding them
--    change the lookup hospitals' comparisons?
-- ----------------------------------------------------------------------------------------------------

-- 4a. Do inferred hospitals compare to their peers differently from lookup hospitals?
SELECT lookup_source
     , COUNT(*) AS rows_all
     , COUNT(ratio_vs_peers) AS rows_with_peers
     , APPROX_QUANTILES(ratio_vs_peers, 2 IGNORE NULLS)[OFFSET(1)] AS median_vs_peers
     , ROUND(COUNTIF(ratio_vs_peers > 1) / COUNT(ratio_vs_peers), 3) AS share_above_peers
     , ROUND(COUNTIF(ratio_vs_peers >= 1.5) / COUNT(ratio_vs_peers), 3) AS share_much_higher
     , ROUND(COUNTIF(ratio_vs_peers <= 1/1.5) / COUNT(ratio_vs_peers), 3) AS share_much_lower
  FROM `seis732-508701.seis732_project.inpatient_charges_totals_and_ratios`
GROUP BY lookup_source ORDER BY lookup_source;
-- lookup_source	rows_all	rows_with_peers	median_vs_peers	share_above_peers	share_much_higher	share_much_lower
-- charges	33243	33201	0.97266505214395849	0.463	0.144	0.214
-- lookup	845701	837960	0.95098018725284372	0.44	0.099	0.165

-- 4b. If inferred hospitals were excluded, how would the lookup hospitals' comparisons change?
WITH v AS (
    SELECT *
         , SUM(IF(lookup_source = 'lookup', total_covered_charges, 0)) OVER st AS lk_charges
         , SUM(IF(lookup_source = 'lookup', total_medicare_payments, 0)) OVER st AS lk_payments
         , COUNTIF(lookup_source = 'lookup') OVER st AS lk_hospitals
      FROM `seis732-508701.seis732_project.inpatient_charges_totals_and_ratios`
    WINDOW st AS (PARTITION BY state, drg_code, `year`)
),
w AS (
    SELECT *
         , SAFE_DIVIDE(charge_to_payment_ratio,
                       SAFE_DIVIDE(lk_charges - total_covered_charges, lk_payments - total_medicare_payments))
           AS ratio_vs_lookup_peers
      FROM v
     WHERE lookup_source = 'lookup' AND peer_ratio IS NOT NULL
)
SELECT COUNT(*) AS lookup_rows_with_peers
     , COUNTIF(lk_hospitals < hospitals_in_state) AS rows_with_inferred_peers
     , COUNTIF(ratio_vs_lookup_peers IS NULL) AS lose_all_peers
     , COUNTIF((ratio_vs_peers > 1) != (ratio_vs_lookup_peers > 1)) AS direction_flips
     , COUNTIF(ABS(SAFE_DIVIDE(ratio_vs_lookup_peers, ratio_vs_peers) - 1) > 0.10) AS diff_over_10pct
     , COUNTIF((ratio_vs_peers >= 1.5) != (ratio_vs_lookup_peers >= 1.5)) AS much_higher_changes
     , COUNTIF((ratio_vs_peers <= 1/1.5) != (ratio_vs_lookup_peers <= 1/1.5)) AS much_lower_changes
  FROM w;
-- lookup_rows_with_peers	rows_with_inferred_peers	lose_all_peers	direction_flips	diff_over_10pct	much_higher_changes	much_lower_changes
-- 837960	550829	49	4564	1181	2077	2803
