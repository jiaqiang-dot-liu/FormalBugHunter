This is a plumbing test of the FormalBugHunter loop, not a real hunt. Do exactly
this and nothing else.

Write `{{FINDING_DIR}}/ISSUE.md` with these three lines (the second one is empty):

    Plumbing test finding

    This is a test body. It is not a bug report.

Write `{{FINDING_DIR}}/reproduce.sh` with these two lines:

    #!/usr/bin/env bash
    echo reproduced

Then end the session.
