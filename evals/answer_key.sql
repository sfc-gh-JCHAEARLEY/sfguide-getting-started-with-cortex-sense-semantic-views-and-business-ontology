-- Copyright 2026 Snowflake Inc.
-- SPDX-License-Identifier: Apache-2.0
--
-- Licensed under the Apache License, Version 2.0 (the "License");
-- you may not use this file except in compliance with the License.
-- You may obtain a copy of the License at
--
--     http://www.apache.org/licenses/LICENSE-2.0
--
-- Unless required by applicable law or agreed to in writing, software
-- distributed under the License is distributed on an "AS IS" BASIS,
-- WITHOUT WARRANTIES OR CONDITIONS OF ANY KIND, either express or implied.
-- See the License for the specific language governing permissions and
-- limitations under the License.

-- =============================================================================
-- Answer key for evals/questions.yaml. Each row computes one expected answer
-- from the data, so you can compare it with what an agent says.
-- =============================================================================
USE ROLE SENSE_ONTOLOGY_ROLE;
USE WAREHOUSE SENSE_ONTOLOGY_WH;
USE SCHEMA SENSE_ONTOLOGY_QS.SAP;

WITH vendors AS (
  SELECT l.*, k.EXCLUDE_FROM_ACTIVE_COUNT AS excluded
  FROM LFA1 l JOIN T077K k USING (KTOKK)
),
spend AS (
  SELECT e.*, v.NAME1, v.KTOKK, v.excluded FROM EKPO e JOIN vendors v USING (LIFNR)
),
carrier_otd AS (
  SELECT c.TDLNR, c.NAME1, c.OTRAT,
         COUNT_IF(s.STATU = 'D') AS delivered,
         COUNT_IF(s.STATU = 'D' AND s.WADAT <= s.LFDAT) AS on_time
  FROM LFA2 c LEFT JOIN LIKP s USING (TDLNR)
  GROUP BY 1, 2, 3
)
SELECT 'r1' AS id, 'Total procurement spend' AS question,
       TO_VARCHAR(SUM(NETWR), 'FM$9,999,999') || ' across ' || COUNT(*) || ' PO lines' AS answer
FROM spend
UNION ALL
SELECT 'r2', 'Plants', COUNT(*) || ': ' || LISTAGG(WERKS || ' ' || NAME1, ', ') WITHIN GROUP (ORDER BY WERKS)
FROM T001W
UNION ALL
SELECT 'r3', 'Open purchase order value',
       TO_VARCHAR(SUM(NETWR), 'FM$9,999,999') || ' across ' || COUNT(*) || ' open lines'
FROM EKPO WHERE STATU = 'O'
UNION ALL
SELECT 'r4', 'Top supplier by spend', MAX_BY(NAME1 || ' ' || TO_VARCHAR(s, 'FM$9,999,999'), s)
FROM (SELECT NAME1, SUM(NETWR) s FROM spend GROUP BY 1)
UNION ALL
SELECT 'o1', 'Supplier Count (official) vs Vendor Record Count',
       COUNT_IF(NOT excluded) || ' suppliers, ' || COUNT(*) || ' vendor records'
FROM vendors
UNION ALL
SELECT 'o2', 'On-Time Delivery Rate (official)',
       ROUND(100 * COUNT_IF(STATU = 'D' AND WADAT <= LFDAT) / COUNT_IF(STATU = 'D'), 2) || '%: '
       || COUNT_IF(STATU = 'D' AND WADAT <= LFDAT) || ' of ' || COUNT_IF(STATU = 'D') || ' delivered'
FROM LIKP
UNION ALL
SELECT 'o3', 'Active suppliers in Mexico',
       COUNT_IF(NOT excluded) || ' active of ' || COUNT(*) || ' vendor records'
FROM vendors WHERE LAND1 = 'MX'
UNION ALL
SELECT 'o4', 'Vendors excluded from the supplier count',
       LISTAGG(NAME1 || ' (' || LIFNR || ', ' || KTOKK || ')', ', ')
FROM vendors WHERE excluded
UNION ALL
SELECT 'o5', 'Spend with probationary vendors',
       TO_VARCHAR(SUM(IFF(excluded, NETWR, 0)), 'FM$9,999,999') || ' of ' || TO_VARCHAR(SUM(NETWR), 'FM$9,999,999')
FROM spend
UNION ALL
SELECT 'o6', 'Carriers with the worst delivery performance',
       LISTAGG(NAME1 || ' ' || on_time || '/' || delivered, ', ') WITHIN GROUP (ORDER BY TDLNR)
FROM carrier_otd
WHERE on_time / NULLIF(delivered, 0) = (SELECT MIN(on_time / NULLIF(delivered, 0)) FROM carrier_otd)
UNION ALL
SELECT 'o7', 'Carrier Reported On-Time Rate (look-alike)', ROUND(100 * AVG(OTRAT), 2) || '%'
FROM LFA2
UNION ALL
SELECT 'o8', 'Share of spend with strategic partners (ZSTR)',
       ROUND(100 * SUM(IFF(KTOKK = 'ZSTR', NETWR, 0)) / SUM(NETWR), 2) || '%: '
       || TO_VARCHAR(SUM(IFF(KTOKK = 'ZSTR', NETWR, 0)), 'FM$9,999,999')
FROM spend
UNION ALL
SELECT 'v1', 'Storage locations at PLT-001',
       COUNT(*) || ': ' || LISTAGG(LGORT || ' ' || LGOBE, ', ') WITHIN GROUP (ORDER BY LGORT)
FROM T320 WHERE WERKS = 'PLT-001'
UNION ALL
SELECT 'v2', 'Highest capacity utilization', MAX_BY(LGORT || ' ' || LGOBE || ' ' || LKAPA || '%', LKAPA)
FROM T320
UNION ALL
SELECT 'v3', 'Expired material qualifications',
       LISTAGG(q.MATNR || ' with ' || v.NAME1 || ' (' || q.QUAL_DATE || ')', ', ')
FROM QUAL_MATRIX q JOIN vendors v USING (LIFNR) WHERE q.QUAL_STATUS = 'EXPIRED'
UNION ALL
SELECT 'v4', 'Total sales order value',
       TO_VARCHAR(SUM(NETWR), 'FM$9,999,999') || ' on ' || COUNT(DISTINCT VBELN) || ' orders; top customer '
       || (SELECT MAX_BY(KUNNR, s) FROM (SELECT KUNNR, SUM(NETWR) s FROM VBAP GROUP BY 1))
FROM VBAP
UNION ALL
SELECT 'v5', 'Customer discounts (K007)',
       TO_VARCHAR(-SUM(KWERT), 'FM$9,999,999') || ' across ' || COUNT(*) || ' conditions'
FROM KONV WHERE KSCHL = 'K007'
UNION ALL
SELECT 'v6', 'Posted to KS-LOG in 2025', TO_VARCHAR(SUM(WRTBTR), 'FM$9,999,999')
FROM COEP WHERE OBJNR = 'KS-LOG' AND GJAHR = 2025
ORDER BY id;
