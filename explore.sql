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
-- See what Cortex Sense found, and who approved what. Read-only.
--
-- Run the whole file in Step 4, after the rebuild starts. The last query, the
-- approval record, also works on its own after CHECK 4 passes in Step 3.
--
-- Each lookup returns the documents an agent gets for a question: tables
-- (table_entity), ontology terms (ontology_node), and the semantic view or
-- domain (datamart). ontology_source shows the "Source: business ontology
-- (domain=...)" line of a document built from an approved term; it is empty
-- for concepts Cortex Sense inferred on its own. The order can differ from run
-- to run.
-- =============================================================================
USE ROLE SENSE_ONTOLOGY_ROLE;
USE WAREHOUSE SENSE_ONTOLOGY_WH;

SELECT d.index + 1 AS rank,
       d.value:doc_type::STRING AS doc_type,
       d.value:entity_key::STRING AS entity_key,
       LEFT(REGEXP_REPLACE(d.value:cam_content::STRING, '\\s+', ' '), 300) AS preview,
       REGEXP_SUBSTR(d.value:cam_content::STRING, 'Source: business ontology \\([^)]*\\)') AS ontology_source
FROM TABLE(FLATTEN(INPUT => PARSE_JSON(SYSTEM$CORTEX_AGENT_CORTEX_CONTEXT(
  '{"request_structured": {"query": "How many suppliers do we have?", "max_results": 6}}')):response_structured:documents)) d;

-- The storage location table T320 is not in the semantic view or the ontology,
-- and has no table comment. Cortex Sense still found it and described it.
SELECT d.index + 1 AS rank,
       d.value:doc_type::STRING AS doc_type,
       d.value:entity_key::STRING AS entity_key,
       LEFT(REGEXP_REPLACE(d.value:cam_content::STRING, '\\s+', ' '), 300) AS preview,
       REGEXP_SUBSTR(d.value:cam_content::STRING, 'Source: business ontology \\([^)]*\\)') AS ontology_source
FROM TABLE(FLATTEN(INPUT => PARSE_JSON(SYSTEM$CORTEX_AGENT_CORTEX_CONTEXT(
  '{"request_structured": {"query": "storage location", "max_results": 4}}')):response_structured:documents)) d;

-- The full document Cortex Sense wrote for the vendor master table. It
-- combines the column metadata, the semantic view's descriptions and joins,
-- and the questions people are likely to ask of it.
SELECT d.value:cam_content::STRING AS lfa1_document
FROM TABLE(FLATTEN(INPUT => PARSE_JSON(SYSTEM$CORTEX_AGENT_CORTEX_CONTEXT(
  '{"request_structured": {"query": "vendor master", "fully_qualified_names": ["SENSE_ONTOLOGY_QS.SAP.LFA1"], "max_results": 1}}')):response_structured:documents)) d;

-- The approval record for Supplier Count: who created and approved it, with
-- which role, and when. If Cortex Sense proposed the node, the first event is
-- its draft and the next is your approval.
SELECT TO_TIMESTAMP_LTZ(e.value:createdOn::NUMBER, 3) AS changed_at,
       e.value:changeType::STRING AS change,
       e.value:beforeValue::STRING AS before_value,
       e.value:afterValue::STRING AS after_value,
       e.value:changedBy::STRING AS changed_by,
       e.value:changedByRole::STRING AS changed_by_role
FROM TABLE(FLATTEN(INPUT => PARSE_JSON(SYSTEM$GET_ONTOLOGY_TERM_HISTORY('Procurement.Supplier Count', '{"kinds":["ITEM"]}')):events)) e
ORDER BY 1;
