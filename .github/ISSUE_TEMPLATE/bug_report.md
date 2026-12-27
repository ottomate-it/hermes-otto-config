---
name: Bug report
about: Report a reproducible defect in the bootstrapper, tests, or documentation
title: "[Bug]: "
labels: bug
assignees: ""
---

> **Security issue?** Do not disclose vulnerabilities publicly. Use the private
> security advisory process in [docs/SECURITY.md][security-doc].

## Summary

<!-- What went wrong? Keep this to a sentence or two. -->

## Environment

- Otto version (`bash otto.sh --version`):
- Distro and version (`cat /etc/os-release`):
- Bash version (`bash --version`):
- Container, VM, or physical host:

## Reproduction

<!-- Supply the command and minimal steps. Include whether you used --dry-run,
     --only/--skip, a config file, or backup import. -->

```bash
# Command, with all secrets and public/private keys removed
```

## Expected behavior

<!-- What should have happened? -->

## Actual behavior

<!-- What happened instead? Include the error and relevant redacted log excerpt. -->

## Impact and recovery

<!-- Did this affect SSH access, firewall rules, systemd, or existing files?
     Note any workaround used and the backup directory, if relevant. -->

## Checklist

- [ ] I reproduced this on a supported distro and current project version.
- [ ] I removed credentials, tokens, private keys, and personal/session data.
- [ ] This is not a vulnerability requiring a private security advisory.

[security-doc]: https://github.com/ottomate-it/hermes-otto-config/blob/main/docs/SECURITY.md
