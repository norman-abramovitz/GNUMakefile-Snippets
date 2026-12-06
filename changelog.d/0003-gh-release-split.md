[Features]
- `gh-release.mk`: the GitHub release verbs (`tag`, `publish`,
  `unpublish`, `untag`) moved out of `go-release.mk` into their own
  snippet, so a repo that does not build Go can release with them.
  `go-release.mk` includes it from beside itself and stops with a
  "vendor both" error when it is missing: consumers of `go-release.mk`
  vendor `gh-release.mk` too. Settings and behavior are unchanged.
