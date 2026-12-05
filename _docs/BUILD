load("@envoy_toolshed//sphinx:sphinx.bzl", "sphinx_generated_sources", "sphinx_sources", "sphinx_sources_tar")
load("@rules_shell//shell:sh_test.bzl", "sh_test")

licenses(["notice"])  # Apache 2

# The docs as sources for Sphinx (`@envoy_toolshed//sphinx:sphinx.bzl`), at the paths that they
# have in the tarball (`//:docs`), which nothing is archived for.
#
# These are in a package of their own so that `//:docs` can still be used without a version of
# `envoy_toolshed` that has the rules.

sphinx_generated_sources(
    name = "rst",
    srcs = ["//:docs_rst"],
    args = ["$(locations //:docs_rst)"],
    prefix = "start/sandboxes",
    tool = "//:docs_rst_tool",
)

sphinx_sources(
    name = "include",
    srcs = ["//:files"],
    prefix = "start/sandboxes/_include",
    strip_prefix = "/",
)

# TODO(phlax): provide the sources from these, rather than tarballs of them
sphinx_sources(
    name = "external",
    archives = [
        "@envoy-example-filter-cc//:includes",
        "@envoy-example-wasm-cc//:includes",
    ],
    prefix = "start/sandboxes",
)

sphinx_sources(
    name = "sources",
    visibility = ["//visibility:public"],
    deps = [
        ":external",
        ":include",
        ":rst",
    ],
)

sphinx_sources_tar(
    name = "sources_tar",
    srcs = [":sources"],
    out = "sources.tar",
)

sh_test(
    name = "sources_test",
    size = "small",
    srcs = ["sources_test.sh"],
    data = [
        ":sources_tar",
        "//:docs",
    ],
    env = {
        "DOCS": "$(rootpath //:docs)",
        "DOCS_SOURCES": "$(rootpath :sources_tar)",
    },
)
