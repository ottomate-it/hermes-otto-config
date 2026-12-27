## Summary

<!-- Describe what changed and why. Link the issue, for example: Fixes #123. -->

## Operational impact

<!-- Note changes to SSH, firewall, systemd, permissions, imports, or rollback.
     State whether the change is backwards compatible. -->

## Testing

<!-- List real commands and results. Distinguish fixture tests from a full run on
     a disposable VM, and name each distro/version tested. -->

```text
bash tests/run_tests.sh
# Paste the final result.
```

## Checklist

- [ ] Ran `bash -n` over changed Bash files and ShellCheck cleanly.
- [ ] Ran `bash tests/run_tests.sh` and added/updated relevant tests or fixtures.
- [ ] Preserved idempotency, backup-before-write, and `--dry-run` behavior.
- [ ] Kept SSH lockout safeguards and default-deny/loopback listener constraints.
- [ ] Updated affected docs and `CHANGELOG.md` for user-visible behavior.
- [ ] Included no credentials, private keys, tokens, or unredacted private data.
- [ ] This change does not disclose an unresolved vulnerability.

> Report vulnerabilities privately through
> [docs/SECURITY.md][security-doc], not through a public issue or pull
> request.

[security-doc]: https://github.com/ottomate-it/hermes-otto-config/blob/main/docs/SECURITY.md
