-- ----------------------------------------------------------------------------------------------------
-- 1. Build Serving
-- ----------------------------------------------------------------------------------------------------

CREATE OR REPLACE VIEW `seis732-508701.seis732_project.inpatient_charges_totals_and_ratios` AS
WITH base AS (
    SELECT fct.year, hsp.provider_id_std, hsp.hospital_name, hsp.city, hsp.state, hsp.hospital_type
         , hsp.hospital_ownership, hsp.lookup_source, drg.drg_code, drg.drg_label
         , fct.total_discharges, fct.average_covered_charges, fct.total_covered_charges, fct.total_medicare_payments
         , SAFE_DIVIDE(fct.total_covered_charges, fct.total_medicare_payments) AS charge_to_payment_ratio
      FROM `seis732-508701.seis732_project.inpatient_charges_fact` fct
      JOIN `seis732-508701.seis732_project.hospital_dim` hsp
        ON fct.hospital_key = hsp.hospital_key
      JOIN `seis732-508701.seis732_project.drg_dim` drg
        ON fct.drg_id = drg.drg_id
),
wndw AS (
    SELECT *
         , COUNT(*) OVER st AS hospitals_in_state
         , SUM(total_covered_charges) OVER st AS state_covered_charges
         , SUM(total_medicare_payments) OVER st AS state_medicare_payments
      FROM base
    WINDOW st AS (PARTITION BY state, drg_code, `year`)
),
ratios AS (
    SELECT *
         , SAFE_DIVIDE(total_medicare_payments, state_medicare_payments) AS hospital_payment_share
         , SAFE_DIVIDE(state_covered_charges, state_medicare_payments) AS state_ratio
         , SAFE_DIVIDE(state_covered_charges - total_covered_charges, state_medicare_payments - total_medicare_payments) AS peer_ratio
      FROM wndw
),
fin AS (
    SELECT *
         , SAFE_DIVIDE(charge_to_payment_ratio, state_ratio) AS ratio_vs_state
         , SAFE_DIVIDE(charge_to_payment_ratio, peer_ratio) AS ratio_vs_peers
      FROM ratios
)
SELECT *
     , COUNT(*) OVER (PARTITION BY provider_id_std, drg_code) AS years_billed
     , COUNTIF(ratio_vs_peers > 1) OVER (PARTITION BY provider_id_std, drg_code) AS years_above_peers
  FROM fin
;

-- ----------------------------------------------------------------------------------------------------
-- 2. Verification queries
-- ----------------------------------------------------------------------------------------------------

-- Count of distinct (year, provider_id_std, drg_code) values should equal serving row count of 878,944
SELECT COUNT(*) AS row_cnt
     , COUNT(DISTINCT CONCAT(CAST(`year` AS STRING), '|', provider_id_std, '|', drg_code)) AS distinct_grain
  FROM `seis732-508701.seis732_project.inpatient_charges_totals_and_ratios`;
-- 878944	878944

-- Row count where charge_to_payment_ratio IS NULL should equal 0, since P2 rule rejects payments <= 0
SELECT COUNT(*) AS cnt
  FROM `seis732-508701.seis732_project.inpatient_charges_totals_and_ratios`
 WHERE charge_to_payment_ratio IS NULL;
-- 0

-- Rows where hospitals_in_state = 1 vs rows where peer_ratio IS NULL should match counts and rows
SELECT COUNTIF(hospitals_in_state = 1) AS hospitals_in_state_count
     , COUNTIF(peer_ratio IS NULL) AS peer_ratio_null_count
     , COUNTIF(hospitals_in_state = 1 AND peer_ratio IS NULL) AS both_count
  FROM `seis732-508701.seis732_project.inpatient_charges_totals_and_ratios`;
-- 7783	7783	7783

-- Confirm that the share, the state ratio, and the peer ratio all agree with each other
SELECT COUNTIF(ABS(state_ratio - (hospital_payment_share * charge_to_payment_ratio
                                  + (1 - hospital_payment_share) * peer_ratio)) > 1e-9) AS compare_failures
     , COUNT(*) AS rows_with_peers
  FROM `seis732-508701.seis732_project.inpatient_charges_totals_and_ratios`
 WHERE peer_ratio IS NOT NULL;
-- 0	871161

-- Verify that the sum of hospital payment shares for each year, state, and DRG is 1.0
SELECT COUNT(*) AS cnt
  FROM (SELECT SUM(hospital_payment_share) AS total_hospital_payment_share
          FROM `seis732-508701.seis732_project.inpatient_charges_totals_and_ratios`
        GROUP BY year, state, drg_code) tot
 WHERE ABS(1 - total_hospital_payment_share) > 1e-9;
-- 0

-- Verify that the years billed range falls within 1-5 and years_above_peers <= years_billed is 0
SELECT COUNTIF(years_billed < 1 OR years_billed > 5) AS years_outside_range
     , COUNTIF(years_above_peers > years_billed) AS years_above_peers_exceeds_billed
  FROM `seis732-508701.seis732_project.inpatient_charges_totals_and_ratios`;
-- 0	0

-- Check count of rows missing state
SELECT COUNT(*) AS cnt
  FROM `seis732-508701.seis732_project.inpatient_charges_totals_and_ratios`
 WHERE state IS NULL;
-- 0
