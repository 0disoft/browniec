# Operational Contract

- Status: Local runtime delivery contract for v0.4.0
- Delivery owner: Zerodi / Rodisoft

## Critical journeys

Protect source checking, bounded execution, and honest publication of result data.
The distribution targets Windows 11 AMD64 and the documented Ubuntu AMD64
environment. It includes Windows AppContainer, Linux seccomp for single-source byte
input, and trusted C embedding on both platforms. See the [v0.4.0 release notes](releases/v0.4.0.md)
for the supported profiles and the scope of each interface.

## Failure tolerance

Reject denied authority, resource exhaustion, invalid input, or unavailable isolation
explicitly. Never fall back to an unrestricted worker. Discard unpublished output
on guest failure. Poison an Engine after an internal runtime invariant failure.
A native process crash is a failed operation, not a successful guest result.

## Recovery ownership

The host owns external effects, credential management, and reconciliation of unknown
outcomes. No automatic replay or rollback is promised. Bound worker termination and
retain I/O leases until actual completion. Recovery-time and data-loss SLAs are not
set for this local runtime.

## Release evidence

Tie validation to the delivered artifact and supported profile. Core delivery needs
native source execution. Restricted delivery needs native OS isolation, and embedded
delivery needs actual shared-library loading and calls. Clean-machine packaging must separate
build-tool requirements from end-user runtime needs.

Do not create service monitoring, backup jobs, or CI deployment infrastructure before
there is an implemented surface to operate. Other ops documents remain Draft prompts.
See [Validation](../../VALIDATION.md) and the [roadmap](../product/01-roadmap.md).
