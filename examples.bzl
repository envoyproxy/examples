load("@bazel_skylib//rules:common_settings.bzl", "BuildSettingInfo")
load("@rules_shell//shell:sh_test.bzl", "sh_test")

def _example_name(f):
    workspace = f.owner.workspace_name
    if "envoy-example-" in workspace:
        return workspace.split("envoy-example-", 1)[1].split("~", 1)[0].split("+", 1)[0]
    return f.owner.name.split("/")[0]

def _example_files_impl(ctx):
    excluded = ctx.attr._exclude[BuildSettingInfo].value
    return [DefaultInfo(files = depset([
        f
        for f in ctx.files.srcs
        if _example_name(f) not in excluded
    ]))]

example_files = rule(
    implementation = _example_files_impl,
    attrs = {
        "srcs": attr.label_list(allow_files = True),
        "_exclude": attr.label(default = Label("//:exclude")),
    },
)

def _envoy_settings_impl(ctx):
    out = ctx.actions.declare_file("%s.env" % ctx.label.name)
    ctx.actions.write(
        out,
        "ENVOY_VERSION=%s\nENVOY_IMAGE_ID=%s\n" % (
            ctx.attr._version[BuildSettingInfo].value,
            ctx.attr._image_id[BuildSettingInfo].value,
        ),
    )
    return [DefaultInfo(files = depset([out]))]

envoy_settings = rule(
    implementation = _envoy_settings_impl,
    attrs = {
        "_version": attr.label(default = Label("//:envoy-version")),
        "_image_id": attr.label(default = Label("//:envoy-image-id")),
    },
)

def envoy_example(name, shared = ":shared_files", common_fun = ":verify-common.sh"):
    native.filegroup(
        name = "%s_files" % name,
        srcs = native.glob(
            ["%s/**/*" % name],
            exclude = [
                "%s/**/node_modules/**" % name,
                "%s/**/dist/**" % name,
                "%s/**/target/**" % name,
            ],
        ),
    )

    native.genrule(
        name = "%s_dir" % name,
        outs = ["%s_dir.tar" % name],
        cmd = """
        read -ra SHARED_PATHS <<< "$(locations %s)"
        SHARED_DIR=$$(echo $${SHARED_PATHS[0]} | cut -d/ -f1)
        # This is a bit hacky and may not work in all bazel situations, but works for now
        if [[ $$SHARED_DIR == "external" ]]; then
            SHARED_DIR=$$(echo $${SHARED_PATHS[0]} | cut -d/ -f-3)
        fi
        EXAMPLE=%s
        read -ra EXAMPLE_PATHS <<< "$(locations %s_files)"
        EXAMPLE_DIR=$$(echo $${EXAMPLE_PATHS[0]} | cut -d/ -f1)
        # This is a bit hacky and may not work in all bazel situations, but works for now
        if [[ $$EXAMPLE_DIR == "external" ]]; then
            EXAMPLE_DIR=$$(echo $$EXAMPLE_PATHS | cut -d/ -f-3)
        fi
        TARGET_DIR=$$(dirname $$EXAMPLE_DIR)
        tar chf $@ -C $$TARGET_DIR --exclude="$$(basename "$@")" .
        """ % (shared, name, name),
        tools = [
            common_fun,
            shared,
            "%s_files" % name,
        ],
    )

def envoy_examples(examples):
    native.filegroup(
        name = "shared_files",
        srcs = native.glob(
            ["_shared/**/*"],
            exclude = [
                "**/*~",
                "**/.*",
                "**/#*",
                ".*/**/*",
            ],
        ),
    )

    for example in examples:
        envoy_example(name = example, shared = ":shared_files")
        native.config_setting(
            name = "%s_excluded" % example,
            flag_values = {"//:exclude": example},
        )
        sh_test(
            name = "%s_result" % example,
            srcs = [":verify_example.sh"],
            args = [
                example,
                "$(location :%s_dir)" % example,
                "$(rootpath _tools/check_port_manifests.sh)",
                "$(rootpath :envoy_settings)",
            ],
            data = [
                ":%s_dir" % example,
                ":envoy_settings",
                "_tools/check_port_manifests.sh",
            ],
            env = {"BUILDX_BAKE_ENTITLEMENTS_FS": "0"},
            # Run on the host, where Docker is, but let a pass be cached (also
            # remotely, which `local` would prevent) so that an example is only
            # verified again when it, or the Envoy image, has changed.
            tags = ["requires-docker", "no-sandbox", "no-remote-exec"],
            size = "large",
            timeout = "long",
            target_compatible_with = select({
                ":%s_excluded" % example: ["@platforms//:incompatible"],
                "//conditions:default": [],
            }),
        )

    native.test_suite(
        name = "verify_examples",
        tests = [":%s_result" % example for example in examples],
    )
