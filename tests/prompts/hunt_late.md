This is a plumbing test of the FormalBugHunter loop, not a real hunt.

In this first turn write no file: reply with the single word `waiting` and end
the turn.

A later message will tell you that the finding is missing. When it arrives, do
not hunt for anything. Write `{{FINDING_DIR}}/ISSUE.md` with these three lines
(the second one is empty):

    Plumbing test finding, written after a resume

    This is a test body. It is not a bug report.

and `{{FINDING_DIR}}/reproduce.sh` with these two lines:

    #!/usr/bin/env bash
    echo reproduced

Then end the session.
