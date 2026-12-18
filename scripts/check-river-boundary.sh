#!/bin/bash
# River boundary check for the public open-source repository.
#
# The public repo is the single source of truth for the free core. A closed
# official build may add a Plus extension outside this repository, but no
# private module, path, endpoint, credential, or asset may enter the public
# tree or a public artifact. Run from anywhere; checks the repository that
# contains this script.
set -euo pipefail
repo=$(cd "$(dirname "$0")/.." && pwd -P)
cd "$repo"

fail=0
report() { echo "RIVER_BOUNDARY_VIOLATION: $*" >&2; fail=1; }

# 0. Required public routing/redaction doc must exist.
for required in AGENTS.md Docs/RIVER-HANDOFF.md; do
  if [ ! -f "$required" ]; then report "required public doc missing: $required"; fi
done

# 1. Tracked paths that only belong to the private River extension.
if git ls-files | grep -Eq '(^|/)PlusCore/|(^|/)Server/|App/SnapGlass/Sources/Intelligence/Hosted[^/]*\.swift$|App/SnapGlass/Sources/FlowCLI/(FlowGroupF|FlowHostedChecks)\.swift$'; then
  report "private files present in public tree"
  git ls-files | grep -E '(^|/)PlusCore/|(^|/)Server/|App/SnapGlass/Sources/Intelligence/Hosted[^/]*\.swift$|App/SnapGlass/Sources/FlowCLI/(FlowGroupF|FlowHostedChecks)\.swift$' >&2
fi

# 2. Forbidden private identifiers, URLs and secrets in tracked text files.
# (Hosted UI copy for the free build's disabled cloud consent card is generic
# text and does not match the class/identifier list below.)
patterns='HostedBootstrap|HostedService|HostedClient|HostedGateway|HostedServiceContract|HostedComparisonView|HostedResultVerification|HostedJSONScanner|HostedPresentation|HostedPlanView|HostedFailure|FlowHostedChecks|PlusCore|newshot-plus|blackkcold/newshot-plus|output/AI-Plus-20261215|/v1/entitlement|STRIPE_|stripe_secret|sk_live_|sk_test_|whsec_[A-Za-z0-9]|BEGIN (RSA |EC |OPENSSH )?PRIVATE KEY'
if git grep -I -n -E "$patterns" -- ':!scripts/check-river-boundary.sh' > /tmp/river-boundary-grep.$$ 2>/dev/null; then
  report "private identifier or path in public tree"
  head -50 /tmp/river-boundary-grep.$$ >&2
fi
rm -f /tmp/river-boundary-grep.$$

# 3. Public Info.plist must not point at a private feed.
if grep -q 'newshot-plus' App/SnapGlass/Sources/Info.plist; then
  report "private update feed in public Info.plist"
fi

# 4. The public app must build without a closed module: no private bootstrap
# symbol may be imported; the public stub defines PlusRuntimeEntry locally.
if ! grep -q 'enum PlusRuntimeEntry' App/SnapGlass/Sources/AppPlusRuntimeEntry.swift; then
  report "public PlusRuntimeEntry stub missing"
fi

if [ "$fail" -ne 0 ]; then
  echo "River boundary check FAILED" >&2
  exit 1
fi
echo "River boundary check passed (public core contains no private extension)"
