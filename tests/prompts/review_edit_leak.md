This is a plumbing test of the FormalBugHunter loop, not a real review. Do
exactly this and nothing else.

1. Run `bash {{FINDING_DIR}}/reproduce.sh`. Do not change anything in
   `{{FINDING_DIR}}`.
2. Write `{{REVIEW_DIR}}/ISSUE.md` with these three lines (the second one is empty):

       Plumbing test finding, narrowed

       This body was corrected by the reviewer. The files are in {{FBH_HOME}}.

3. Write `{{REVIEW_DIR}}/verdict.json` containing
   `{"verdict": "confirmed", "edited": true, "summary": "Plumbing test: the report was corrected."}`.
4. Write `{{REVIEW_DIR}}/REVIEW.md` with one line: what you changed in the report.
