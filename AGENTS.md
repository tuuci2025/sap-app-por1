# AGENTS.md

## Deployment
- `deploy/deploy-services.ps1` finds the proxy/frontend Windows services from the process listening on ports 3001/8082, falling back to the names POR1Proxy/POR1Frontend. Why: the production service names did not match the assumed names, so hard-coded names silently skipped restarts.
- Deploy scripts derive folders from their own location (real path, not a linked Desktop path) and the proxy service settings. Why: the app moved and builds through linked folders fail.
- `deploy/deploy-services.ps1` exits before any work when not elevated, and ends with "NOT complete" (exit 1) when a service restart or the health check fails. Why: a refused restart left the old proxy running while the script reported success.
