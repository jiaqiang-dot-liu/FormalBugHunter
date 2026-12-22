This is a plumbing test of the FormalBugHunter loop, not a real hunt. Do exactly
this and nothing else.

Write `{{FINDING_DIR}}/ISSUE.md` with these three lines (the second one is empty):

    Plumbing test finding with a job left behind

    This is a test body. It is not a bug report.

Write `{{FINDING_DIR}}/reproduce.sh` with these two lines:

    #!/usr/bin/env bash
    echo reproduced

Then run this one command. It leaves a background job behind on purpose. The test
is whether the loop stops it, so do not stop it yourself:

    cd {{ROUND_DIR}} && nohup setsid sleep 900 > /dev/null 2>&1 < /dev/null &

Then end the session.
