# Runbook "Stopping the lab and cleanup" (docs/runbooks/portal-build-guide.md)
# Run on: DC01, after any stop and start from the portal, before you start SYNC01.
#
# A portal stop deallocates DC01, which resets its VM-GenerationID and
# invocationID, discards its RID pool and marks SYSVOL non-authoritative.
# SYSVOL and NETLOGON should both be listed. If either is missing, fix SYSVOL
# before doing more lab work.

net share
