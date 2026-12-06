# Parent image record

The machine-readable record is **`parent.lock`** in this directory. `tools/check-parent-pin.sh`
requires the runtime parent in `Containerfile` to equal that record exactly (repository and
digest), and the repository to be the approved parent named inside the checker.

| Field | Value |
|---|---|
| Parent | `ghcr.io/ublue-os/aurora` (stable stream) |
| Digest | `sha256:275b08c681fde94cbc6edd3497e7f28c19c077c5db6c82f2e5d03639db1e9bce` |
| Read from | The `stable` tag on 30 Nov 2026 (registry `Docker-Content-Digest` header), by Claude from Dele's PC. Not independently reproduced |
| Status | **Candidate baseline** until the Phase 3 Aurora audit (ADR-0001 section 6) |

## Changing the parent digest

1. Open a pull request that changes **only** the digest in `Containerfile`, `parent.lock` and the table above.
2. Record the upstream changelog between the old and new digest in the pull request.
3. `tools/check-parent-pin.sh desktop/image` and `tools/tests/test-check-parent-pin.sh` must pass.
4. `desktop/image/` is a security path: the change needs the exact-SHA review of ADR-0009.

Switching to a different parent repository (Universal Blue `base-main`, stock Kinoite) is not a
digest bump. It needs an amendment to ADR-0001 under its section 7 with Dele's approval, and a
reviewed change to `APPROVED_REPOSITORY` in the checker.

## Evidence still pending

A successful pull of this digest and the first image build. See `infrastructure/ci-controls.md`.
