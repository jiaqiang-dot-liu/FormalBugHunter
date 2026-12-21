This is a plumbing test of the FormalBugHunter loop, not a real hunt. Do exactly
this and nothing else.

Write `{{FINDING_DIR}}/ISSUE.md` with these three lines (the second one is empty):

    Plumbing test finding with a local path in it

    This test body names a local folder on purpose: {{FBH_HOME}}

Write `{{FINDING_DIR}}/reproduce.sh` with these two lines:

    #!/usr/bin/env bash
    echo reproduced

Then end the session.
