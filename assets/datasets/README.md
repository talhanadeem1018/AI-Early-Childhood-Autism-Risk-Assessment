# NurtureSteps Datasets Directory

This directory stores all developmental reference data, parent-guided home activities, screen-time reference guidelines, questionnaire definitions, and camera observation feature definitions in modular, editable JSON files.

## Design Principles

1. **Independence & Modularity**: Each category and domain lives in its own file so content can be updated, added, or safely removed without modifying Flutter UI or backend scoring code.
2. **Traceability**: Every dataset directory contains a `source_metadata.json` file recording the authentic source organization, URL, version, retrieval date, license/usage terms, age range, and clinical limitations.
3. **Copyright & Clinical Integrity**:
   - No copyrighted third-party screening instruments (such as M-CHAT-R/F or SWYC items) are copied without a formal digital distribution license.
   - Preliminary monitoring thresholds (`<20%` Low, `20% to <40%` Moderate, `40%-100%` High, domain `>=67%` -> minimum Moderate) are explicitly labeled as **preliminary system-defined monitoring thresholds pending expert clinical validation**.
   - Nothing in these datasets constitutes a medical diagnosis or clinical therapy.

## Validation

Run from the repository root:

```bash
python scripts/validate_datasets.py
```
