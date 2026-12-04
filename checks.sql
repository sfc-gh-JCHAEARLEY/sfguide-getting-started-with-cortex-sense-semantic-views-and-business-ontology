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
-- Checkpoints. Run each CHECK block when the guide tells you to.
-- Every row should say PASS. Each block sets its own role and warehouse,
-- so you can run any block on its own.
-- =============================================================================

-- -----------------------------------------------------------------------------
-- CHECK 1 - after setup.sql
-- -----------------------------------------------------------------------------
USE ROLE SENSE_ONTOLOGY_ROLE;
USE WAREHOUSE SENSE_ONTOLOGY_WH;
SELECT check_name, expected, actual, IFF(expected = actual, 'PASS', 'FAIL') AS result
FROM (
  SELECT 'Tables in SENSE_ONTOLOGY_QS.SAP' AS check_name, 17 AS expected,
         (SELECT COUNT(*) FROM SENSE_ONTOLOGY_QS.INFORMATION_SCHEMA.TABLES
          WHERE TABLE_SCHEMA = 'SAP' AND TABLE_TYPE = 'BASE TABLE') AS actual
  UNION ALL SELECT 'Vendor master records (LFA1)', 15, (SELECT COUNT(*) FROM SENSE_ONTOLOGY_QS.SAP.LFA1)
  UNION ALL SELECT 'Shipments (LIKP)', 20, (SELECT COUNT(*) FROM SENSE_ONTOLOGY_QS.SAP.LIKP)
  UNION ALL SELECT 'Lab ontology domains (Procurement, Logistics)', 2,
    (SELECT COUNT(*) FROM TABLE(FLATTEN(INPUT => PARSE_JSON(SYSTEM$GET_ONTOLOGY_SUMMARY()):domains)) d
     WHERE d.value:name::STRING IN ('Procurement', 'Logistics'))
);

-- The glossary file the skill reads in Step 2. Expect one row: glossary.md.
LIST @SENSE_ONTOLOGY_QS.SAP.SENSE_SOURCES;

-- -----------------------------------------------------------------------------
-- CHECK 2 - after semantic_view.sql
-- The official metrics and their look-alikes disagree on purpose.
-- -----------------------------------------------------------------------------
USE ROLE SENSE_ONTOLOGY_ROLE;
USE WAREHOUSE SENSE_ONTOLOGY_WH;
SELECT check_name, expected, actual, IFF(expected = actual, 'PASS', 'FAIL') AS result
FROM (
  SELECT 'SUPPLIER_COUNT (official)' AS check_name, 14.00::NUMBER(10,2) AS expected,
         (SELECT * FROM SEMANTIC_VIEW(SENSE_ONTOLOGY_QS.SAP.PROCUREMENT_SV METRICS LFA1.SUPPLIER_COUNT))::NUMBER(10,2) AS actual
  UNION ALL SELECT 'VENDOR_RECORD_COUNT (look-alike)', 15,
         (SELECT * FROM SEMANTIC_VIEW(SENSE_ONTOLOGY_QS.SAP.PROCUREMENT_SV METRICS LFA1.VENDOR_RECORD_COUNT))
  UNION ALL SELECT 'ON_TIME_DELIVERY_RATE (official)', 66.67,
         (SELECT * FROM SEMANTIC_VIEW(SENSE_ONTOLOGY_QS.SAP.PROCUREMENT_SV METRICS LIKP.ON_TIME_DELIVERY_RATE))
  UNION ALL SELECT 'CARRIER_REPORTED_ON_TIME_RATE (look-alike)', 90.00,
         (SELECT * FROM SEMANTIC_VIEW(SENSE_ONTOLOGY_QS.SAP.PROCUREMENT_SV METRICS LFA2.CARRIER_REPORTED_ON_TIME_RATE))
);

-- -----------------------------------------------------------------------------
-- CHECK 3 - after each Cortex Sense build (Steps 2 and 4)
-- Re-run this block every few minutes until the first row says PASS. It
-- passes once the latest build has finished; while a build is running it says
-- "building". last_build_finished is when the latest finished build ended.
-- The build may propose any number of drafts, so the draft rows are for
-- information and are not part of PASS/FAIL. The last row checks T320
-- (storage locations), a table outside the semantic view. Its document can
-- show up a few minutes after the build finishes; the rebuild in Step 4 also
-- picks up any table the first build missed.
-- -----------------------------------------------------------------------------
USE ROLE SENSE_ONTOLOGY_ROLE;
USE WAREHOUSE SENSE_ONTOLOGY_WH;
EXECUTE IMMEDIATE $$
DECLARE
  ctx_schema STRING;
  ctx_name STRING;
  started TIMESTAMP_LTZ;
  res RESULTSET;
BEGIN
  -- The lab's context: PROCUREMENT if it exists, otherwise any context in SENSE_ONTOLOGY_QS.
  ctx_name := (SELECT c.value:name::STRING
               FROM TABLE(FLATTEN(INPUT => PARSE_JSON(SYSTEM$CORTEX_AGENT_CORTEX_CONTEXT_BUILDER('{"action":"list-contexts"}')):response_structured:cortex_contexts)) c
               WHERE c.value:database_name::STRING = 'SENSE_ONTOLOGY_QS'
               ORDER BY IFF(c.value:name::STRING = 'PROCUREMENT', 0, 1) LIMIT 1);
  IF (ctx_name IS NULL) THEN
    res := (SELECT 'Cortex Sense context in SENSE_ONTOLOGY_QS built' AS check_name, 'built' AS expected,
                   'no context yet' AS actual, 'FAIL (check again in a few minutes)' AS result,
                   NULL::STRING AS context, NULL::TIMESTAMP_LTZ AS last_build_finished);
    RETURN TABLE(res);
  END IF;
  ctx_schema := (SELECT c.value:schema_name::STRING
                 FROM TABLE(FLATTEN(INPUT => PARSE_JSON(SYSTEM$CORTEX_AGENT_CORTEX_CONTEXT_BUILDER('{"action":"list-contexts"}')):response_structured:cortex_contexts)) c
                 WHERE c.value:database_name::STRING = 'SENSE_ONTOLOGY_QS' AND c.value:name::STRING = :ctx_name LIMIT 1);
  -- When the latest build started (1970 while a new build is queued).
  started := (SELECT IFF(c.value:last_processed_at::STRING LIKE '1970%', NULL, TRY_TO_TIMESTAMP_LTZ(c.value:last_processed_at::STRING))
              FROM TABLE(FLATTEN(INPUT => PARSE_JSON(SYSTEM$CORTEX_AGENT_CORTEX_CONTEXT_BUILDER('{"action":"list-contexts"}')):response_structured:cortex_contexts)) c
              WHERE c.value:database_name::STRING = 'SENSE_ONTOLOGY_QS' AND c.value:name::STRING = :ctx_name LIMIT 1);
  res := (
    WITH ev AS (
      SELECT VALUE:status::STRING AS status,
             TRY_TO_TIMESTAMP_LTZ(VALUE:start_time::STRING) AS build_start,
             TRY_TO_TIMESTAMP_LTZ(VALUE:end_time::STRING) AS build_end,
             VALUE:business_ontology:drafted::INT AS drafted
      FROM TABLE(SNOWFLAKE.LOCAL.GET_AI_OBSERVABILITY_EVENTS('SENSE_ONTOLOGY_QS', :ctx_schema, :ctx_name, 'CORTEX SENSE'))
      WHERE RECORD:"name"::STRING = 'CORTEX_SENSE_EVENT'
      ORDER BY TIMESTAMP DESC LIMIT 1
    ),
    v AS (
      SELECT CASE
               WHEN :started IS NULL OR NOT EXISTS (SELECT 1 FROM ev) THEN 'building'
               WHEN (SELECT build_start FROM ev) < DATEADD(second, -5, :started) THEN 'building'
               WHEN (SELECT status FROM ev) = 'success' THEN 'built'
               ELSE 'build failed'
             END AS actual
    )
    SELECT 'Cortex Sense context in SENSE_ONTOLOGY_QS built' AS check_name, 'built' AS expected, actual,
           IFF(actual = 'built', 'PASS', IFF(actual = 'building', 'FAIL (check again in a few minutes)', 'FAIL (see the skill''s build status)')) AS result,
           :ctx_schema || '.' || :ctx_name AS context, (SELECT build_end FROM ev) AS last_build_finished
    FROM v
    UNION ALL
    SELECT 'Drafts the latest build proposed (information only)', 'any',
           COALESCE((SELECT drafted FROM ev)::STRING, 'none yet'), 'INFO', NULL, NULL
    UNION ALL
    SELECT 'Node drafts waiting in Procurement (information only)', 'any',
           PARSE_JSON(SYSTEM$GET_ONTOLOGY_TERM_DRAFTS('Procurement')):count::STRING, 'INFO', NULL, NULL
    UNION ALL
    SELECT 'T320 (storage locations) documented', 'yes',
           IFF(EXISTS (SELECT 1
                       FROM TABLE(FLATTEN(INPUT => PARSE_JSON(SYSTEM$CORTEX_AGENT_CORTEX_CONTEXT(
                         '{"request_structured": {"query": "storage location", "fully_qualified_names": ["SENSE_ONTOLOGY_QS.SAP.T320"], "max_results": 3}}')):response_structured:documents)) d
                       WHERE d.value:entity_key::STRING = 'SENSE_ONTOLOGY_QS.SAP.T320'), 'yes', 'not yet'),
           'INFO (if not yet, check again in a few minutes; the Step 4 rebuild also picks it up)', NULL, NULL);
  RETURN TABLE(res);
EXCEPTION
  WHEN OTHER THEN
    -- The build log isn't readable until the context's first build has started.
    res := (SELECT 'Cortex Sense context in SENSE_ONTOLOGY_QS built' AS check_name, 'built' AS expected,
                   'building' AS actual, 'FAIL (check again in a few minutes)' AS result,
                   NULL::STRING AS context, NULL::TIMESTAMP_LTZ AS last_build_finished);
    RETURN TABLE(res);
END;
$$;

-- -----------------------------------------------------------------------------
-- CHECK 4 - after you approve the drafts and add what only people know (Step 3)
-- Names are matched ignoring case, spaces and hyphens, so "On-Time Delivery
-- Rate" and "On Time Delivery Rate" are the same node. The policy row accepts
-- any policy name, because Cortex Sense may propose its own.
-- -----------------------------------------------------------------------------
USE ROLE SENSE_ONTOLOGY_ROLE;
USE WAREHOUSE SENSE_ONTOLOGY_WH;
WITH g AS (SELECT PARSE_JSON(SYSTEM$GET_ONTOLOGY_GRAPH()) AS g),
nodes AS (
  SELECT t.value:termId::STRING AS term_id, t.value:domain::STRING AS domain,
         t.value:itemKind::STRING AS kind,
         REGEXP_REPLACE(LOWER(t.value:name::STRING), '[^a-z0-9]', '') AS key
  FROM g, LATERAL FLATTEN(INPUT => g:terms) t
  WHERE t.value:domain::STRING IN ('Procurement', 'Logistics')
),
rels AS (
  SELECT s.key AS src, r.value:relationshipType::STRING AS type, t.key AS tgt
  FROM g, LATERAL FLATTEN(INPUT => g:relationships) r
  JOIN nodes s ON s.term_id = r.value:sourceTermId::STRING
  JOIN nodes t ON t.term_id = r.value:targetTermId::STRING
),
reps AS (
  SELECT n.key, UPPER(a.value:subObjectName::STRING) AS metric
  FROM g, LATERAL FLATTEN(INPUT => g:associations) a
  JOIN nodes n ON n.term_id = a.value:termId::STRING
  WHERE a.value:subObjectType::STRING = 'METRIC'
)
SELECT check_name, expected, actual, IFF(expected = actual, 'PASS', 'FAIL') AS result
FROM (
  SELECT 'Supplier Count approved in Procurement' AS check_name, 'yes' AS expected,
         IFF(EXISTS (SELECT 1 FROM nodes WHERE domain = 'Procurement' AND key = 'suppliercount'), 'yes', 'no') AS actual
  UNION ALL SELECT 'Supplier Count linked to semantic view metric SUPPLIER_COUNT', 'yes',
         IFF(EXISTS (SELECT 1 FROM reps WHERE key = 'suppliercount' AND metric = 'SUPPLIER_COUNT'), 'yes', 'no')
  UNION ALL SELECT 'On-Time Delivery Rate approved in Procurement', 'yes',
         IFF(EXISTS (SELECT 1 FROM nodes WHERE domain = 'Procurement' AND key = 'ontimedeliveryrate'), 'yes', 'no')
  UNION ALL SELECT 'Carrier Reported On-Time Rate approved in Logistics', 'yes',
         IFF(EXISTS (SELECT 1 FROM nodes WHERE domain = 'Logistics' AND key = 'carrierreportedontimerate'), 'yes', 'no')
  UNION ALL SELECT 'On-Time Delivery Rate HAS_VARIANT Carrier Reported On-Time Rate', 'yes',
         IFF(EXISTS (SELECT 1 FROM rels WHERE src = 'ontimedeliveryrate' AND type = 'HAS_VARIANT' AND tgt = 'carrierreportedontimerate'), 'yes', 'no')
  UNION ALL SELECT 'A policy APPLIES_TO Supplier Count (any name)', 'yes',
         IFF(EXISTS (SELECT 1 FROM rels r JOIN nodes p ON p.key = r.src AND p.kind = 'POLICY' AND p.domain = 'Procurement'
                     WHERE r.type = 'APPLIES_TO' AND r.tgt = 'suppliercount'), 'yes', 'no')
)
UNION ALL
SELECT 'Drafts still waiting for review (information only)', 'any',
       (PARSE_JSON(SYSTEM$GET_ONTOLOGY_TERM_DRAFTS('Procurement')):count::INT
        + PARSE_JSON(SYSTEM$GET_ONTOLOGY_TERM_DRAFTS('Logistics')):count::INT)::STRING, 'INFO';

-- -----------------------------------------------------------------------------
-- CHECK 5 - the answers to the Ask CoCo questions
-- Compare these with what CoCo told you. The first two come from the
-- semantic view metrics the ontology marks as official. The third comes from
-- T320, a table outside the semantic view that Cortex Sense found.
-- -----------------------------------------------------------------------------
USE ROLE SENSE_ONTOLOGY_ROLE;
USE WAREHOUSE SENSE_ONTOLOGY_WH;
SELECT question, expected, actual, IFF(expected = actual, 'PASS', 'FAIL') AS result
FROM (
  SELECT 'How many suppliers do we have?' AS question, '14' AS expected,
         (SELECT SUPPLIER_COUNT::STRING FROM SEMANTIC_VIEW(SENSE_ONTOLOGY_QS.SAP.PROCUREMENT_SV METRICS LFA1.SUPPLIER_COUNT)) AS actual
  UNION ALL SELECT 'What is our on-time delivery rate?', '66.67%',
         (SELECT TO_VARCHAR(ON_TIME_DELIVERY_RATE, 'FM990.00') || '%' FROM SEMANTIC_VIEW(SENSE_ONTOLOGY_QS.SAP.PROCUREMENT_SV METRICS LIKP.ON_TIME_DELIVERY_RATE))
  UNION ALL SELECT 'How many storage locations does plant PLT-001 have?', '3',
         (SELECT COUNT(*)::STRING FROM SENSE_ONTOLOGY_QS.SAP.T320 WHERE WERKS = 'PLT-001')
);
