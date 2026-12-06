# ДЗ №6 team39


| Файл | Назначение |
|---|---|
| `run.sh` | Подготовка CSV, запуск SQL и уборка |
| `load.sql` | Создание таблиц, загрузка, аналитические запросы и проверки |

```bash
bash run.sh
```

## 1 Подключение

С локального компьютера
```bash
ssh -o IdentitiesOnly=yes -i ~/.ssh/data_platform_hw6 team39@171.22.73.82
```

На сервере:
```bash
psql
```

Проверка подключения:
```sql
SELECT current_user, current_database();
```

Результат:
| current_user | current_database |
|---|---|
| team39 | idp |

Схема `team39` и справочник `public.taxi_zones` доступны

## 2 Подготовка данных

Исходный файл `/srv/gpfdist/taxi_small.csv` скопирован в `/srv/gpfdist/team39/taxi_small_hw6.csv`. 
Проверены размер, количество строк и идентичность копии (`cmp`).
gpfdist работает на порту 8081, корневой каталог `/srv/gpfdist`.
Создана внешняя таблица `team39.team39_ext` с адресом:

```text
gpfdist://team-05-en:8081/team39/taxi_small_hw6.csv
```

Формат данных CSV с заголовком и кодировкой UTF-8.
Данные перенесены во внутреннюю таблицу `team39.team39_taxi` 

### Ключ распределения

```sql
DISTRIBUTED BY (pickup_at)
```
В качестве ключа распределения выбрано время начала поездки `pickup_at` из-за ожидаемой высокой кардинальности по сравнению с `vendor_id`, `passenger_count` и `pickup_day`. Хеш-распределение по этому полю уменьшает риск неравномерного размещения строк между сегментами.

## 3 Проверочка

| Проверка | Результат |
|---|---:|
| Строк в CSV с заголовком | 100 001 |
| Записей в CSV | 100 000 |
| Строк во внешней таблице | 100 000 |
| Строк во внутренней таблице | 100 000 |

Проверка распределения:

```sql
SELECT gp_segment_id, COUNT(*) AS row_count
FROM team39.team39_taxi
GROUP BY gp_segment_id
ORDER BY gp_segment_id;
```

Результат:

| Сегмент | Строки | Доля |
|---:|---:|---:|
| 0 | 50 357 | 50,357% |
| 1 | 49 643 | 49,643% |

Коэффициент перекоса: 50 357 / 49 643 = 1,0144. Оба сегмента присутствуют, перекос не превышает допустимого значения 2.

## 4 Запросы

Запрос 1. Поездки по районам
```sql
SELECT
    z.borough,
    COUNT(*) AS trips,
    ROUND(SUM(t.amount_cents) / 100.0, 2) AS revenue_usd,
    ROUND(AVG(t.trip_distance), 2) AS avg_distance,
    ROUND(AVG(t.amount_cents) / 100.0, 2) AS avg_trip_cost_usd
FROM team39.team39_taxi AS t
JOIN public.taxi_zones AS z
    ON t.pickup_zone_id = z.location_id
GROUP BY z.borough
ORDER BY revenue_usd DESC;
```

Результат:

| borough | trips | revenue_usd | avg_distance | avg_trip_cost_usd |
|---|---:|---:|---:|---:|
| Manhattan | 84717 | 1997917.31 | 2.80 | 23.58 |
| Queens | 13464 | 935125.50 | 12.88 | 69.45 |
| Brooklyn | 1087 | 35329.08 | 5.95 | 32.50 |
| Unknown | 390 | 13281.46 | 3.90 | 34.06 |
| | 118 | 11371.74 | 1.60 | 96.37 |
| Bronx | 191 | 8201.23 | 7.10 | 42.94 |
| EWR | 29 | 2803.86 | 0.59 | 96.68 |
| Staten Island | 4 | 350.24 | 4.55 | 87.56 |

### Запрос 2. Поездки по часам суток

```sql
SELECT
    EXTRACT(HOUR FROM pickup_at)::INTEGER AS pickup_hour,
    COUNT(*) AS trips,
    ROUND(SUM(amount_cents) / 100.0, 2) AS revenue_usd,
    ROUND(AVG(amount_cents) / 100.0, 2) AS avg_trip_cost_usd
FROM team39.team39_taxi
GROUP BY 1
ORDER BY trips DESC;
```

Результат:

| pickup_hour | trips | revenue_usd | avg_trip_cost_usd |
|---:|---:|---:|---:|
| 12 | 7708 | 216602.92 | 28.10 |
| 11 | 7006 | 191713.68 | 27.36 |
| 0 | 6461 | 183096.58 | 28.34 |
| 13 | 6327 | 181359.49 | 28.66 |
| 1 | 6160 | 164619.64 | 26.72 |
| 10 | 6103 | 177706.11 | 29.12 |
| 2 | 5724 | 151186.67 | 26.41 |
| 9 | 5158 | 152539.21 | 29.57 |
| 8 | 4422 | 135254.29 | 30.59 |
| 3 | 4162 | 110833.64 | 26.63 |
| 16 | 4149 | 135526.82 | 32.66 |
| 15 | 3970 | 125852.29 | 31.70 |
| 14 | 3827 | 118056.82 | 30.85 |
| 17 | 3663 | 113704.87 | 31.04 |
| 7 | 3609 | 121684.48 | 33.72 |
| 18 | 3481 | 108007.52 | 31.03 |
| 19 | 3180 | 102771.84 | 32.32 |
| 20 | 2742 | 90195.38 | 32.89 |
| 4 | 2374 | 66176.15 | 27.88 |
| 21 | 2315 | 76370.47 | 32.99 |
| 6 | 2220 | 80819.82 | 36.41 |
| 22 | 2105 | 80945.42 | 38.45 |
| 5 | 1666 | 58387.85 | 35.05 |
| 23 | 1468 | 60968.46 | 41.53 |

## 5 Ежедневная витрина

```sql
CREATE TABLE team39.team39_daily AS
SELECT
    pickup_day,
    COUNT(*) AS trips,
    ROUND(SUM(amount_cents) / 100.0, 2) AS revenue_usd,
    ROUND(AVG(trip_distance), 2) AS avg_distance
FROM team39.team39_taxi
GROUP BY pickup_day
DISTRIBUTED BY (pickup_day);
```

Проверка:

```sql
SELECT *
FROM team39.team39_daily
ORDER BY pickup_day;
```

Результат:

| pickup_day | trips | revenue_usd | avg_distance |
|---|---:|---:|---:|
| 2002-12-31 | 2 | 0.00 | 0.63 |
| 2009-01-01 | 1 | 9.40 | 0.46 |
| 2023-12-31 | 10 | 224.62 | 2.60 |
| 2024-01-01 | 70495 | 2142721.65 | 4.23 |
| 2024-01-02 | 29491 | 861406.75 | 4.15 |
| 2024-01-03 | 1 | 18.00 | 1.41 |

Проверка агрегированных данных:

| number_of_days | total_trips | total_revenue_usd |
|---:|---:|---:|
| 6 | 100000 | 3004380.42 |


## 6 Размер данных, статистика и уборка

Размер таблиц и индексов измерен через `gp_toolkit.gp_size_of_table_and_indexes_disk`.

| Объект | Размер, байт | Размер, МиБ |
|---|---:|---:|
| Исходный CSV | 7063247 | 6.74 |
| team39_taxi | 8552448 | 8.16 |
| team39_daily | 163840 | 0.16 |
| Всего в БД | 8716288 | 8.31 |


Статистика:

```sql
ANALYZE team39.team39_taxi;
ANALYZE team39.team39_daily;
```

Удаление внешней таблицы:

```sql
DROP EXTERNAL TABLE team39.team39_ext;
```

Удаление временного CSV:

```bash
rm /srv/gpfdist/team39/taxi_small_hw6.csv
```

Результаты итоговой проверки:
| Проверка | Результат |
|---|---|
| ANALYZE | Выполнен |
| Внешняя таблица | Удалена |
| Временный CSV | Удалён |
| Общий исходный CSV | Сохранён |
| Внутренние таблицы | team39_taxi, team39_daily |
| Количество строк после уборки | 100000 |
