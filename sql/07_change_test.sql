-- ----------------------------------------------------------------------------------------------------
-- 1. Save a "before" copy of Curated and Serving to use as a comparison baseline
-- ----------------------------------------------------------------------------------------------------

CREATE OR REPLACE TABLE `seis732-508701.seis732_project.charges_fact_baseline` AS
SELECT * FROM `seis732-508701.seis732_project.inpatient_charges_fact`;

CREATE OR REPLACE TABLE `seis732-508701.seis732_project.hospital_dim_baseline` AS
SELECT * FROM `seis732-508701.seis732_project.hospital_dim`;

CREATE OR REPLACE TABLE `seis732-508701.seis732_project.drg_dim_baseline` AS
SELECT * FROM `seis732-508701.seis732_project.drg_dim`;

CREATE OR REPLACE TABLE `seis732-508701.seis732_project.serving_baseline` AS
SELECT * FROM `seis732-508701.seis732_project.inpatient_charges_totals_and_ratios`;

-- ----------------------------------------------------------------------------------------------------
-- 2. Confirm source hasn't changed
-- ----------------------------------------------------------------------------------------------------

-- Run the query in 02_ingest.sql section 2a for the CMS tables to compare last_modified time and row
-- counts with the "## Reproducing the same input" table in p2-build.md section 1.
SELECT table_id, 'source' AS src, row_count, TIMESTAMP_MILLIS(last_modified_time) AS last_modified
  FROM `bigquery-public-data.cms_medicare.__TABLES__`
 WHERE table_id LIKE 'inpatient_charges_20%' OR table_id = 'hospital_general_info'
UNION ALL
SELECT table_id, 'raw' AS src, row_count, TIMESTAMP_MILLIS(last_modified_time) AS last_modified
  FROM `seis732-508701.seis732_project.__TABLES__`
 WHERE table_id LIKE 'inpatient_charges_20%' OR table_id LIKE 'hospital_general_info_%'
ORDER BY table_id, src;
-- table_id	src	row_count	last_modified
-- hospital_general_info	source	5336	2021-08-05 14:23:06 UTC
-- hospital_general_info_snapshot	raw	5336	2026-12-03 00:54:19 UTC
-- inpatient_charges_2011	source	163065	2024-10-11 16:01:33 UTC
-- inpatient_charges_2011_snapshot	raw	163065	2026-12-03 00:54:07 UTC
-- inpatient_charges_2012	source	157747	2024-10-11 16:01:34 UTC
-- inpatient_charges_2012_snapshot	raw	157747	2026-12-03 00:54:10 UTC
-- inpatient_charges_2013	source	153600	2024-10-11 16:01:30 UTC
-- inpatient_charges_2013_snapshot	raw	153600	2026-12-03 00:54:13 UTC
-- inpatient_charges_2014	source	202656	2024-10-11 16:01:33 UTC
-- inpatient_charges_2014_snapshot	raw	202656	2026-12-03 00:54:16 UTC
-- inpatient_charges_2015	source	201876	2024-10-11 16:01:42 UTC
-- inpatient_charges_2015_snapshot	raw	201876	2026-12-03 00:54:18 UTC

-- These values match the earlier recorded values in section 1.

-- ----------------------------------------------------------------------------------------------------
-- 3. Re-run the pipeline in order from Raw, Curated, through Serving
-- ----------------------------------------------------------------------------------------------------

-- a. Run 02_ingest.sql.
-- Run Time: Dec 2, 2026, 6:54:05 PM UTC-6

-- b. Run 03_curate.sql.
-- Run Time: Dec 2, 2026, 7:00:40 PM UTC-6

-- c. Run 05_serving.sql section 1.
-- Run Time: Dec 2, 2026, 7:08:35 PM UTC-6

-- d. Verify load_dates are updated, to prove rerun reloaded the data.
SELECT MIN(load_date) AS min_load, MAX(load_date) AS max_load
  FROM (SELECT DISTINCT load_date FROM `seis732-508701.seis732_project.inpatient_charges_2011_snapshot` UNION ALL
        SELECT DISTINCT load_date FROM `seis732-508701.seis732_project.inpatient_charges_2012_snapshot` UNION ALL
        SELECT DISTINCT load_date FROM `seis732-508701.seis732_project.inpatient_charges_2013_snapshot` UNION ALL
        SELECT DISTINCT load_date FROM `seis732-508701.seis732_project.inpatient_charges_2014_snapshot` UNION ALL
        SELECT DISTINCT load_date FROM `seis732-508701.seis732_project.inpatient_charges_2015_snapshot` UNION ALL
        SELECT DISTINCT load_date FROM `seis732-508701.seis732_project.hospital_general_info_snapshot`);
-- min_load	max_load
-- 2026-12-03 00:54:06.090319 UTC	2026-12-03 00:54:18.946596 UTC

-- ----------------------------------------------------------------------------------------------------
-- 4. Compare that Curated and Serving post-rerun to the baseline copy we took earlier
-- ----------------------------------------------------------------------------------------------------

SELECT 'current_not_in_baseline' AS side, COUNT(*) AS cnt
  FROM (SELECT * FROM `seis732-508701.seis732_project.inpatient_charges_fact`
        EXCEPT DISTINCT SELECT * FROM `seis732-508701.seis732_project.charges_fact_baseline`)
UNION ALL
SELECT 'baseline_not_in_current', COUNT(*)
  FROM (SELECT * FROM `seis732-508701.seis732_project.charges_fact_baseline`
        EXCEPT DISTINCT SELECT * FROM `seis732-508701.seis732_project.inpatient_charges_fact`);
-- side	cnt
-- current_not_in_baseline	0
-- baseline_not_in_current	0

SELECT 'current_not_in_baseline' AS side, COUNT(*) AS cnt
  FROM (SELECT * FROM `seis732-508701.seis732_project.hospital_dim`
        EXCEPT DISTINCT SELECT * FROM `seis732-508701.seis732_project.hospital_dim_baseline`)
UNION ALL
SELECT 'baseline_not_in_current', COUNT(*)
  FROM (SELECT * FROM `seis732-508701.seis732_project.hospital_dim_baseline`
        EXCEPT DISTINCT SELECT * FROM `seis732-508701.seis732_project.hospital_dim`);
-- side	cnt
-- current_not_in_baseline	0
-- baseline_not_in_current	0

SELECT 'current_not_in_baseline' AS side, COUNT(*) AS cnt
  FROM (SELECT * FROM `seis732-508701.seis732_project.drg_dim`
        EXCEPT DISTINCT SELECT * FROM `seis732-508701.seis732_project.drg_dim_baseline`)
UNION ALL
SELECT 'baseline_not_in_current', COUNT(*)
  FROM (SELECT * FROM `seis732-508701.seis732_project.drg_dim_baseline`
        EXCEPT DISTINCT SELECT * FROM `seis732-508701.seis732_project.drg_dim`);
-- side	cnt
-- current_not_in_baseline	0
-- baseline_not_in_current	0

SELECT 'current_not_in_baseline' AS side, COUNT(*) AS cnt
  FROM (SELECT * FROM `seis732-508701.seis732_project.inpatient_charges_totals_and_ratios`
        EXCEPT DISTINCT SELECT * FROM `seis732-508701.seis732_project.serving_baseline`)
UNION ALL
SELECT 'baseline_not_in_current', COUNT(*)
  FROM (SELECT * FROM `seis732-508701.seis732_project.serving_baseline`
        EXCEPT DISTINCT SELECT * FROM `seis732-508701.seis732_project.inpatient_charges_totals_and_ratios`);
-- side	cnt
-- baseline_not_in_current	0
-- current_not_in_baseline	0

-- Confirm counts match
SELECT (SELECT COUNT(*) FROM `seis732-508701.seis732_project.inpatient_charges_totals_and_ratios`) AS view_rows
     , (SELECT COUNT(*) FROM `seis732-508701.seis732_project.serving_baseline`) AS baseline_rows;
-- view_rows	baseline_rows
-- 878944	878944

-- ----------------------------------------------------------------------------------------------------
-- 5. Change one number that affects Serving
-- ----------------------------------------------------------------------------------------------------

-- a. Create a test copy of the input table as directed.
CREATE OR REPLACE TABLE `seis732-508701.seis732_project.inpatient_charges_2011_snapshot_test` AS
SELECT * FROM `seis732-508701.seis732_project.inpatient_charges_2011_snapshot`;

SELECT COUNT(*) AS cnt FROM `seis732-508701.seis732_project.inpatient_charges_2011_snapshot_test`;
-- cnt
-- 163065

-- b. Point the downstream SQL at the copy
-- This is done via the new sql/03_curate_test.sql file

-- c. Record the before values
-- Raw:
SELECT provider_id, drg_definition, total_discharges, average_covered_charges, average_medicare_payments
  FROM `seis732-508701.seis732_project.inpatient_charges_2011_snapshot_test`
 WHERE LPAD(provider_id, 6, '0') = '240080' AND SUBSTR(drg_definition, 1, 3) = '292';
-- provider_id	drg_definition	total_discharges	average_covered_charges	average_medicare_payments
-- 240080	292 - HEART FAILURE & SHOCK W CC	57	26583.0	9015.0

-- Curated:
SELECT hsp.provider_id_std, drg.drg_code, fct.total_discharges, fct.average_covered_charges, fct.average_medicare_payments
  FROM `seis732-508701.seis732_project.inpatient_charges_fact` fct
  JOIN `seis732-508701.seis732_project.hospital_dim` hsp
    ON fct.hospital_key = hsp.hospital_key
  JOIN `seis732-508701.seis732_project.drg_dim` drg
    ON fct.drg_id = drg.drg_id
 WHERE fct.year = 2011 AND hsp.provider_id_std = '240080' AND drg.drg_code = '292';
-- provider_id_std	drg_code	total_discharges	average_covered_charges	average_medicare_payments
-- 240080	292	57	26583.0	9015.0

-- Serving: the "before" values come from serving_baseline, so no separate query is needed here

-- d. Prediction of the change for C4 -> checking the effect
--    The predicted effect of changing average_covered_charges from 26583 to 36583 for 240080 / 292 / 2011:
--      Curated fact: 1 row changes. total_covered_charges will change 1,515,231 -> 2,085,231. Dims unchanged.
--      Serving, 240080/292/2011: charge_to_payment_ratio 2.9488 -> 4.0580; peer_ratio unchanged 3.0896;
--          ratio_vs_peers 0.9544 -> 1.3134; state_covered_charges 55,781,391 -> 56,351,391;
--          state_ratio 3.0856 -> 3.1172; ratio_vs_state 0.9556 -> 1.3018
--      Serving, ripple: the other 46 MN/292/2011 rows change (their peers include 240080);
--          240080's 2012-2015 rows for 292 change (years_above_peers 4 -> 5).
--          Should see at least 51 changed Serving rows.

-- e. UPDATE to make the one row change specified in (d) above.
UPDATE `seis732-508701.seis732_project.inpatient_charges_2011_snapshot_test`
   SET average_covered_charges = 36583
 WHERE LPAD(provider_id, 6, '0') = '240080' AND SUBSTR(drg_definition, 1, 3) = '292';
-- 1 row modified

-- f. Rerun the load steps 03_curate_test.sql and 05_serving.sql section 1
--    View create rerun not strictly needed but doing to be consistent
-- Run Time: Dec 2, 2026, 8:47:19 PM UTC-6

-- g. Record what changed in Curated and Serving
-- Raw:
SELECT provider_id, drg_definition, total_discharges, average_covered_charges, average_medicare_payments
  FROM `seis732-508701.seis732_project.inpatient_charges_2011_snapshot_test`
 WHERE LPAD(provider_id, 6, '0') = '240080' AND SUBSTR(drg_definition, 1, 3) = '292';
-- provider_id	drg_definition	total_discharges	average_covered_charges	average_medicare_payments
-- 240080	292 - HEART FAILURE & SHOCK W CC	57	36583.0	9015.0

-- Curated:
SELECT hsp.provider_id_std, drg.drg_code, fct.total_discharges, fct.average_covered_charges, fct.average_medicare_payments
  FROM `seis732-508701.seis732_project.inpatient_charges_fact` fct
  JOIN `seis732-508701.seis732_project.hospital_dim` hsp
    ON fct.hospital_key = hsp.hospital_key
  JOIN `seis732-508701.seis732_project.drg_dim` drg
    ON fct.drg_id = drg.drg_id
 WHERE fct.year = 2011 AND hsp.provider_id_std = '240080' AND drg.drg_code = '292';
-- provider_id_std	drg_code	total_discharges	average_covered_charges	average_medicare_payments
-- 240080	292	57	36583.0	9015.0

SELECT f.year, h.provider_id_std, d.drg_code
     , b.total_discharges AS discharges_before, f.total_discharges AS discharges_after
     , b.average_covered_charges AS avg_charges_before, f.average_covered_charges AS avg_charges_after
     , b.total_covered_charges AS total_charges_before, f.total_covered_charges AS total_charges_after
     , b.total_medicare_payments AS total_payments_before, f.total_medicare_payments AS total_payments_after
  FROM `seis732-508701.seis732_project.inpatient_charges_fact` f
  JOIN `seis732-508701.seis732_project.charges_fact_baseline` b
    ON f.hospital_key = b.hospital_key AND f.drg_id = b.drg_id AND f.year = b.year
  JOIN `seis732-508701.seis732_project.hospital_dim` h
    ON f.hospital_key = h.hospital_key
  JOIN `seis732-508701.seis732_project.drg_dim` d
    ON f.drg_id = d.drg_id
 WHERE f.year = 2011 AND h.provider_id_std = '240080' AND d.drg_code = '292';
-- year	provider_id_std	drg_code	discharges_before	discharges_after	avg_charges_before	avg_charges_after	total_charges_before	total_charges_after	total_payments_before	total_payments_after
-- 2011	240080	292	57	57	26583.0	36583.0	1515231.0	2085231.0	513855.0	513855.0

-- Serving
SELECT year, state, drg_code, provider_id_std = '240080' AS is_changed_hospital, COUNT(*) AS changed_rows
  FROM (SELECT * FROM `seis732-508701.seis732_project.inpatient_charges_totals_and_ratios`
        EXCEPT DISTINCT
        SELECT * FROM `seis732-508701.seis732_project.serving_baseline`)
GROUP BY 1, 2, 3, 4 ORDER BY 1, 2, 3, 4;
-- year	state	drg_code	is_changed_hospital	changed_rows
-- 2011	MN	292	false	46
-- 2011	MN	292	true	1
-- 2012	MN	292	true	1
-- 2013	MN	292	true	1
-- 2014	MN	292	true	1
-- 2015	MN	292	true	1

SELECT b.charge_to_payment_ratio AS ratio_before, v.charge_to_payment_ratio AS ratio_after
     , b.peer_ratio AS peer_before, v.peer_ratio AS peer_after
     , b.ratio_vs_peers AS vs_peers_before, v.ratio_vs_peers AS vs_peers_after
     , b.state_ratio AS state_before, v.state_ratio AS state_after
     , b.years_above_peers AS above_before, v.years_above_peers AS above_after
  FROM `seis732-508701.seis732_project.inpatient_charges_totals_and_ratios` v
  JOIN `seis732-508701.seis732_project.serving_baseline` b
    ON v.year = b.year AND v.provider_id_std = b.provider_id_std AND v.drg_code = b.drg_code
 WHERE v.year = 2011 AND v.provider_id_std = '240080' AND v.drg_code = '292';
-- ratio_before	ratio_after	peer_before	peer_after	vs_peers_before	vs_peers_after	state_before	state_after	above_before	above_after
-- 2.9487520798668885	4.0580144204104274	3.0896367208043256	3.0896367208043256	0.9544009041617163	1.3134276897621815	3.0856321217246538	3.1171625349655687	4	5

-- h. Restore and rerun
UPDATE `seis732-508701.seis732_project.inpatient_charges_2011_snapshot_test`
   SET average_covered_charges = 26583
 WHERE LPAD(provider_id, 6, '0') = '240080' AND SUBSTR(drg_definition, 1, 3) = '292';
-- 1 row modified

-- Rerun the load steps 03_curate_test.sql and 05_serving.sql section 1
-- Run Time: Dec 2, 2026, 9:19:14 PM UTC-6

-- Confirm all tables back in their original state
SELECT 'current_not_in_baseline' AS side, COUNT(*) AS cnt
  FROM (SELECT * FROM `seis732-508701.seis732_project.inpatient_charges_fact`
        EXCEPT DISTINCT SELECT * FROM `seis732-508701.seis732_project.charges_fact_baseline`)
UNION ALL
SELECT 'baseline_not_in_current', COUNT(*)
  FROM (SELECT * FROM `seis732-508701.seis732_project.charges_fact_baseline`
        EXCEPT DISTINCT SELECT * FROM `seis732-508701.seis732_project.inpatient_charges_fact`);
-- side	cnt
-- baseline_not_in_current	0
-- current_not_in_baseline	0

SELECT 'current_not_in_baseline' AS side, COUNT(*) AS cnt
  FROM (SELECT * FROM `seis732-508701.seis732_project.hospital_dim`
        EXCEPT DISTINCT SELECT * FROM `seis732-508701.seis732_project.hospital_dim_baseline`)
UNION ALL
SELECT 'baseline_not_in_current', COUNT(*)
  FROM (SELECT * FROM `seis732-508701.seis732_project.hospital_dim_baseline`
        EXCEPT DISTINCT SELECT * FROM `seis732-508701.seis732_project.hospital_dim`);
-- side	cnt
-- current_not_in_baseline	0
-- baseline_not_in_current	0

SELECT 'current_not_in_baseline' AS side, COUNT(*) AS cnt
  FROM (SELECT * FROM `seis732-508701.seis732_project.drg_dim`
        EXCEPT DISTINCT SELECT * FROM `seis732-508701.seis732_project.drg_dim_baseline`)
UNION ALL
SELECT 'baseline_not_in_current', COUNT(*)
  FROM (SELECT * FROM `seis732-508701.seis732_project.drg_dim_baseline`
        EXCEPT DISTINCT SELECT * FROM `seis732-508701.seis732_project.drg_dim`);
-- side	cnt
-- current_not_in_baseline	0
-- baseline_not_in_current	0

SELECT 'current_not_in_baseline' AS side, COUNT(*) AS cnt
  FROM (SELECT * FROM `seis732-508701.seis732_project.inpatient_charges_totals_and_ratios`
        EXCEPT DISTINCT SELECT * FROM `seis732-508701.seis732_project.serving_baseline`)
UNION ALL
SELECT 'baseline_not_in_current', COUNT(*)
  FROM (SELECT * FROM `seis732-508701.seis732_project.serving_baseline`
        EXCEPT DISTINCT SELECT * FROM `seis732-508701.seis732_project.inpatient_charges_totals_and_ratios`);
-- side	cnt
-- current_not_in_baseline	0
-- baseline_not_in_current	0

-- Confirm Serving counts match
SELECT (SELECT COUNT(*) FROM `seis732-508701.seis732_project.inpatient_charges_totals_and_ratios`) AS view_rows
     , (SELECT COUNT(*) FROM `seis732-508701.seis732_project.serving_baseline`) AS baseline_rows;
-- view_rows	baseline_rows
-- 878944	878944

-- Confirm snapshot _test matches the original version
SELECT 'current_not_in_baseline' AS side, COUNT(*) AS cnt
  FROM (SELECT * FROM `seis732-508701.seis732_project.inpatient_charges_2011_snapshot_test`
        EXCEPT DISTINCT SELECT * FROM `seis732-508701.seis732_project.inpatient_charges_2011_snapshot`)
UNION ALL
SELECT 'baseline_not_in_current', COUNT(*)
  FROM (SELECT * FROM `seis732-508701.seis732_project.inpatient_charges_2011_snapshot`
        EXCEPT DISTINCT SELECT * FROM `seis732-508701.seis732_project.inpatient_charges_2011_snapshot_test`);
-- side	cnt
-- current_not_in_baseline	0
-- baseline_not_in_current	0
