\set ON_ERROR_STOP on
\pset pager off
\echo === Connection ===
SELECT current_user, current_database();
SELECT 1 / CASE WHEN current_user = 'team39' AND current_database() = 'idp' THEN 1 ELSE 0 END AS identity_ok;

\echo External table
CREATE EXTERNAL TABLE team39.team39_ext (
    pickup_day DATE,
    pickup_zone_id INTEGER,
    passenger_count NUMERIC,
    trip_distance NUMERIC,
    amount_cents BIGINT,
    vendor_id INTEGER,
    pickup_at TIMESTAMP,
    dropoff_at TIMESTAMP
)
LOCATION ('gpfdist://team-05-en:8081/team39/taxi_small_hw6.csv')
FORMAT 'CSV' (HEADER DELIMITER ',')
ENCODING 'UTF8';

SELECT COUNT(*) AS external_rows,
       1 / CASE WHEN COUNT(*) = 100000 THEN 1 ELSE 0 END AS count_ok
FROM team39.team39_ext;
SELECT * FROM team39.team39_ext LIMIT 5;

\echo Distributed table and load
CREATE TABLE team39.team39_taxi (
    pickup_day DATE,
    pickup_zone_id INTEGER,
    passenger_count NUMERIC,
    trip_distance NUMERIC,
    amount_cents BIGINT,
    vendor_id INTEGER,
    pickup_at TIMESTAMP,
    dropoff_at TIMESTAMP
)
DISTRIBUTED BY (pickup_at);

INSERT INTO team39.team39_taxi
SELECT * FROM team39.team39_ext;

SELECT COUNT(*) AS internal_rows,
       1 / CASE WHEN COUNT(*) = 100000 THEN 1 ELSE 0 END AS count_ok
FROM team39.team39_taxi;

\echo Distribution
SELECT gp_segment_id, COUNT(*) AS row_count
FROM team39.team39_taxi
GROUP BY gp_segment_id ORDER BY gp_segment_id;

WITH per_segment AS (
    SELECT gp_segment_id, COUNT(*) AS row_count
    FROM team39.team39_taxi GROUP BY gp_segment_id
)
SELECT COUNT(*) AS segments, MIN(row_count) AS min_rows, MAX(row_count) AS max_rows,
       ROUND(MAX(row_count)::NUMERIC / NULLIF(MIN(row_count), 0), 4) AS skew_ratio,
       1 / CASE WHEN COUNT(*) = 2 AND MIN(gp_segment_id) = 0
                     AND MAX(gp_segment_id) = 1
                     AND MAX(row_count)::NUMERIC <= 2 * MIN(row_count)
                THEN 1 ELSE 0 END AS distribution_ok
FROM per_segment;

\echo Analytics: boroughs
SELECT z.borough, COUNT(*) AS trips,
       ROUND(SUM(t.amount_cents) / 100.0, 2) AS revenue_usd,
       ROUND(AVG(t.trip_distance), 2) AS avg_distance,
       ROUND(AVG(t.amount_cents) / 100.0, 2) AS avg_trip_cost_usd
FROM team39.team39_taxi AS t
JOIN public.taxi_zones AS z ON t.pickup_zone_id = z.location_id
GROUP BY z.borough
ORDER BY revenue_usd DESC;

\echo Analytics: hours
SELECT EXTRACT(HOUR FROM pickup_at)::INTEGER AS pickup_hour,
       COUNT(*) AS trips,
       ROUND(SUM(amount_cents) / 100.0, 2) AS revenue_usd,
       ROUND(AVG(amount_cents) / 100.0, 2) AS avg_trip_cost_usd
FROM team39.team39_taxi GROUP BY 1 ORDER BY trips DESC;

\echo Daily aggregate
CREATE TABLE team39.team39_daily AS
SELECT pickup_day, COUNT(*) AS trips,
       ROUND(SUM(amount_cents) / 100.0, 2) AS revenue_usd,
       ROUND(AVG(trip_distance), 2) AS avg_distance
FROM team39.team39_taxi
GROUP BY pickup_day
DISTRIBUTED BY (pickup_day);

SELECT * FROM team39.team39_daily ORDER BY pickup_day;
SELECT COUNT(*) AS number_of_days,
       MIN(pickup_day) AS first_day,
       MAX(pickup_day) AS last_day,
       SUM(trips) AS total_trips,
       SUM(revenue_usd) AS total_revenue_usd,
       1 / CASE WHEN SUM(trips) = 100000 THEN 1 ELSE 0 END AS count_ok
FROM team39.team39_daily;

\echo table cleanup 
ANALYZE team39.team39_taxi;
ANALYZE team39.team39_daily;
DROP EXTERNAL TABLE team39.team39_ext;

\echo Data quality
SELECT COUNT(*) AS outside_january_2024
FROM team39.team39_taxi
WHERE pickup_day < DATE '2024-01-01' OR pickup_day >= DATE '2024-02-01';

\echo Disk size
SELECT sotaidtablename AS table_name,
       sotaidtablesize + sotaididxsize AS size_bytes,
       pg_size_pretty(sotaidtablesize + sotaididxsize) AS total_size
FROM gp_toolkit.gp_size_of_table_and_indexes_disk
WHERE sotaidschemaname = 'team39'
  AND sotaidtablename IN ('team39_taxi', 'team39_daily')
ORDER BY table_name;

SELECT SUM(sotaidtablesize + sotaididxsize) AS total_bytes,
       1 / CASE WHEN COUNT(*) = 2 AND SUM(sotaidtablesize + sotaididxsize) <= 1073741824
                THEN 1 ELSE 0 END AS size_ok
FROM gp_toolkit.gp_size_of_table_and_indexes_disk
WHERE sotaidschemaname = 'team39'
  AND sotaidtablename IN ('team39_taxi', 'team39_daily');

\echo Final database objects
\dt team39.*
\det team39.*
SELECT 1 / CASE WHEN to_regclass('team39.team39_ext') IS NULL THEN 1 ELSE 0 END AS external_cleanup_ok;

SELECT COUNT(*) AS remaining_rows,
       1 / CASE WHEN COUNT(*) = 100000 THEN 1 ELSE 0 END AS count_ok
FROM team39.team39_taxi;
