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
-- Fallback for Step 4: build a Cortex Sense context named PROCUREMENT in SQL,
-- instead of with the context-builder skill.
--
-- The scope says what Cortex Sense reads:
--   catalog_objects    every table in SENSE_ONTOLOGY_QS.SAP: names, columns,
--                      comments and keys
--   semantic_views     PROCUREMENT_SV: its metrics, joins and synonyms
--   stage_files        glossary.md, the Procurement team's definitions
--   query_history      the queries people already run on those tables
--   business_ontology  the approved terms in the Procurement and Logistics
--                      domains
--
-- If the context-builder skill already created a context, this file keeps
-- that context's scope instead and only starts a new build.
--
-- Run this file after the terms are approved (Run All). It saves the scope and
-- starts the build, which runs in the background for a few minutes. Run
-- checks.sql CHECK 3 until it says PASS, then explore.sql to see what Cortex
-- Sense found. Re-running the file saves the scope again and rebuilds.
-- =============================================================================

USE ROLE SENSE_ONTOLOGY_ROLE;
USE WAREHOUSE SENSE_ONTOLOGY_WH;

EXECUTE IMMEDIATE $$
DECLARE
  context_name STRING DEFAULT 'PROCUREMENT';
  scope STRING DEFAULT 'business_domain: PROCUREMENT
warehouse: SENSE_ONTOLOGY_WH
sources:
- name: catalog_objects
  type: snowflake_metadata
  enabled: true
  rules:
  - type: pattern
    pattern: SENSE_ONTOLOGY_QS.SAP.*
- name: semantic_views
  type: snowflake_content
  enabled: true
  rules:
  - type: pattern
    pattern: SENSE_ONTOLOGY_QS.SAP.PROCUREMENT_SV
- name: stage_files
  type: snowflake_content
  enabled: true
  rules:
  - type: file
    stage: SENSE_ONTOLOGY_QS.SAP.SENSE_SOURCES
    file_pattern: glossary.md
- name: query_history
  type: snowflake_metadata
  enabled: true
  rules:
  - type: pattern
    pattern: SENSE_ONTOLOGY_QS.SAP.*
- name: business_ontology
  type: snowflake_metadata
  enabled: true
  rules:
  - type: ontology_domain
    domain: Procurement
    promotion: draft
  - type: ontology_domain
    domain: Logistics
additional_instructions: []
in_account_instructions: []
status: active
version_id: v-quickstart-1
';
  location OBJECT;
  payload STRING;
  result STRING;
  existing VARIANT;
BEGIN
  -- If the context-builder skill already created a context here, keep it and
  -- its scope (including its link to the Procurement domain): only start a
  -- new build, so it picks up the Procurement terms approved since its last
  -- run. A context linked to Procurement doesn't read the Logistics domain.
  existing := (SELECT c.value
               FROM TABLE(FLATTEN(INPUT => PARSE_JSON(SYSTEM$CORTEX_AGENT_CORTEX_CONTEXT_BUILDER('{"action":"list-contexts"}')):response_structured:cortex_contexts)) c
               WHERE c.value:database_name::STRING = 'SENSE_ONTOLOGY_QS'
               ORDER BY IFF(c.value:name::STRING = 'PROCUREMENT', 0, 1)
               LIMIT 1);
  IF (existing IS NOT NULL) THEN
    location := OBJECT_CONSTRUCT('name', existing:name::STRING, 'database_name', 'SENSE_ONTOLOGY_QS',
                                 'schema_name', existing:schema_name::STRING);
    payload := OBJECT_CONSTRUCT('action', 'force-reprocess', 'parameters', location)::STRING;
    result := (SELECT SYSTEM$CORTEX_AGENT_CORTEX_CONTEXT_BUILDER(:payload));
    IF (PARSE_JSON(result):error::BOOLEAN) THEN
      RETURN 'starting the build failed: ' || result;
    END IF;
    RETURN 'Context ' || existing:schema_name::STRING || '.' || existing:name::STRING
      || ' already exists, so its scope was kept. A new build is running: run CHECK 3 in checks.sql until it says PASS.';
  END IF;

  location := OBJECT_CONSTRUCT('name', context_name, 'database_name', 'SENSE_ONTOLOGY_QS', 'schema_name', 'SAP');

  -- 1. Create the context and describe it.
  payload := OBJECT_CONSTRUCT('action', 'create-context', 'parameters', location)::STRING;
  result := (SELECT SYSTEM$CORTEX_AGENT_CORTEX_CONTEXT_BUILDER(:payload));
  IF (PARSE_JSON(result):error::BOOLEAN) THEN
    RETURN 'create-context failed: ' || result;
  END IF;
  ALTER CORTEX SENSE SENSE_ONTOLOGY_QS.SAP.PROCUREMENT SET COMMENT =
    'Procurement context for SAP purchasing data: suppliers, materials, purchase orders and spend, plus the shipments and carriers behind on-time delivery. Built from the SAP tables, the PROCUREMENT_SV semantic view, query history and the approved Procurement and Logistics ontology terms.';

  -- 2. Save the scope.
  payload := OBJECT_CONSTRUCT('action', 'put-stage-file', 'parameters',
               OBJECT_INSERT(OBJECT_INSERT(OBJECT_INSERT(location, 'path', 'scope.yaml'), 'content', scope), 'overwrite', TRUE))::STRING;
  result := (SELECT SYSTEM$CORTEX_AGENT_CORTEX_CONTEXT_BUILDER(:payload));
  IF (PARSE_JSON(result):error::BOOLEAN) THEN
    RETURN 'saving the scope failed: ' || result;
  END IF;

  -- 3. Start the build.
  payload := OBJECT_CONSTRUCT('action', 'force-reprocess', 'parameters', location)::STRING;
  result := (SELECT SYSTEM$CORTEX_AGENT_CORTEX_CONTEXT_BUILDER(:payload));
  IF (PARSE_JSON(result):error::BOOLEAN) THEN
    RETURN 'starting the build failed: ' || result;
  END IF;

  RETURN 'Context ' || context_name || ' saved. The build is running: run CHECK 3 in checks.sql until it says PASS.';
END;
$$;
