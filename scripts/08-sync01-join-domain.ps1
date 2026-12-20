# Runbook Phase 8 (docs/runbooks/portal-build-guide.md)
# Run on: SYNC01, in Windows PowerShell as administrator,
#         after Phase 7 points the network's DNS at DC01.
#
# Run one part at a time and check the output before the next.

# 1. Check that SYNC01 finds the domain. The answer should include 10.10.1.4.
#    If it doesn't, restart SYNC01 from the portal so it picks up the
#    network's DNS setting, then check again.
nslookup hybridlab.internal

# 2. Join the domain. It asks for the HYBRIDLAB\labadmin password,
#    then restarts SYNC01.
Add-Computer -DomainName 'hybridlab.internal' -Credential 'HYBRIDLAB\labadmin' -Restart

# After the restart, reconnect through Bastion as labadmin@hybridlab.internal
# (Bastion doesn't accept the HYBRIDLAB\labadmin format) and run whoami.
# It must print hybridlab\labadmin before you start Phase 9. If it prints
# sync01\ and a name, run logoff and reconnect.
