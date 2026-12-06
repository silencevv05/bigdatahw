#!/usr/bin/env bash
set -euo pipefail

cd "$(dirname "$0")"

src=/srv/gpfdist/taxi_small.csv
csv=/srv/gpfdist/team39/taxi_small_hw6.csv

psql_cmd=(psql -X -U team39 -d idp -v ON_ERROR_STOP=1)

existing=$("${psql_cmd[@]}" -Atc "
SELECT COUNT(*)
FROM pg_catalog.pg_class c
JOIN pg_catalog.pg_namespace n ON n.oid = c.relnamespace
WHERE n.nspname = 'team39'
AND c.relname IN ('team39_ext', 'team39_taxi', 'team39_daily');
")

if [[ "$existing" != 0 ]]; then
    echo "Target tables already exist."
    exit 1
fi

[[ ! -e "$csv" ]]

cp -- "$src" "$csv"
cmp "$src" "$csv"

wc -l "$csv"
stat -c '%s bytes' "$csv"

"${psql_cmd[@]}" --single-transaction -f load.sql

rm -- "$csv"

test ! -e "$csv"
test -f "$src"

echo "CSV cleanup OK"