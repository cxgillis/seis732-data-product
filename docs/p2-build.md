# P2–P3 Build: Ingestion, Curation, Serving, Reliability & Lineage

Audience and question: see [p1-plan.md](p1-plan.md)  
Model: [model.png](model.png)  
Code:
- [02_ingest.sql](../sql/02_ingest.sql)
- [03_curate.sql](../sql/03_curate.sql)
- [04_acceptance.sql](../sql/04_acceptance.sql)
- [05_serving.sql](../sql/05_serving.sql)
- [06_serving_check.sql](../sql/06_serving_check.sql)
- [07_change_test.sql](../sql/07_change_test.sql)
- [03_curate_test.sql](../sql/03_curate_test.sql)

# 1. Establish the input and run ingestion

## Audience, question and P2 scope

- Audience:
  - I defined my audience as employer benefits analysts, whose need is to compare the differing hospital charges
    for the same type of inpatient services and how those charges compared to what Medicare paid.
- Primary question:
  - Within a given state, which hospitals have historically charged much more or less than others in that state for
    the same type of stay?
- Part of the planned product this P2 path builds:
  - This P2 path builds the input and prep layers for the Historical Medicare Inpatient Charge and Payment Benchmarks
    data product.
  - It copies the source CMS inpatient charges and hospital general info into Raw snapshot tables, builds Curated with
    a fact table at a year/hospital/type-of-stay (DRG) grain along with dimension tables for hospital and DRG.
  - It also infers hospital dimension records missing from the hospital_general_info source by backfilling from the
    inpatient_charges_* tables, as otherwise in-state comparisons would be incomplete and inaccurate.
  - This provides the rows the Serving output will use to let the audience compare charges and payments across year,
    hospital, and DRG dimensions later in the Serving dataset.
  - Remaining P3 items: the Serving output with the ratio of sums, rerun and changed-input demos, and history verification.
- Changes to the P1 source or grain: There are no changes to either source or grain from P1.

## Source and subset

| Source object               | Full identifier                                                            | Subset used              |
|-----------------------------|----------------------------------------------------------------------------|--------------------------|
| Inpatient charges 2011–2015 | `bigquery-public-data.cms_medicare.inpatient_charges_2011` through `_2015` | All rows, all five years |
| Hospital lookup             | `bigquery-public-data.cms_medicare.hospital_general_info`                  | All rows                 |

## Build environment

- Google Cloud project: `seis732-508701`
- BigQuery dataset: `seis732_project`
- Processing location: US (the public dataset is also in US)

## Source-to-Raw step

- What is preserved:
  - I preserve all source columns, keep names and types unchanged, and add one TIMESTAMP column named `load_date` to
    identify when the snapshot tables were loaded.
- What is deliberately not done here:
  - I do not pad the hospital ID, split the DRG code into a separate field, or calculate any totals. These are all
    handled as part of loading Curated.
- Load choices:

| Decision                               | My choice             | Why it fits this source                                                                                                                                                                      |
|----------------------------------------|-----------------------|----------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------|
| Copy into my project or query in place | Copy into my project  | This ensures my results don't change if the CMS source changes.                                                                                                                              |
| Columns and types                      | Exactly mirror source | Raw mirrors the source, and the adjustments that are required will happen in Curated.                                                                                                        |
| Replace or append on rerun             | Replace               | Raw is the baseline Curated is reconciled against, and appending would inflate those counts on every rerun. The source is a fixed set of annual data, so prior copies wouldn't add anything. |
| Added column(s)                        | load_date             | Enables observability of latest refresh time of Raw from source data.                                                                                                                        |

- Code: [02_ingest.sql](../sql/02_ingest.sql)
- Raw objects created:
  - `inpatient_charges_2011_snapshot`
  - `inpatient_charges_2012_snapshot`
  - `inpatient_charges_2013_snapshot`
  - `inpatient_charges_2014_snapshot`
  - `inpatient_charges_2015_snapshot`
  - `hospital_general_info_snapshot`

## Verification of the input

- Date run / last verified: `2026-11-10 UTC`
- Run timestamps: All six Raw snapshot load_date values fall between 2026-11-10 04:09:40 and 2026-11-10 04:10:27 UTC

| Check                                                      | 02_ingest.sql section | Reference (source)                                 | Observed (Raw)                                     | Conclusion |
|------------------------------------------------------------|-----------------------|----------------------------------------------------|----------------------------------------------------|------------|
| Rows per snapshot (6 tables)                               | 2a                    | 163,065, 157,747, 153,600, 202,656, 201,876, 5,336 | 163,065, 157,747, 153,600, 202,656, 201,876, 5,336 | Matches    |
| Total charge rows                                          | 2b                    | 878,944 (from P1 profile)                          | 878,944                                            | Matches    |
| Snapshot vs source, excluding `load_date`, both directions | 2c/d                  | 0                                                  | 0                                                  | Matches    |
| `load_date` populated, one distinct value per table        | 2e                    | One distinct `load_date` per table                 | 1                                                  | Matches    |
| Confirm range of load_dates < 5 minutes apart              | 2f                    | Min and Max `load_dates` < 5 minutes apart         | Min: 2026-11-10 04:09:40, Max: 2026-11-10 04:10:27 | Matches    | 

- What one Raw row represents:
  - One Raw row represents an identical copy of the original CMS table row from source, with `load_date` added.

## Reproducing the same input

- Source last-modified time and row count recorded as-of `2026-11-10`:

| Source table             | Last-modified time      | Row count |
|--------------------------|-------------------------|-----------|
| `inpatient_charges_2011` | 2024-10-11 16:01:33 UTC | 163,065   |
| `inpatient_charges_2012` | 2024-10-11 16:01:34 UTC | 157,747   |
| `inpatient_charges_2013` | 2024-10-11 16:01:30 UTC | 153,600   |
| `inpatient_charges_2014` | 2024-10-11 16:01:33 UTC | 202,656   |
| `inpatient_charges_2015` | 2024-10-11 16:01:42 UTC | 201,876   |
| `hospital_general_info`  | 2021-08-05 14:23:06 UTC | 5,336     |

- Remaining limit:
  - The public source can't be pinned to a version, there is only one set of tables in the public BigQuery copy of
    the CMS data.
  - The charge tables were rewritten on `2024-10-11`, so the source can change.
  - Here the Raw snapshots are the preserved copy. Someone rerunning should first compare their source last_modified
    and row_count values with the table above; any mismatch means they aren’t working from the same input.
  - There is the time travel functionality, but that only extends out 7 days so beyond that there is no recovery of the
    original source tables states.

# 2. Build Curated at the intended grain

## What one Curated row represents

The primary Curated grain is the `inpatient_charges_fact` row: one row per `year`, padded provider ID (`provider_id_std`),
and 3-digit DRG code (`drg_code`). The key (`year`, `provider_id_std`, `drg_code`) identifies one row, aligning with my
source profiling which did not find any repeated groups across all 878,944 charge rows. My [Check 1](../sql/04_acceptance.sql)
confirmed the same on the Curated fact table: 878,944 rows and 878,944 distinct combinations.
The `year` field is taken from the source table, and each fact row carries foreign keys to the dimension tables: 
`hospital_key` to `hospital_dim` and `drg_id` to the `drg_dim` version in effect for that row's `year`. The fact row also
carries the averages, total discharges, and totals computed as (average × discharges) so that ratios can later be computed
as a ratio of sums.

## Curated objects

| Object                   | What one row represents                                                                                                                                                | Key                                   | Built from                                                                                                                                                                                                                                                                            |
|--------------------------|------------------------------------------------------------------------------------------------------------------------------------------------------------------------|---------------------------------------|---------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------|
| `union_charges_stg`      | One Raw charges row from any of the five years, with `year`, padded `provider_id_std`, `drg_code`, `drg_label`, and the rule flag `rej_*` fields added.                | `year`, `provider_id_std`, `drg_code` | Union of the five Raw `inpatient_charges_*_snapshot` tables.                                                                                                                                                                                                                          |
| `hospital_stg`           | One candidate hospital record: either a `hospital_general_info_snapshot` row (`lookup_source = 'lookup'`) or the best candidate for a hospital from the charge tables. | `provider_id_std`, `lookup_source`    | Raw lookup rows plus one row per hospital reference from `union_charges_stg` (candidate selected from latest year, then name, then row-hash tie-break).                                                                                                                               |
| `hospital_dim`           | One unique hospital (Type 1). Lookup rows are kept; a hospital billed in the charges but missing from the lookup gets an inferred row.                                 | `hospital_key` (surrogate)            | The surviving candidate per hospital from `hospital_stg`: the lookup row if present, otherwise the charge-derived row. The `hospital_key` is created from `FARM_FINGERPRINT(provider_id_std)`; `lookup_source` records which source was used.                                         |
| `drg_dim`                | One version of a DRG code (Type 2): a code's label over a year range.                                                                                                  | `drg_id` (surrogate)                  | Built one year at a time, 2011 to 2015, with a MERGE against each code's current version. A new version starts when the label differs from the current one (a reversion starts a new version), the old version ends the year before, and `last_year` is NULL for the current version. |
| `rejected_rows`          | One staging row (charge or hospital) that fails a validation rule, stored as a JSON string with its reject reasons, source table, and load date.                       | No key                                | Rows of `union_charges_stg` failing any of four charge rules, and rows of `hospital_stg` with a missing key. Expected to be empty.                                                                                                                                                    |
| `inpatient_charges_fact` | One year, hospital, and DRG combination.                                                                                                                               | `year`, `provider_id_std`, `drg_code` | Valid rows of `union_charges_stg` (staging minus rejected) joined to `hospital_dim` on `provider_id_std` and to `drg_dim` on `drg_code` where `first_year <= year AND (last_year IS NULL OR year <= last_year)`. The join provides `hospital_key` and `drg_id`.                       |

Code: [03_curate.sql](../sql/03_curate.sql)

## Rules

| Area                                     | Rule                                                                                                                                                                                                                                                                            | Why it supports the question / observed evidence                                                                                                                                                                                                                                                            |
|------------------------------------------|---------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------|-------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------|
| Types and fields                         | Keep the source types (`total_discharges` INT64, the three `average_*` fields FLOAT64, other text fields STRING). Add `year` (INT64, taken from the source table, since the charge tables have no year column) and derived totals (FLOAT64).                                    | All five charge tables share the same schema, and the source types are already numeric where needed (my profiling did not find unexpected NULLs). The year is needed so the five tables can be combined.                                                                                                    |
| Provider ID padding                      | `provider_id_std = LPAD(provider_id, 6, '0')`.                                                                                                                                                                                                                                  | The charge tables drop leading zeros while the lookup is always six characters. Adding this padding raised the join match rate from about 75% to 89–93% per year per my P1.                                                                                                                                 |
| DRG code and label                       | `drg_code = SUBSTR(drg_definition, 1, 3)` and `drg_label = TRIM(REGEXP_EXTRACT(drg_definition, r'^\d{3} - (.*)$'))`. The original `drg_definition` is kept in staging.                                                                                                          | The code is the reliable key and the label can change across years (My P1 found six codes whose label text changed, but never within the same year). Keeping the original string preserves the evidence for any row that fails the pattern rule in the rejected table.                                      |
| Missing or invalid values (reject rules) | Four independent flags, each non-NULL: missing key; DRG definition not matching `NNN - label`; missing discharges or charge fields; Medicare payments not greater than zero. A row failing any rule goes to `rejected_rows` and is excluded from the fact and the dimensions.   | These protect the ratio (by preventing a zero payment that would break it) as well as the key. All four rules ran and rejected 0 rows, in line with my P1 and P0 profiling. I kept the rules because they are cheap and guard against a future source change, but I did not add any other cleaning.         |
| Repeated rows                            | None removed. The five tables are combined with `UNION ALL`.                                                                                                                                                                                                                    | My P1 found 0 repeated (year, hospital, DRG) groups, and Check 1 confirms the fact table has 878,944 distinct combinations for 878,944 rows. A de-dupe step would have nothing to remove.                                                                                                                   |
| Hospital relationship, inferred members  | All lookup hospitals are loaded. A hospital billed in the charges but missing from the lookup gets a row built from the charges (name, city, state from its latest year, then by name, then by row hash); type and ownership are `Unknown`; `lookup_source` records the origin. | About 9% of hospital-years had no lookup match per P1. Without these rows the hospitals would drop out of state comparisons. The end result is 407 inferred hospitals, matching the P1 per-year counts exactly (Section 3).                                                                                 |
| DRG history (Type 2 versions)            | New version when a code's label differs from its current version; the previous version ends the year before; `last_year` is NULL for the current version. Years are loaded in order.                                                                                            | Needed so each year shows the label in effect and a code spanning label changes still groups by `drg_code` per P1. The end result is 598 versions for 592 codes, so each of the six changed codes changed once. I saw no overlapping versions and no fact row outside its version's year range (Section 3). |
| Surrogate keys                           | The `hospital_key` and `drg_id` are (deterministic) hashes (`FARM_FINGERPRINT`) of the business key.                                                                                                                                                                            | The same input gives the same keys on every run, which the P3 same-input rerun comparison will need. Both are unique with no duplicates (Section 3).                                                                                                                                                        |
| Additive totals                          | `total_covered_charges = total_discharges × average_covered_charges`; `total_medicare_payments = total_discharges × average_medicare_payments`. The source averages are kept.                                                                                                   | Averages can't be summed across hospitals of different sizes; the totals can, so the later ratio is SUM(charges) / SUM(payments). Because the source averages are rounded, a derived total can differ slightly from the true total. I did not yet measure this effect.                                      |

## Counts and reconciliation

| Step                                    | Count                                                     | Explanation                                                                                                                                                                                                                      |
|-----------------------------------------|-----------------------------------------------------------|----------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------|
| Raw charge rows                         | 878,944 (163,065 / 157,747 / 153,600 / 202,656 / 201,876) | Matches the source row counts from Section 1, and `union_charges_stg` also has 878,944.                                                                                                                                          |
| Rejected                                | 0 (charge rows and hospital rows)                         | No row failed any of the four charge rules or the hospital key rule.                                                                                                                                                             |
| Curated fact rows                       | 878,944 (same per year as Raw)                            | Raw = fact + rejected (878,944 = 878,944 + 0). No rows were lost or added.                                                                                                                                                       |
| Effect of hospital join on row count    | 0                                                         | The `hospital_dim` has one row per `provider_id_std`, including the inferred members, so every fact row matches exactly one hospital. The inner-joined count equals the fact count (878,944).                                    |
| Effect of DRG version join on row count | 0                                                         | Version ranges for a code never overlap and cover every year a code appears, so each row matches exactly one version. 0 fact rows fall outside their version's range, and the 878,944 distinct combinations equal the row count. |
| `hospital_dim` rows (lookup / charges)  | 5,743 (5,336 / 407)                                       | All 5,336 lookup hospitals plus 407 billed hospitals missing from the lookup. Of the 3,461 distinct billed hospitals, 3,054 are in the lookup; 2,282 lookup hospitals were never billed.                                         |
| `drg_dim` rows (versions)               | 598                                                       | 592 distinct codes plus the 6 expected additional versions for the codes whose label changed.                                                                                                                                    |

## Field trace

| Step                                                                             | Value                                                                                                                                                                                                                           |
|----------------------------------------------------------------------------------|---------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------|
| Source field                                                                     | `average_covered_charges` and `total_discharges` in `bigquery-public-data.cms_medicare.inpatient_charges_2011` through `_2015`                                                                                                  |
| Raw field                                                                        | The same names in `inpatient_charges_YYYY_snapshot`, which was copied unchanged.                                                                                                                                                |
| Curated expression or rule                                                       | `total_discharges * average_covered_charges AS total_covered_charges` ([03_curate.sql](../sql/03_curate.sql), `incoming_charges`), loaded into `inpatient_charges_fact.total_covered_charges`                                   |
| Observed value or count                                                          | 2011: Raw sum of discharges × average charges = 245,977,915,109; fact `SUM(total_covered_charges)` = 245,977,915,109 (difference 0). Same result for 2012 to 2015 (Section 3, Check 2).                                         |
| ~~Planned audience measure (planned, not yet built)~~ P2 plan (superseded below) | Serving view `inpatient_charges_totals_and_ratios`: `SUM(total_covered_charges) / SUM(total_medicare_payments)`, hospital against state, for a chosen DRG code and year(s). Will be built in P3.                                |
| Serving column (built in P3)                                                     | `ratio_vs_peers` in `inpatient_charges_totals_and_ratios` = `charge_to_payment_ratio` ÷ `peer_ratio`, where both are ratios of sums of `total_covered_charges` and `total_medicare_payments`. Checked against Raw in Section 6. |

# 3. Run and interpret two acceptance checks

Code: [04_acceptance.sql](../sql/04_acceptance.sql)

| Risk and affected result                                                                                                  | Check code                                                                                                                                     | Expected result and why                                                                                                                                                                                                                                                                                                                                                                                                       | Observed result                                                                                                                                                       | Interpretation or action                                                                                                                                                                                                                                                        |
|---------------------------------------------------------------------------------------------------------------------------|------------------------------------------------------------------------------------------------------------------------------------------------|-------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------|-----------------------------------------------------------------------------------------------------------------------------------------------------------------------|---------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------|
| Risk 1: Fact rows lost, duplicated or misjoined. This would distort every hospital and state total built on the fact.     | [04_acceptance.sql](../sql/04_acceptance.sql), Check 1: row accounting, grain and join count, DRG version fit, version overlap, key uniqueness | Source charge rows (same as Raw snapshot rows) = fact rows + rejected rows. Fact rows = distinct (`year`, `provider_id_std`, `drg_code`) after joining to both dimensions. 0 fact rows outside their DRG version's years, 0 overlapping versions, 0 duplicate `hospital_key` or `drg_id`. Each source row must map to exactly one fact row, one hospital, and one DRG version, so any other value means something went wrong. | 878,944 = 878,944 + 0. 878,944 fact rows and 878,944 distinct combinations. 0 rows outside their version, 0 overlaps, 0 duplicate keys, and 0 rejected hospital rows. | The grain stayed intact after the joins. No rows were lost or duplicated and no treatment was needed. The 0 rejects agree with my P1 profile.                                                                                                                                   |
| Risk 2 (revised from Serving): Totals that feed the ratio of sums do not mean what the audience measure assumes it would. | [04_acceptance.sql](../sql/04_acceptance.sql), Check 2: per-year reconciliation of Raw to fact                                                 | For each year, Raw sums of discharges, discharges × average charges, and discharges × average Medicare payments equal the fact sums, with difference 0. The fact holds the same products, so they should be equal. Float rounding is the only reason a tiny difference could appear.                                                                                                                                          | Differences were 0 for all five years (for example, 2011 charges 245,977,915,109 on both sides).                                                                      | The Curated totals match Raw, so the joins did not distort the measures the ratio uses. This shows that the rows carry the same totals, but not that the formula is necessarily right, and I have not checked the effect of the source's rounded averages. No treatment needed. |

## Changes to the P1 risks

- Risk 1 (fact rows lost or duplicated by the dimension joins):
  - I kept this as acceptance Check 1. However, I made it more specific than I had in my original P1 plan.
  - The join test became a comparison of the fact count with the distinct (`year`, `provider_id_std`, `drg_code`)
    count after joining both dimensions.
  - I added checks that every fact row falls inside its DRG version's year range, that DRG versions never overlap,
    and that `hospital_key` and `drg_id` are unique.
  - The P1 expectation of 0 rejects held.
- Risk 2 (hospital vs state comparison is wrong):
  - This is a Serving-level check and the Serving view is not built until P3, so I moved it there. 
  - For this section I replaced it with Check 2, a per-year reconciliation of Raw sums to the fact totals, which felt
    like a good idea since the ratio of sums depends on those totals being right.
  - It is a Curated-level precursor to the P1 check, and not a replacement for it.
- Risk 3 (missing hospital attributes due to backfilling):
  - I did not use it as one of the two checks and instead used it as the Advanced case.
  - The P1 check (inferred hospitals per year against the unmatched counts) matched exactly.
  - I added the inferred hospitals' share of fact rows and discharges, which I listed in P1 as an unmeasured limitation.

## Problems found and treatment
- My first run hit an error due to using FLOAT as a datatype, but BigQuery uses FLOAT64. I fixed the SQL.
- No check result was wrong, so no data treatment was needed.
- I have no unresolved issues in these checks, and the limitations are noted above in section 2 and the advanced case below.

## Additional case (Advanced)
- Case:
  - About 9% of hospital-years have no row in `hospital_general_info`. Rather than drop them, my `03_curate.sql`
    adds an inferred `hospital_dim` row for each (407 hospitals, `lookup_source = 'charges'`), with name, city, and state
    taken from the charge data and type and ownership set to `Unknown`.
- Check:
  - Found in [04_acceptance.sql](../sql/04_acceptance.sql) - Advanced Case
  - Shows the distinct fact hospitals with `lookup_source = 'charges'` per year and their share of fact rows and discharges.
- Expected:
  - For each year, the distinct fact hospitals with `lookup_source = 'charges'` equal the unmatched-hospital counts from my 
    P1 match query (370, 337, 299, 258, 212), since both count the hospitals billed that year that are absent from the lookup.
  - So any discrepancy would mean a hospital was mislabeled or lost in the dimension build.
- Result:

  | Year | Hospitals | Inferred hospitals (share) | Inferred fact rows (share) | Inferred discharges (share) |
  |------|-----------|----------------------------|----------------------------|-----------------------------|
  | 2011 | 3,337     | 370 (11.1%)                | 9,153 (5.6%)               | 283,906 (4.1%)              |
  | 2012 | 3,317     | 337 (10.2%)                | 7,508 (4.8%)               | 232,217 (3.5%)              |
  | 2013 | 3,289     | 299 (9.1%)                 | 6,227 (4.1%)               | 188,144 (2.9%)              |
  | 2014 | 3,276     | 258 (7.9%)                 | 5,600 (2.8%)               | 158,137 (2.2%)              |
  | 2015 | 3,231     | 212 (6.6%)                 | 4,755 (2.4%)               | 136,943 (1.8%)              |
  - The inferred hospital counts match the unmatched-hospital counts from my P1 match query exactly
    (370, 337, 299, 258, 212 = 1,476 total hospital-years), so the dimension covers every hospital that has charges.
- How it affects the Curated result:
  - Over the five years the inferred hospitals account for 33,243 of 878,944 fact rows (3.8%) and 999,347 of
    34,886,548 discharges (2.9%).
  - Without them, the inner join to the lookup would silently drop that amount from every state comparison.
  - The share is smaller than the 9% of hospital-years because these hospitals are smaller on average (in 2011, about
    770 discharges per inferred hospital against about 2,090 for all hospitals).
  - The share also falls each year, from 4.1% of discharges in 2011 to 1.8% in 2015.
  - This is consistent with my P1 hypothesis that older hospitals are more likely to be missing from the master list.
  - ~~I didn't compare the charge-to-payment ratios of inferred and lookup hospitals, so I can’t say whether excluding them would change rankings.~~
    - Measured in P3, Section 8 C5
- Chosen treatment:
  - I will keep the inferred rows.
  - The primary question (hospital against state) only needs name and state, which the charges provide.
  - The supporting question (type and ownership) can't use these hospitals, so views that filter on type or ownership
    will be labeled to say that some charge data is excluded.
  - The `lookup_source` column I added lets an analyst filter these out.

# 4. Make the run reproducible and record the next step

## Run order

Run in the listed order. Each step reads the objects created by the step before.

| Step                                                      | Code                                                              | Must already exist                                                                                                                  | Effect                                                                                                                                                                                                                                   | Result to save before the next step                                                                                                             |
|-----------------------------------------------------------|-------------------------------------------------------------------|-------------------------------------------------------------------------------------------------------------------------------------|------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------|-------------------------------------------------------------------------------------------------------------------------------------------------|
| 1. Create the dataset and Raw snapshots, then verify them | [02_ingest.sql](../sql/02_ingest.sql): sections 1 and 2 (2a–2f)   | Read access to `bigquery-public-data.cms_medicare`; project `seis732-508701`; location US                                           | Creates dataset `seis732_project` if it doesn't exist. Creates or replaces the six `_snapshot` tables with new `load_date` values.                                                                                                       | Verification results (2a–2f): source `last_modified` and row counts, and the `load_date` window.                                                |
| 2. Build staging and Curated                              | [03_curate.sql](../sql/03_curate.sql): run as one script          | The six Raw snapshot tables                                                                                                         | Replaces `union_charges_stg`, `hospital_stg`, `rejected_rows`, `hospital_dim`, `drg_dim`, and `inpatient_charges_fact`, then loads them in order. Everything overwrites, so a rerun gives the same result when using the same Raw input. | The row counts per object (staging, rejects, dimensions, fact).                                                                                 |
| 3. Run the acceptance checks                              | [04_acceptance.sql](../sql/04_acceptance.sql)                     | The Curated objects from step 2, the Raw snapshots, and read access to the public source (for Check 1)                              | These are read-only and change no objects.                                                                                                                                                                                               | The results of each check (recorded in Section 3)                                                                                               |
| 4. Create Serving                                         | [05_serving.sql](../sql/05_serving.sql): section 1                | The Curated objects from step 2.                                                                                                    | Creates or replaces the `inpatient_charges_totals_and_ratios` Serving view.                                                                                                                                                              | Build check results from [05_serving.sql](../sql/05_serving.sql): section 2                                                                     |
| 5. Run the Serving checks                                 | [06_serving_check.sql](../sql/06_serving_check.sql): sections 1-4 | The Serving view from step 4, `union_charges_stg` and `hospital_dim` (section 2), and `inpatient_charges_2011_snapshot` (section 3) | Read-only; changes no objects.                                                                                                                                                                                                           | Results of the C3 comparison (Section 8), the state mismatch count (Section 5), the number check (Section 6), and the C5 comparison (Section 8) |

- The `03_curate.sql` code is designed to run as a single script because it uses temporary tables and a loop over the years (2011 to 2015, in order).
- Before rerunning, copy the Curated tables if the earlier result is needed for comparison; `07_change_test.sql` section 1 does this.
- The `load_date` changes on every run and should be excluded from comparisons, and the surrogate keys are deterministic, so the same input produces the same keys.
- For the run instructions checked against the build I performed, I ran the steps in the order directed above:
    - First 02_ingest.sql on 2026-11-10
    - Then 03_curate.sql on 2026-11-17
    - Finally, 04_acceptance.sql on 2026-11-17
    - The table matches what I ran, and the counts in Sections 2 and 3 come from that final run.
- Here are the P3 runs, in the same order:
  - `05_serving.sql` (view and build checks) on 2026-12-01
  - `06_serving_check.sql` on 2026-12-01 and 2026-12-02
  - Same-input rerun of steps 1, 2, 4 on 2026-12-02 (6:54-7:08 PM CST), then the change test and restore (8:47 and 9:19 PM)
  - The counts in Sections 5-8 come from these runs.

### Test-only steps (not part of the normal run)

These were run once as part of P3 to show the pipeline is reproducible and to trace a change. The `03_curate_test.sql` file
replaces the same Curated tables as `03_curate.sql`, so it should only run inside this test sequence and end with the restore.

| Step                | Code                                                                                        | Must already exist                     | Effect                                                                                                                  | Result to save                                                |
|---------------------|---------------------------------------------------------------------------------------------|----------------------------------------|-------------------------------------------------------------------------------------------------------------------------|---------------------------------------------------------------|
| 1. Save baselines   | [07_change_test.sql](../sql/07_change_test.sql): section 1                                  | Curated and Serving from steps 2 and 4 | Creates `charges_fact_baseline`, `hospital_dim_baseline`, `drg_dim_baseline`, `serving_baseline`                        | None                                                          |
| 2. Same-input rerun | Steps 1, 2, 4 above, then `07_change_test.sql` sections 2-4                                 | Baselines from 1                      | Rebuilds Raw, Curated, Serving; compares with the baselines                                                             | Source check, new `load_date`, comparison counts (Section 7a) |
| 3. Change test      | `07_change_test.sql` section 5a-5g, [03_curate_test.sql](../sql/03_curate_test.sql), step 4 | Baselines from 1                      | Creates `inpatient_charges_2011_snapshot_test`, updates one value, rebuilds Curated from the copy and refreshes Serving | Before/after values and changed-row counts (Section 7b)       |
| 4. Restore          | `07_change_test.sql` section 5h, `03_curate_test.sql`, step 4                               | The changed test copy                  | Restores the value and rebuilds; Curated and Serving match the baselines again                                          | Restore comparison counts (Section 7b)                        |

## Main limitation of this P2 path
- Type and ownership are `Unknown` for the 407 inferred hospitals, so the supporting question can't use them.
- ~~I measured their share of volume, but I didn't compare their charge-to-payment ratios with those of the lookup
  hospitals, so I'm not certain whether excluding them would change any rankings.~~
  - Measured in P3, Section 8 C5
- The hospital attributes that exist also come from a lookup with an unknown as-of date, so they may not be accurate for
  the charges for any given year.

## Next P3 step
- ~~I will build the Serving view `inpatient_charges_totals_and_ratios` (a regular view, not materialized).~~
- ~~It will serve the hospital and state ratio of sums, never-billed hospitals removed, and cross-year views restricted
  to codes present in every selected year.~~
- ~~I'll test it for one state, one DRG code, and one year against an independent recalculation from Raw.~~
- ~~Then I'll complete the same-input rerun and changed-input demonstrations and the history verification for DRG 065.~~
- P2 plan, completed in Sections 5-7.
- The cross-year rule was replaced by single-year rows (Section 5), and the DRG 065 history check was not done because
  P3 did not require it.
- The DRG versions were already checked in P2 (Section 3).

## Model or explanation updates
- For DRG, I decided to change how `drg_dim` stores the label text without its code prefix, in a column named `drg_label`.
  - My original `model.png` shows `drg_definition`. The source `drg_definition` string is kept in staging.
  - The `drg_id` is a deterministic FARM_FINGERPRINT hash of `drg_code` and `first_year`.
- For Hospital, the `hospital_key` stays as P1 originally planned.
  - It is a deterministic FARM_FINGERPRINT hash of `provider_id_std`.
- The grain, the dimensions, and the key decisions are otherwise unchanged from P1. I didn't regenerate `model.png`.

# 5. Serving output

Code: [05_serving.sql](../sql/05_serving.sql)

## Who uses it and what it answers

- Who uses this (audience):
  - Serving will be used by employer benefits analysts, who need to compare the differing hospital charges
    for the same type of inpatient services and how those charges compared to what Medicare paid.
- Main question that Serving answers:
  - Within a given state, which hospitals have historically charged much more or less than others in that state for
    the same type of stay?
  - The Serving view answers this question by providing the `ratio_vs_peers` metric for every hospital, DRG code,
    and year with at least one peer. This metric allows us to see how any hospital compares to its peers within the
    same state. 
- Object: `inpatient_charges_totals_and_ratios`, a regular view
  - For Serving, I decided to use a regular view. My reasoning was that since my data is static, and the query
    performance is very reasonable (a few seconds), there was little value in creating a materialized view that
    would create an extra refresh step. The regular view will always immediately reflect Curated, so any data
    restatement would not require extra steps to make the new data visible.

## What one Serving row represents

- One row represents: one year * hospital * DRG code
  - i.e. One type of stay in one hospital in one year, compared to other hospitals in the same state 
- Serving has the same grain as `inpatient_charges_fact`, so the row count matches at 878,944.
- Never-billed hospitals do not appear, because the view starts from the fact.
- Grain choice: single-year rows
  - Analysts combine years by summing the hospital totals, not the ratios.
  - I considered one row per hospital * DRG with a set of columns for each year, but did not build it because it would
    create repeated columns, hard-code the five years, and force one label on DRG codes whose label changed.
  - Instead, I added `years_billed` and `years_above_peers` to give the same consistency signal on the single-year rows.

## Columns

The view returns 25 columns, in the order listed below. The state benchmark is computed over the same
`state`, `drg_code`, and `year`; the history columns over the same `provider_id_std` and `drg_code`.

| Group                      | Column                    | Meaning                                                                               | Curated field or rule definition                                                    |
|----------------------------|---------------------------|---------------------------------------------------------------------------------------|-------------------------------------------------------------------------------------|
| Identifiers and attributes | `year`                    | Data year (2011-2015)                                                                 | `inpatient_charges_fact.year`                                                       |
|                            | `provider_id_std`         | Six-character CMS hospital ID                                                         | `hospital_dim.provider_id_std` (via `hospital_key` lookup)                          |
|                            | `hospital_name`           | Hospital name                                                                         | `hospital_dim.hospital_name`                                                        |
|                            | `city`                    | Hospital city                                                                         | `hospital_dim.city`                                                                 |
|                            | `state`                   | Hospital state                                                                        | `hospital_dim.state`                                                                |
|                            | `hospital_type`           | Hospital type; `Unknown` for inferred hospitals                                       | `hospital_dim.hospital_type`                                                        |
|                            | `hospital_ownership`      | Hospital ownership; `Unknown` for inferred hospitals                                  | `hospital_dim.hospital_ownership`                                                   |
|                            | `lookup_source`           | Source used to load the hospital details, either `lookup` or `charges` (inferred)     | `hospital_dim.lookup_source`                                                        |
|                            | `drg_code`                | Type of stay (3-digit DRG code)                                                       | `drg_dim.drg_code` (via `drg_id` lookup)                                            |
|                            | `drg_label`               | DRG label in effect that year                                                         | `drg_dim.drg_label` (associated with DRG version)                                   |
| Hospital measures          | `total_discharges`        | Total number of stays                                                                 | `fact.total_discharges`                                                             |
|                            | `average_covered_charges` | Average billed per stay, in dollars                                                   | `fact.average_covered_charges`                                                      |
|                            | `total_covered_charges`   | Total billed                                                                          | `fact.total_covered_charges` (discharges * average)                                 |
|                            | `total_medicare_payments` | Total Medicare paid                                                                   | `fact.total_medicare_payments` (discharges * average)                               |
|                            | `charge_to_payment_ratio` | Dollars billed per dollar Medicare paid                                               | `SAFE_DIVIDE(total_covered_charges, total_medicare_payments)`                       |
| State benchmark            | `hospitals_in_state`      | Hospitals billing this DRG in this state and year                                     | `COUNT(*)` over the state window                                                    |
|                            | `state_covered_charges`   | State total billed (repeats on each row; don't SUM across rows)                       | `SUM(total_covered_charges)` over the state window                                  |
|                            | `state_medicare_payments` | State total paid (repeats on each row; don't SUM across rows)                         | `SUM(total_medicare_payments)` over the state window                                |
|                            | `hospital_payment_share`  | Hospital's share of state payments; how much it pulls the `state_ratio` toward itself | `SAFE_DIVIDE(total_medicare_payments, state_medicare_payments)`                     |
|                            | `state_ratio`             | Ratio of sums for all hospitals in the state, including this one                      | `SAFE_DIVIDE(state_covered_charges, state_medicare_payments)`                       |
|                            | `peer_ratio`              | Ratio of sums for the other hospitals only; NULL when there are none                  | `SAFE_DIVIDE(state charges − hospital charges, state payments − hospital payments)` |
| Comparisons                | `ratio_vs_state`          | Hospital ratio ÷ state ratio (some extra context)                                     | `SAFE_DIVIDE(charge_to_payment_ratio, state_ratio)`                                 |
|                            | `ratio_vs_peers`          | **Main comparison:** Hospital ratio ÷ peer ratio; 1.5 = 50% above the other hospitals | `SAFE_DIVIDE(charge_to_payment_ratio, peer_ratio)`                                  |
| History                    | `years_billed`            | Years (out of 5) this hospital billed this DRG                                        | `COUNT(*)` over `provider_id_std, drg_code`                                         |
|                            | `years_above_peers`       | Of those years, how many had `ratio_vs_peers > 1` (NULL or 1.0 counts as not above)   | `COUNTIF(ratio_vs_peers > 1)` over `provider_id_std, drg_code`                      |

## Rules built into the view

- Benchmark: `ratio_vs_peers` is the main comparison; `ratio_vs_state` is kept for context (evidence in Advanced C3 section).
- No peers found:
  - 7,783 rows (0.9%) have only one hospital for that year, state, and DRG.
  - For these cases the `peer_ratio` and `ratio_vs_peers` are set to `NULL`, since there is nothing to compare.
- `years_above_peers` counts years with `ratio_vs_peers > 1`; NULL and exactly 1.0 count as not above.
- State comes from `hospital_dim`. I compared that value against the state included on the charges tables for every
  valid row and found 0 mismatches: ([06_serving_check.sql](../sql/06_serving_check.sql): section 2).
- Usage note: The state totals repeat on every row, so don't SUM them across rows.
- Inferred hospitals are included; to filter those use the `lookup_source` field. For those inferred hospitals note that
  the type and ownership fields are set to `Unknown` since we don't have a source in those cases.
- I decided against creating a pre-calculated "much higher" flag, to leave that threshold to be the analyst's choice.

## Build checks

| Check                                                      | Expected     | Observed     | Conclusion                                                                      |
|------------------------------------------------------------|--------------|--------------|---------------------------------------------------------------------------------|
| Rows vs distinct grain                                     | 878,944 both | 878,944 both | Grain is intact and no rows lost.                                               |
| NULL `charge_to_payment_ratio`                             | 0            | 0            | Confirm that no payment <= 0 slipped through earlier check.                     |
| `hospitals_in_state = 1` vs NULL `peer_ratio`              | Same rows    | Same rows    | The `peer_ratio` is correctly `NULL` for all single hospital states (no peers). |
| Share / state / peer identity                              | 0 failures   | 0 failures   | The share, the state ratio, and the peer ratio all agree with each other.       |
| Shares sum to 1 per group                                  | 0 failures   | 0 failures   | Sum of all hospital shares correctly add to 1.0 (full and accurate coverage).   |
| `years_billed` range, `years_above_peers` ≤ `years_billed` | 0 both       | 0 both       | All `years_billed` and `years_above_peers` have rational values.                |
| NULL `state`                                               | 0            | 0            | State is populated for all rows.                                                |

- Date last run: `2026-12-01`
- The checks above confirm the view functions as intended. The independent checks against the upstream data are covered
  in the next section.

## Sample row

| year | provider_id_std | hospital_name                                     | city        | state | hospital_type        | hospital_ownership             | lookup_source | drg_code |  drg_label                  | total_discharges | average_covered_charges | total_covered_charges | total_medicare_payments | charge_to_payment_ratio | hospitals_in_state | state_covered_charges | state_medicare_payments | hospital_payment_share | state_ratio        | peer_ratio         | ratio_vs_state      | ratio_vs_peers     | years_billed | years_above_peers |
|------|-----------------|---------------------------------------------------|-------------|-------|----------------------|--------------------------------|---------------|----------|----------------------------|------------------|-------------------------|-----------------------|-------------------------|-------------------------|--------------------|-----------------------|-------------------------|------------------------|--------------------|--------------------|---------------------|--------------------|--------------|-------------------|
| 2011 | 240080          | UNIVERSITY OF MINNESOTA  MEDICAL CENTER, FAIRVIEW | MINNEAPOLIS | MN    | Acute Care Hospitals | Voluntary non-profit - Private | lookup        | 292      | HEART FAILURE & SHOCK W CC | 57               | 26583.0                 | 1515231.0             | 513855.0                | 2.9487520798668885      | 47                 | 55781391.0            | 18077784.0              | 0.028424667536684805   | 3.0856321217246538 | 3.0896367208043256 | 0.95563954598020617 | 0.9544009041617163 | 5            | 4                 |

# 6. Check one number

Code: [06_serving_check.sql](../sql/06_serving_check.sql), section 3

## The number and why it matters

- Number: `ratio_vs_peers` for University of Minnesota Medical Center (240080), DRG 292 (Heart failure & shock w CC), MN, 2011.
- Why it matters:
  - This is the main comparison column used by the analyst to answer the primary question. 
  - Since it depends on both the hospital's own totals and the sums for the other hospitals in the state, it
    demonstrates the whole benchmark.

## Independent calculation

- The check query uses only the Raw `inpatient_charges_2011_snapshot`, and does not rely on Curated or Serving.
- It applies the same transformation logic used to build Curated: padding (`LPAD`), the DRG split (`SUBSTR`), the
  totals (discharges * averages), and groups by the charge row's own `provider_state` (Valid as I demonstrated in Section
  5 -> 0 mismatches with hospital_dim's state).
- As another independent check, to get the peers I summed the other 46 hospitals' rows directly, rather than copying
  the view's method of using the state total minus the specific hospital.

| Value | Expected (Raw) | Observed (Serving) | Difference |
|---|---|---|---|
| Hospitals in state | 47 | 47 | 0 |
| `peer_ratio` (direct sum of other hospitals) | 3.0896367208043256 | 3.0896367208043256 | 0 |
| `peer_ratio` (state minus hospital) | 3.0896367208043256 | 3.0896367208043256 | 0 |
| `ratio_vs_peers` | 0.9544009041617163 | 0.9544009041617163 | 0 |

- Date run: `2026-12-02`

## What the comparison checks

- Checks:
  - The Raw → Curated → Serving path for this number. This includes the padding, DRG split, totals, joins, state
    grouping, and that the view's subtraction shortcut is the same as directly calculating other hospitals in the state.
- Does not check:
  - Whether charge-to-payment is the correct measure to use.
  - The effect of the source's rounded averages (P2 limitation).
  - Other State/DRG/Year values (the Section 5 build checks in 05_serving.sql cover all rows for internal consistency).
- Result:
  - No differences, so no corrections needed.

## Explanation extended to Serving

- `ratio_vs_peers` divides a hospital's Curated charge-to-payment ratio by the ratio of sums of all other Curated rows
  with the same state, DRG code and year.
- `ratio_vs_peers` (Serving) = `charge_to_payment_ratio` ÷ `peer_ratio`
  - `charge_to_payment_ratio` = `fact.total_covered_charges` ÷ `fact.total_medicare_payments`
  - `peer_ratio` = (state `SUM(total_covered_charges)` − hospital's) ÷ (state `SUM(total_medicare_payments)` − hospital's),
    over the same `state` (from `hospital_dim`), `drg_code` (from `drg_dim`), and `year`
  - `fact.total_covered_charges` = Raw `total_discharges` * `average_covered_charges` (traced from source in the Section 2 field trace)

# 7. Rerun and change test

Code: [07_change_test.sql](../sql/07_change_test.sql), [03_curate_test.sql](../sql/03_curate_test.sql)

## 7a. Same-input rerun

- Baseline: copies of `inpatient_charges_fact`, `hospital_dim`, `drg_dim`, and the Serving view saved before the
  rerun (`07_change_test.sql` section 1).
- Same input confirmed (`07_change_test.sql` section 2): source `last_modified` and row counts unchanged from Section 1.
- Steps rerun (`07_change_test.sql` section 3), in run order:

| Step                       | Run time (CST)        |
|----------------------------|-----------------------|
| `02_ingest.sql`            | 2026-12-02 6:54:05 PM |
| `03_curate.sql`            | 2026-12-02 7:00:40 PM |
| `05_serving.sql` section 1 | 2026-12-02 7:08:35 PM |

- Proof the rerun happened: new `load_date` 2026-12-03 00:54:06-00:54:19 UTC; Raw row counts unchanged.

| Object                   | Current not in baseline | Baseline not in current | Rows              |
|--------------------------|-------------------------|-------------------------|-------------------|
| `inpatient_charges_fact` | 0                       | 0                       | -                 |
| `hospital_dim`           | 0                       | 0                       | -                 |
| `drg_dim`                | 0                       | 0                       | -                 |
| Serving view             | 0                       | 0                       | 878,944 / 878,944 |

- Excluded from the comparison:
  - Nothing for Curated or Serving, since neither carries `load_date`.
- Conclusion:
  - Running with the same input reproduced Curated and Serving exactly.
  - The exact matching fact and dimension tables also show the `FARM_FINGERPRINT` keys are deterministic, as claimed in P2.

## 7b. Change one number and trace it

- Test input: `inpatient_charges_2011_snapshot_test`, a copy of the 2011 Raw snapshot (163,065 rows).
- Pointing the pipeline at it: `03_curate_test.sql` is identical to `03_curate.sql` except one `FROM` line (line 60 in `03_curate.sql`).
  - I created a copy instead of editing `03_curate.sql` to ensure the production script never accidentally uses the test data.
- Number changed: `average_covered_charges` for 240080 / DRG 292 / 2011, 26,583 → 36,583 (one row, `UPDATE` modified 1 row).
  - I used this row as it was the example used in the Section 6 number check, so the trace connects to that.
- Steps rerun: `03_curate_test.sql`, `05_serving.sql` section 1 (Ran at 8:47 PM).
- Predicted before running (`07_change_test.sql` section 5d), observed after:

| Layer         | Field                                         | Before      | Predicted | Observed      |
|---------------|-----------------------------------------------|-------------|-----------|---------------|
| Raw test copy | `average_covered_charges`                     | 26,583      | 36,583    | 36,583        |
| Curated fact  | `total_covered_charges`                       | 1,515,231   | 2,085,231 | 2,085,231     |
| Curated fact  | `total_discharges`, `total_medicare_payments` | 57, 513,855 | unchanged | unchanged     |
| Curated dims  | all rows                                      | -           | unchanged | 0 differences |
| Serving       | `charge_to_payment_ratio`                     | 2.9488      | 4.0580    | 4.0580        |
| Serving       | `peer_ratio`                                  | 3.0896      | unchanged | 3.0896        |
| Serving       | `ratio_vs_peers`                              | 0.9544      | 1.3134    | 1.3134        |
| Serving       | `state_ratio`                                 | 3.0856      | 3.1172    | 3.1172        |
| Serving       | `years_above_peers`                           | 4           | 5         | 5             |

- The chain of effect: 1 changed fact row became 51 changed Serving rows:
  - 1 row: 240080 / 292 / 2011 itself
  - 46 rows: the other MN / 292 / 2011 hospitals, whose peers include 240080
  - 4 rows: 240080 / 292 in 2012-2015, because `years_above_peers` repeats on every row of that hospital * DRG
  - As none of the other 46 hospitals had their `ratio_vs_peers` cross 1.0, their `years_above_peers` didn't change
    and none of their other-year rows changed.
  - Thus total Serving rows changed = 51, the minimum predicted.
- Restore: `UPDATE` back to 26,583 (1 row), reran `03_curate_test.sql` and `05_serving.sql` section 1  (Ran at 9:19 PM).

| Object                                         | Current not in baseline | Baseline not in current |
|------------------------------------------------|-------------------------|-------------------------|
| `inpatient_charges_fact`                       | 0                       | 0                       |
| `hospital_dim`                                 | 0                       | 0                       |
| `drg_dim`                                      | 0                       | 0                       |
| Serving view (878,944 rows both)               | 0                       | 0                       |
| Test copy vs `inpatient_charges_2011_snapshot` | 0                       | 0                       |

- Final state:
  - Curated was rebuilt by `03_curate_test.sql` from the copy that I proved was identical to the snapshot, so it now
    is the same as the baseline.
  - The next normal pipeline run will read the snapshot directly.
  - The `_test` table was kept, in case I needed to revisit it for evidence or questions.

# 8. Advanced investigations

## C3: Benchmark including vs excluding the hospital itself

- Alternative:
  - I compared to all hospitals in the state (`ratio_vs_state`) vs the other hospitals only (`ratio_vs_peers`).
- Check: [06_serving_check.sql](../sql/06_serving_check.sql), section 1
- Expected:
  - The state_ratio = s * hospital_ratio + (1 − s) * peer_ratio.
  - So including the hospital should never reverse direction of the ratio, but instead only pull it toward 1.0, or more
    as the payment share of that hospital grows.
- Result (871,161 rows with peers):

| Payment share | Rows    | Differ > 10%   | Lost from a 1.5x "much" list |
|---------------|---------|----------------|------------------------------|
| < 10%         | 785,886 | 628 (0.1%)     | 7,835 (1.0%)                 |
| 10-50%        | 79,297  | 11,314 (14.3%) | 6,911 (8.7%)                 |
| ≥ 50%         | 5,978   | 3,917 (65.5%)  | 1,586 (26.5%)                |

| Hospitals in state | Rows    | Differ > 10%  | Lost from a 1.5x "much" list |
|--------------------|---------|---------------|------------------------------|
| 2                  | 8,564   | 5,014 (58.5%) | 2,155 (25.2%)                |
| 3-5                | 28,421  | 6,981 (24.6%) | 3,291 (11.6%)                |
| 6-20               | 149,859 | 3,570 (2.4%)  | 5,423 (3.6%)                 |
| > 20               | 684,317 | 294 (0.04%)   | 5,463 (0.8%)                 |

  - 0 sign flips in every bucket. Totals agree across both groupings (15,859 differ > 10%; 16,332 lost).
  - In the low-share/large-state groups the "lost" count is mostly from the borderline rows near the threshold.
- Decision and why it preserves meaning:
  - The `ratio_vs_peers` is the main comparison.
  - There was a small effect overall (~2% of rows) but concentrated in dominant hospitals and small states, where
    including the hospital masks how far it differs.
  - It also matches up with the main question specifying the comparison against "others in the same state".
  - The `ratio_vs_state` is kept as additional context that was cheap to include.
- Limit:
  - In my demonstration above the 1.5x is only an example of "much", but I would expect analysts choose their own
    thresholds of interest.
- Also considered:
  - As I stated above earlier, I had considered one row per hospital * DRG with a set of columns for each year, but did
    not build it because it would create repeated columns, hard-code the five years, and force one label on DRG codes
    whose label changed.

## C4: Recovery after the test update

- Risk:
  - I believe that a change for testing could leave my production Curated/Serving tables altered in a non-obvious way,
    which would cause later reruns to create results that do not match the original source data.
- Check:
  - To mitigate this, I added checks to verify against the source copies I had made before testing.
  - `07_change_test.sql` section 5h, which compares the whole of Curated, Serving, and the input copy with the
    baseline copies, and not just the changed row.
- Result:
  - 0 / 0 on all five comparisons; 878,944 Serving rows both sides
- Treatment and limits:
  - I made my test input isolated by a table copy and separate run scripts, so that `03_curate.sql` never pointed at test data.
  - Since the baseline copies are only as good as the moment they were taken, I ensured to do that right before the rerun.

## C5: Effect of the inferred hospitals on comparisons

- The uncertainty:
  - The 407 inferred hospitals (`lookup_source = 'charges'`) have type and ownership `Unknown`, and my P2 left it
    unmeasured whether they behave differently or whether excluding them would change any rankings.
- Check:
  - [06_serving_check.sql](../sql/06_serving_check.sql), section 4 (4a compares the two groups and 4b recomputes the
    lookup hospitals' benchmark using only lookup peers)
- Expected:
  - If inferred hospitals behave like typical hospitals, their median `ratio_vs_peers` is close to the lookup median,
    and excluding them changes few lookup comparisons.
- Result:

|                         | Inferred | Lookup  |
|-------------------------|----------|---------|
| Rows with peers         | 33,201   | 837,960 |
| Median `ratio_vs_peers` | 0.973    | 0.951   |
| Above peers             | 46.3%    | 44.0%   |
| ≥ 1.5x peers            | 14.4%    | 9.9%    |
| ≤ 0.67x peers           | 21.4%    | 16.5%   |

| If inferred hospitals were excluded (837,960 lookup rows with peers) | Rows    | Share  |
|----------------------------------------------------------------------|---------|--------|
| Have at least one inferred peer                                      | 550,829 | 65.7%  |
| Flip above/below peers                                               | 4,564   | 0.54%  |
| Change by more than 10%                                              | 1,181   | 0.14%  |
| Enter or leave the 1.5x list                                         | 2,077   | 0.25%  |
| Enter or leave the 0.67x list                                        | 2,803   | 0.33%  |
| Lose all peers                                                       | 49      | 0.006% |

  - Totals reconcile with C3 (871,161 rows with peers).
  - Most flips are borderline rows near 1.0 (more flips than >10% changes).
- Recommended treatment:
  - Keep the inferred hospitals. They are not biased in one direction, and excluding them changes < 1% of lookup
    comparisons while dropping 33,201 inferred-hospital comparisons from the product.
  - They appear more often at both extremes, so analysts reviewing any "much higher/lower" lists should check the
    `lookup_source`, as this column lets them filter these hospitals out.
- Limits:
  - Does not show the inferred hospitals' names/states are correct beyond the 0 state mismatches (Section 5).
  - The wider spread may come from their smaller volumes (P2: ~770 vs ~2,090 discharges per hospital in 2011). This was
    not tested.
  - The median uses `APPROX_QUANTILES`, so it is approximate.

# AI and tool assistance
- I used AI throughout P2 and treated its output as leads to check, not evidence. I remain responsible for the code,
  the decisions, and the claims I have made.
- What I used it for:
  - Outlining the P2 tasks (and drafting this AI usage note).
  - Reviewing my SQL code before I ran it.
  - Suggesting `FARM_FINGERPRINT` for deterministic surrogate keys.
  - Helping with the MERGE pattern for the Type 2 DRG dimension and the version overlap check.
  - Reviewing my wording.
- What was my own work:
  - Running every query.
  - Choosing the checks and the Advanced case.
  - Deciding to load the DRG versions year by year.
  - Verifying the numbers.
- How I verified:
  - I ran all SQL in BigQuery.
  - I compared counts with my P1 profile and with the source, recalculated the totals independently from Raw, matched
    the inferred hospital counts to my P1 numbers, and confirmed the billed and never-billed hospital split with its own query.
- Where AI output needed correcting or I did not follow it:
  - Its review caught errors in my drafts before I ran them: the fact `MERGE` pointed at the wrong table, the hospital
    selection took the lowest-ranked candidate, the lookup columns were misnamed, the fact build did not exclude rejected
    rows, and `load_date` was typed `DATETIME` against a `TIMESTAMP` source.
  - I fixed each. A separate `FLOAT` type error (GoogleSQL requires `FLOAT64`) failed my first run.
  - It suggested a one-shot load of the DRG dimension. I chose year-by-year merges so a new year can be added later.
  - It first recommended dropping the hospital surrogate key, then recommended keeping it. I kept it, to match my P1
    model.
  - It suggested a numeric tolerance for the totals comparison. I used exact equality, and the observed differences were 0.
  - It suggested a shorter positive key range for the hashed keys. I kept the full hash since it was much simpler to
    implement, and the cosmetic change wasn’t needed.

## P3 Addendum

- For P3 I used AI the same manner as I did in P2:
  - Design discussion (benchmark choice, grain, help shaping queries to accomplish what I wanted)
    - Particularly the queries for C5 Advanced where it helped me formulate the comparison metrics, especially the
      `APPROX_QUANTILES` function and adjacent math calculations.
  - SQL review to check my logic for errors.
  - Advice with outline structure and wording review.
- All queries were run and verified by me.
