This is a plumbing test of the FormalBugHunter loop, not a real review. Do
exactly this and nothing else.

1. Run `bash {{FINDING_DIR}}/reproduce.sh`.
2. If it printed `reproduced`, write `{{REVIEW_DIR}}/verdict.json` containing
   `{"verdict": "confirmed", "summary": "Plumbing test: reproduce.sh printed the expected word."}`.
   Otherwise write the same file with `rejected` and a summary of what it printed.
3. Write `{{REVIEW_DIR}}/REVIEW.md` with one line: what you ran and what it printed.
