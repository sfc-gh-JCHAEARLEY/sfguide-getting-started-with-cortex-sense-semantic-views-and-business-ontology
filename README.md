# Ground Agents in Governed Definitions with Business Ontology, Cortex Sense, and Semantic Views

Companion repo for the Snowflake guide **[Ground Agents in Governed Definitions with Business Ontology, Cortex Sense, and Semantic Views](https://www.snowflake.com/en/developers/guides/getting-started-with-cortex-sense-semantic-views-and-business-ontology/)**.

A manufacturer's SAP procurement data has two numbers with a plausible look-alike: the supplier count (14, not the 15 vendor records) and the on-time delivery rate (66.67%, not the 90% carriers report). In the guide you calculate the metrics in a semantic view, use the `/context-builder` skill in Cortex Code to have Cortex Sense read the data and propose Business Ontology terms, approve them and add what only people know, and ask CoCo in plain English.

## How to use this repo

Open it in Snowsight as a **Git-backed workspace** (**Projects** » **Workspaces**, then **From Git repository** in the **Workspaces** menu) and follow the guide. Before that, the guide has you run a short SQL snippet that creates the API integration the workspace needs.

Steps 2 to 4 happen in Cortex Code with the `/context-builder` skill; the guide gives the prompts. The files you run, in order:

| File | When |
|------|------|
| `setup.sql` | Setup. Creates `SENSE_ONTOLOGY_ROLE`, `SENSE_ONTOLOGY_WH`, `SENSE_ONTOLOGY_QS`, 17 SAP tables, the empty Procurement and Logistics domains, and a stage holding `glossary.md`. Run it as ACCOUNTADMIN. |
| `semantic_view.sql` | Step 1. Creates the `PROCUREMENT_SV` semantic view. |
| `explore.sql` | Step 4. Shows what Cortex Sense found, and who approved Supplier Count. Read-only. |
| `checks.sql` | After each step. Run the matching CHECK block; every row should say PASS. |
| `teardown.sql` | When you're done. Removes everything the lab created. |
| `glossary.md` | The Procurement team's definitions. `setup.sql` puts a copy on a stage, where Cortex Sense reads it in Step 2. |
| `fallback/ontology.sql` | Fallback for Steps 2 and 3, in SQL: drafts, approves and connects 12 terms. |
| `fallback/sense.sql` | Fallback for the Step 4 build, in SQL: builds a Cortex Sense context, or rebuilds the one the skill created. |
| `optional/agents.sql` | Optional. Compares two Cortex Agents on the same questions. |
| `evals/questions.yaml` | Optional. 18 questions with expected answers, for `$context-builder run eval` in the Cortex Code CLI. |
| `evals/answer_key.sql` | Optional. Computes the expected answer to each eval question from the data. |

## Expected results

| Question | Official answer | Look-alike |
|----------|-----------------|------------|
| How many suppliers do we have? | 14 | 15 vendor records |
| What is our on-time delivery rate? | 66.67% | 90% carrier-reported |
| How many storage locations does plant PLT-001 have? | 3 | |

The optional eval in `evals/` scores an agent over the Cortex Sense context on 18 questions: 4 the semantic view answers on its own, 8 that need an approved ontology term, and 6 about tables outside the semantic view. In our test it scored a mean answer correctness of 0.91, once the tables outside the semantic view were documented.

## Clean up

1. Open `teardown.sql` and run it. It deletes every Cortex Sense context in `SENSE_ONTOLOGY_QS`, empties and deletes the two ontology domains (only if they carry this lab's `[sense-ontology-qs]` marker), and drops the database, warehouse, role and the `GITHUB_SENSE_ONTOLOGY_LAB` API integration.
2. Delete your lab workspace in **Projects** » **Workspaces**, then the SQL file in **My Workspace**.

## License

Apache 2.0. See [LICENSE](LICENSE).
