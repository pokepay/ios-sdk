.PHONY: all
all: docs

.PHONY: docs
docs:
	mume html docs/tutorial.md

VERSION     := $(shell sed -n 's/.*SDKVersion: String = "\(.*\)".*/\1/p' Sources/Pokepay/SDKVersion.swift)
POD_VERSION := $(shell sed -n 's/^[[:space:]]*s\.version[[:space:]]*=[[:space:]]*"\([^"]*\)".*/\1/p' Pokepay.podspec)

# A release is a git tag. CocoaPods Trunk became read-only on 2026-12-02, so the
# podspec is no longer published there; SwiftPM resolves straight from the tag.
# The tag IS the release and it is live the moment it is pushed, so a botched
# release gets a new patch version -- never a moved tag.
# See docs/swiftpm-migration.md.
.PHONY: release
release:
	@test -n "$(VERSION)" \
	  || { echo "could not read the version from Sources/Pokepay/SDKVersion.swift"; exit 1; }
	@test "$(VERSION)" = "$(POD_VERSION)" \
	  || { echo "version mismatch: SDKVersion.swift=$(VERSION), podspec=$(POD_VERSION)"; exit 1; }
	@test -z "$$(git status --porcelain --untracked-files=no)" \
	  || { echo "working tree has uncommitted changes"; exit 1; }
	@git fetch origin --tags --quiet
	@! git rev-parse -q --verify "refs/tags/$(VERSION)" >/dev/null \
	  || { echo "tag $(VERSION) already exists -- bump the version instead"; exit 1; }
	@test "$$(git rev-parse HEAD)" = "$$(git rev-parse origin/master)" \
	  || { echo "HEAD is not at origin/master -- release from the merge commit"; exit 1; }
	git tag -a "$(VERSION)" -m "Release $(VERSION)"
	git push origin "$(VERSION)"
	gh release create "$(VERSION)" --title "$(VERSION)" --generate-notes
