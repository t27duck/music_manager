# All builds run inside containers so the host needs only Docker.
UID := $(shell id -u)
GID := $(shell id -g)
CACHE ?= $(HOME)/.cache/music-manager-build
DIST := dist

UBUNTU_IMAGE := music-manager-ubuntu
ARCH_IMAGE := music-manager-arch

# HOME itself ends up root-owned (Docker creates it for the npm mount), so anything that
# caches under ~/.cache (the Tauri CLI's GStreamer plugin download for .deb bundles) gets
# its own writable XDG_CACHE_HOME.
DOCKER_UBUNTU = docker run --rm -u $(UID):$(GID) -e HOME=/tmp/home -e XDG_CACHE_HOME=/tmp/cache \
	-v $(CURDIR):/src -v $(CACHE)/cargo:/usr/local/cargo/registry \
	-v $(CACHE)/npm:/tmp/home/.npm -v $(CACHE)/xdg:/tmp/cache $(UBUNTU_IMAGE)

.PHONY: help images image-ubuntu image-arch deps check test test-ui deb arch package bump version-check clean

help:
	@echo "make images   - build the Ubuntu and Arch build containers"
	@echo "make check    - cargo check + svelte-check (Ubuntu container)"
	@echo "make test     - run Rust unit tests (Ubuntu container)"
	@echo "make test-ui  - headless UI tests on the host (needs Chromium)"
	@echo "make deb      - build the .deb into $(DIST)/"
	@echo "make arch     - build the Arch .pkg.tar.zst into $(DIST)/"
	@echo "make package  - build both packages"
	@echo "make bump VERSION=X.Y.Z - set the app version in every file"
	@echo "make version-check      - check every file has the same version"

images: image-ubuntu image-arch

image-ubuntu:
	docker build -t $(UBUNTU_IMAGE) -f docker/Dockerfile.ubuntu docker

image-arch:
	docker build -t $(ARCH_IMAGE) -f docker/Dockerfile.arch docker

$(CACHE)/xdg:
	mkdir -p $(CACHE)/cargo $(CACHE)/npm $(CACHE)/xdg

deps: | $(CACHE)/xdg
	$(DOCKER_UBUNTU) npm ci

check: deps
	$(DOCKER_UBUNTU) sh -c "npm run check && cd src-tauri && cargo check --all-targets && cargo clippy --all-targets -- -D warnings && cargo fmt --check"

test: | $(CACHE)/xdg
	$(DOCKER_UBUNTU) sh -c "cd src-tauri && cargo test"

test-ui: deps
	npm run test:ui

deb: deps
	$(DOCKER_UBUNTU) npm run tauri build -- --bundles deb
	mkdir -p $(DIST)
	cp src-tauri/target/release/bundle/deb/*.deb $(DIST)/

arch: | $(CACHE)/xdg
	mkdir -p $(DIST)
	git archive --format=tar.gz --prefix=music-manager/ -o $(DIST)/music-manager-src.tar.gz HEAD
	docker run --rm -v $(CURDIR)/packaging/arch/PKGBUILD:/in/PKGBUILD:ro \
		-v $(CURDIR)/$(DIST):/out $(ARCH_IMAGE) sh -c '\
		cp /in/PKGBUILD /out/music-manager-src.tar.gz . && \
		makepkg -f --noconfirm && \
		sudo cp *.pkg.tar.zst /out/ && sudo chown $(UID):$(GID) /out/*.pkg.tar.zst'
	rm -f $(DIST)/music-manager-src.tar.gz

package: deb arch

bump:
	@[ -n "$(VERSION)" ] || { echo "usage: make bump VERSION=X.Y.Z"; exit 1; }
	scripts/version.sh bump $(VERSION)

version-check:
	scripts/version.sh check

clean:
	rm -rf $(DIST) build node_modules src-tauri/target
