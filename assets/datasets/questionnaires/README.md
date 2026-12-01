# NurtureSteps Questionnaires Dataset

## Important Copyright & Clinical Notice

- **Third-Party Instruments**: Commercial/copyrighted screening questionnaires such as **M-CHAT-R/F** (© 2009 Diana L. Robins, Deborah Fein, & Marianne Barton) and **SWYC** (Boston Medical Center / Tufts Medicine) require explicit software/digital distribution permission before copying their copyrighted items into a mobile application. **Therefore, no copyrighted M-CHAT-R/F or SWYC questionnaire items are reproduced here.**
- **Source Basis**: The monitoring items in `approved_questionnaires.json` are original parent-observation developmental monitoring items informed by public-domain **CDC "Learn the Signs. Act Early."** developmental milestones (0-60 months) and general early-childhood developmental indicators published by the **American Academy of Pediatrics (AAP)**.
- **Preliminary System Thresholds**:
  - `0% to <20%`: Low concern
  - `20% to <40%`: Moderate concern
  - `40% to 100%`: High concern
  - Any single domain score `>= 67%`: Escalated to minimum Moderate concern
  - `1` red-flag item endorsed: Minimum Moderate concern; `2+` red-flag items endorsed: High concern
  - `< 60%` of developmental questions answered numerically (or `0` counted answers): `insufficient_data` (no concern level assigned)
  - `"not_sure"` responses are excluded from numerical scoring and surfaced with observation tips.
  - **These thresholds are preliminary system-defined monitoring thresholds pending expert clinical validation.** They do NOT constitute a medical diagnosis of autism or any developmental condition.
