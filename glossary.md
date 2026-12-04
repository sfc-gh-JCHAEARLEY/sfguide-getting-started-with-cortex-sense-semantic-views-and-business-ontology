# Procurement glossary

Definitions the Procurement team uses in performance reporting. Data lives in
SENSE_ONTOLOGY_QS.SAP; metrics are calculated in the semantic view
SENSE_ONTOLOGY_QS.SAP.PROCUREMENT_SV.

## Supplier

A company we buy materials from. Every supplier has a record in the vendor
master table (LFA1). Also called a vendor or supply partner.

## Vendor Account Group

The code on a vendor master record (column KTOKK) that classifies a supplier:
ZSTR is a strategic partner, ZSTD a standard vendor and ZPRB a probationary
vendor. The code table T077K holds the full list and flags which groups count
as active (column EXCLUDE_FROM_ACTIVE_COUNT).

## Material

A purchased item in the material master (MARA), identified by material number
and grouped by material group.

## Purchase Order

An order line placed with a supplier for a material (EKPO). Its net value is
Procurement Spend.

## Supplier Count

The official supplier count used in all reporting: the number of active
suppliers, meaning vendors whose account group counts as active (ZSTR or
ZSTD). Probationary vendors are not counted. Calculated by the semantic view
metric LFA1.SUPPLIER_COUNT.

## Vendor Record Count

Every vendor record on file, including probationary vendors. The vendor master
data team uses it for maintenance. It is never reported as the supplier count.
Calculated by LFA1.VENDOR_RECORD_COUNT.

## Procurement Spend

Total net value of purchase order lines, in USD, across every supplier.
Calculated by EKPO.PROCUREMENT_SPEND.

## On-Time Delivery Rate

The official on-time delivery rate used in performance reporting: the percent
of delivered shipments (status D) that arrived on or before the planned
delivery date, measured from our own receipts in LIKP. Calculated by
LIKP.ON_TIME_DELIVERY_RATE.
