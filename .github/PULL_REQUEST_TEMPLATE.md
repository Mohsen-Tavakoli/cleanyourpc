## Summary
<!-- Describe what this PR adds or fixes (e.g., new OEM catalog entries, tested PC profile, bug fix). -->

## Checklist
- [ ] I ran `python3 tools/cleanyourpc.py validate` and it passed cleanly.
- [ ] I ran `python3 -m unittest discover -s tests -v` and all tests passed.
- [ ] **Safety:** No changes weaken `catalog/protected.json` or disable OS core, antivirus, GameInput controllers, or OEM hardware/fan/Fn drivers.
- [ ] **Reversibility:** Every new change is user-selected, backed up before applying, and reversible via `tools/restore.ps1`.
- [ ] **Privacy:** Stripped all personal usernames, SIDs, local paths, LAN IPs, MAC addresses, and serial numbers.
