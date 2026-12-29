# docker-basalt

Prebuilt Docker images of [Basalt](https://github.com/jesdga95/basalt), a local LLM
inference engine for NVIDIA Blackwell GPUs, **with all current engines built in**, updated
automatically when upstream publishes a release.

## Origin

This repository started from
[mmontes11/docker-basalt](https://github.com/mmontes11/docker-basalt) by
mmontes11, whose Git history it keeps. It is not a GitHub fork and evolves
independently: the automation was rewritten to publish prebuilt images with all
current engines.

This is an unofficial packaging, not affiliated with the Basalt project.

## Requirements

- NVIDIA Blackwell GPU (compute capability 12.0, `sm_120`), x86-64 only
- NVIDIA driver R580 or newer
- [NVIDIA Container Toolkit](https://docs.nvidia.com/datacenter/cloud-native/container-toolkit/latest/install-guide.html)

## Images

| Tag | Meaning |
| --- | --- |
| `ghcr.io/containers4llmengines/basalt:latest` | latest upstream release |
| `ghcr.io/containers4llmengines/basalt:vX.Y` | latest patch of a minor series |
| `ghcr.io/containers4llmengines/basalt:vX.Y.Z` (or `X.Y.Z`) | one upstream release |

A release tag is rebuilt when the packaging changes (base image, `hf` CLI,
Dockerfile). Pin a digest (`image@sha256:...`) if you need immutability.

## Engines

The images are built with `BASALT_MODELS=all`: every engine upstream has not
deprecated, new ones included. For v0.12.0: `qwen4exp`, `deepseek41`, `qwen35`,
`hy4flash`, `inkling2`, `ernie55`, `gemma4`, `glm5next`, `mistral5`,
`museglimmer`. The deprecated `qwen35moe` is left out; build the image yourself
with an explicit list if you need it.

The images contain no model weights; each model has its own license.

## Running

```bash
docker run -d \
  --name basalt \
  --gpus all \
  -v "$PWD/config:/config:ro" \
  -v "$PWD/data:/data" \
  -v "$PWD/models:/models" \
  -p 8080:8080 \
  ghcr.io/containers4llmengines/basalt:latest \
  serve --host 0.0.0.0 --config /config/basalt_config.json
```

- The entrypoint is `basalt`; give the subcommand and its flags at run time.
- The container runs as uid/gid 1000: `data` (and `models`, to download into it)
  must be writable by that user.
- `/data` is `HOME`. Point the config's `totals-file` there, since `/config` is
  read-only.
- `/models` holds the `.basalt` model packs; the config names them by that path.
  The `hf` CLI is in the image to download them.

### Salty, the console assistant

The images include the documentation that Salty, the assistant of the web console,
needs: switch him on under the chat box. He runs on the loaded model, which must
be able to call tools.

He can propose configuration changes. Saving them needs a writable config: mount
`config` without `:ro`, writable by uid 1000. In that case set `--api-key`, since
without it anyone on your private network can change the configuration from the
page.

The server speaks the OpenAI and Anthropic APIs. See the
[upstream documentation](https://github.com/jesdga95/basalt) for configuration.

## Building it yourself

No GPU is needed to build.

```bash
docker build --build-arg BASALT_VERSION=0.12.0 -t basalt .
```

| Build argument | Default | Meaning |
| --- | --- | --- |
| `BASALT_VERSION` | required | upstream release, without the `v` |
| `BASALT_COMMIT` | empty | fail unless the tag points to this commit |
| `BASALT_MODELS` | `all` | `all`, or a list such as `"mistral5;gemma4"` |

## Automation

`.github/workflows/build.yml` checks every 6 hours for the latest upstream release
and builds it if `vX.Y.Z` is not in the registry yet. Nothing is committed to the
repository. It can also be run by hand (*Actions → Build and publish → Run
workflow*) with a given `version`, or with `force` to rebuild.

GitHub disables scheduled workflows of a public repository after 60 days without
activity; re-enable it in the *Actions* tab if that happens.

## Supply chain

The build compiles and installs third-party code, so it is treated as untrusted:

- The job that builds has a read-only token, no secrets and no registry login.
  The job that can publish only loads the image and pushes it.
- No personal access token, deploy key or third-party GitHub App: only the
  short-lived `GITHUB_TOKEN`.
- Only GitHub's own actions, pinned by commit SHA. No build cache.
- Base images are pinned by digest, the `hf` CLI dependencies by hash.
  Dependabot proposes updates after 7 days; nothing is merged automatically.

This protects the repository and the GitHub account. **It does not protect users
of the image against a compromised upstream**: new releases are built and
published without review.

### Repository settings

These cannot be set from files. Use an organization that holds only this project.

- *Settings → Actions → General*: allow only actions created by GitHub, require
  pinning to a full commit SHA, set workflow permissions to **read** only, do not
  allow Actions to create or approve pull requests, require approval for workflows
  from all outside contributors.
- *Settings → Rules*: protect `main` (pull request required, no force push).
- Add no Actions secrets, and no self-hosted runner.
- Enable two-factor authentication for every member.
- After the first publication, set the `basalt` package visibility to public.

## License

Apache-2.0 (see `LICENSE`) for the packaging. Basalt is MIT licensed; its license
and third-party notices are in `/opt/basalt`.
