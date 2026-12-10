[Features]
- `make testflight` takes the vm type, network and disk type from
  `TESTFLIGHT_VM_TYPE`, `TESTFLIGHT_NETWORK` and `TESTFLIGHT_DISK_TYPE`
  when set, and reads the default cloud config only for the ones left
  unset. A director that has only named cloud configs can now run
  testflight.

[BugFixes]
- Testflight fetched a missing jammy stemcell as
  `<family>-ubuntu-jammy`, which bosh.io does not serve (404). It now
  asks for `<family>-ubuntu-jammy-go_agent`, the name bosh.io uses for
  jammy in every family. Noble and resolute are unchanged.
