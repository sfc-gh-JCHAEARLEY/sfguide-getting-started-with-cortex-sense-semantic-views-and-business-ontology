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
-- Clean up: remove everything this quickstart created.
--
-- Run this file top to bottom (Run All). Part 1 removes the Cortex Sense
-- contexts, first as ACCOUNTADMIN and then as the lab role, and the two
-- ontology domains. Part 2 runs as ACCOUNTADMIN and drops the database,
-- warehouse, role and API integration.
--
-- Ontology domains are account-level, so dropping the database does not
-- remove them.
-- =============================================================================

-- -----------------------------------------------------------------------------
-- Part 1: Cortex Sense contexts and ontology domains
-- -----------------------------------------------------------------------------
-- A context is owned by the role that was active when it was built. If CoCo
-- ran as ACCOUNTADMIN, the lab role can't see the context, so delete those
-- first as ACCOUNTADMIN. A context this pass can't delete is reported, and the
-- lab-role pass below removes the rest.
USE ROLE ACCOUNTADMIN;
USE WAREHOUSE SENSE_ONTOLOGY_WH;
EXECUTE IMMEDIATE $$
DECLARE
  report STRING DEFAULT '';
  c CURSOR FOR
    SELECT c.value:database_name::STRING AS db, c.value:schema_name::STRING AS sch, c.value:name::STRING AS nm
    FROM TABLE(FLATTEN(INPUT => PARSE_JSON(SYSTEM$CORTEX_AGENT_CORTEX_CONTEXT_BUILDER('{"action":"list-contexts"}')):response_structured:cortex_contexts)) c
    WHERE c.value:database_name::STRING = 'SENSE_ONTOLOGY_QS';
BEGIN
  FOR rec IN c DO
    LET payload STRING := OBJECT_CONSTRUCT('action', 'delete-context', 'parameters',
      OBJECT_CONSTRUCT('name', rec.nm, 'database_name', rec.db, 'schema_name', rec.sch))::STRING;
    -- A failed call raises an error; report it and carry on with the clean up.
    BEGIN
      LET r STRING := (SELECT SYSTEM$CORTEX_AGENT_CORTEX_CONTEXT_BUILDER(:payload));
      report := report || rec.sch || '.' || rec.nm || ': ' || IFF(PARSE_JSON(r):error::BOOLEAN, 'not deleted: ' || r, 'deleted') || '. ';
    EXCEPTION
      WHEN OTHER THEN
        report := report || rec.sch || '.' || rec.nm || ': not deleted: ' || SQLERRM || '. ';
    END;
  END FOR;
  RETURN IFF(report = '', 'No Cortex Sense contexts in SENSE_ONTOLOGY_QS.', report);
END;
$$;

USE ROLE SENSE_ONTOLOGY_ROLE;
USE WAREHOUSE SENSE_ONTOLOGY_WH;

-- Contexts live in SENSE_ONTOLOGY_QS and would also go with the database;
-- deleting them first stops their background refresh straight away. The
-- context-builder skill names a context after its domain, so every context in
-- the database is deleted, whatever it is called.
EXECUTE IMMEDIATE $$
DECLARE
  report STRING DEFAULT '';
  c CURSOR FOR
    SELECT c.value:database_name::STRING AS db, c.value:schema_name::STRING AS sch, c.value:name::STRING AS nm
    FROM TABLE(FLATTEN(INPUT => PARSE_JSON(SYSTEM$CORTEX_AGENT_CORTEX_CONTEXT_BUILDER('{"action":"list-contexts"}')):response_structured:cortex_contexts)) c
    WHERE c.value:database_name::STRING = 'SENSE_ONTOLOGY_QS';
BEGIN
  FOR rec IN c DO
    LET payload STRING := OBJECT_CONSTRUCT('action', 'delete-context', 'parameters',
      OBJECT_CONSTRUCT('name', rec.nm, 'database_name', rec.db, 'schema_name', rec.sch))::STRING;
    -- A failed call raises an error; report it and carry on with the clean up.
    BEGIN
      LET r STRING := (SELECT SYSTEM$CORTEX_AGENT_CORTEX_CONTEXT_BUILDER(:payload));
      report := report || rec.sch || '.' || rec.nm || ': ' || IFF(PARSE_JSON(r):error::BOOLEAN, 'not deleted: ' || r, 'deleted') || '. ';
    EXCEPTION
      WHEN OTHER THEN
        report := report || rec.sch || '.' || rec.nm || ': not deleted: ' || SQLERRM || '. ';
    END;
  END FOR;
  RETURN IFF(report = '', 'No Cortex Sense contexts in SENSE_ONTOLOGY_QS.', report);
END;
$$;

-- Other guides also create a domain named Procurement. A domain is deleted
-- only if its description carries the [sense-ontology-qs] marker that
-- setup.sql wrote; any other domain is left alone and reported.
EXECUTE IMMEDIATE $$
DECLARE
  domains ARRAY DEFAULT ['Procurement', 'Logistics'];
  report STRING DEFAULT '';
BEGIN
  FOR i IN 0 TO ARRAY_SIZE(domains) - 1 DO
    LET d STRING := domains[i];
    LET filter STRING := OBJECT_CONSTRUCT('domainFilter', d)::STRING;
    LET info VARIANT := (SELECT PARSE_JSON(SYSTEM$GET_ONTOLOGY_DOMAIN(:d)));
    IF (info:error::BOOLEAN) THEN
      report := report || d || ': not found. ';
    ELSEIF (NOT CONTAINS(COALESCE(info:description::STRING, ''), '[sense-ontology-qs]')) THEN
      report := report || d || ': not created by this lab, left in place. ';
    ELSE
      -- Representations, then relationships, then nodes: a domain with
      -- anything left in it cannot be deleted.
      LET r STRING;
      r := (SELECT SYSTEM$DELETE_ALL_ONTOLOGY_ASSOCIATIONS(:filter));
      r := (SELECT SYSTEM$DELETE_ALL_ONTOLOGY_ASSOCIATION_DRAFTS(:filter));
      r := (SELECT SYSTEM$DELETE_ALL_ONTOLOGY_RELATIONSHIPS(:filter));
      r := (SELECT SYSTEM$DELETE_ALL_ONTOLOGY_RELATIONSHIP_DRAFTS(:filter));
      r := (SELECT SYSTEM$DELETE_ALL_ONTOLOGY_TERM_DRAFTS(:filter));
      r := (SELECT SYSTEM$DELETE_ALL_ONTOLOGY_TERMS(:filter));
      r := (SELECT SYSTEM$DELETE_ONTOLOGY_DOMAIN(:d));
      report := report || d || ': ' || IFF(PARSE_JSON(r):error::BOOLEAN, 'delete failed: ' || r, 'deleted') || '. ';
    END IF;
  END FOR;
  RETURN report;
END;
$$;

-- -----------------------------------------------------------------------------
-- Part 2: database, warehouse and role (ACCOUNTADMIN)
-- -----------------------------------------------------------------------------
USE ROLE ACCOUNTADMIN;

DROP DATABASE IF EXISTS SENSE_ONTOLOGY_QS;
DROP WAREHOUSE IF EXISTS SENSE_ONTOLOGY_WH;
DROP ROLE IF EXISTS SENSE_ONTOLOGY_ROLE;

-- The Git API integration the workspace uses, if you created it.
DROP API INTEGRATION IF EXISTS GITHUB_SENSE_ONTOLOGY_LAB;
