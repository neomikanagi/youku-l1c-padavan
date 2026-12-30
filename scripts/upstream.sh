# Sourced. One place for the two upstreams this repository follows.
export UPSTREAM_REPO=https://github.com/nilabsent/padavan-ng.git
export UPSTREAM_BRANCH=master
export SINGBOX_REPO=SagerNet/sing-box

upstream_head() { git ls-remote "$UPSTREAM_REPO" "refs/heads/$UPSTREAM_BRANCH" | cut -f1; }

# Newest stable sing-box, without the "v". Tags, not the API: no rate limit.
singbox_latest() {
    git ls-remote --tags --refs "https://github.com/$SINGBOX_REPO.git" 'v*' \
        | sed -nE 's|.*refs/tags/v([0-9]+\.[0-9]+\.[0-9]+)$|\1|p' | sort -V | tail -n 1
}
