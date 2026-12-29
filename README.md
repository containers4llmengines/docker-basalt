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

## Docker Compose

A ready-to-use setup is in [`compose/`](compose): the server, plus a one-off
service to download models. You need Docker with the Compose plugin and the
NVIDIA Container Toolkit.

**1. Get the files**

```bash
git clone https://github.com/containers4llmengines/docker-basalt.git
cp -r docker-basalt/compose ~/basalt && cd ~/basalt
cp .env.example .env
```

**2. Create the folders and an API key.** The container runs as uid 1000, which
must be able to write to `models` and read the key.

```bash
mkdir -p models secrets
openssl rand -hex 32 > secrets/api_key
sudo chown -R 1000:1000 models secrets
sudo chmod 600 secrets/api_key
```

**3. Download a model**

```bash
docker compose run --rm download jesdga/Qwen4-35B-A3B-Basalt Qwen4-35B-A3B-NVFP4.basalt
```

**4. Start**

```bash
docker compose up -d
docker compose logs -f basalt
```

The web console is at <http://127.0.0.1:8080>. Clients use the key from
`sudo cat secrets/api_key`, for example:

```bash
curl http://127.0.0.1:8080/v1/models \
  -H "Authorization: Bearer $(sudo cat secrets/api_key)"
```

### Adding a model by hand

Basalt reads `.basalt` files. Ready-made ones are listed per model in the
[upstream model documentation](https://github.com/jesdga95/basalt/tree/main/docs/models).

**1. Put the file in `models/`.** You can copy a file you already have, or
download it with any tool. It only needs to be readable by uid 1000:

```bash
sudo cp /path/to/MyModel.basalt models/
sudo chmod 644 models/MyModel.basalt
```

To keep models elsewhere (another disk, a NAS), change the source of the
`/models` volume in both services, for example `- /mnt/ai/models:/models:ro`.

**2. Declare it in `config/basalt_config.json`,** with its path inside the
container. Add one entry per model:

```json
{
  "version": 2,
  "models": [
    { "alias": "qwen4", "model": "/models/Qwen4-35B-A3B-NVFP4.basalt", "gpu": 0, "kv": "int8" },
    { "alias": "mine", "model": "/models/MyModel.basalt", "gpu": 0 }
  ],
  "server": { "port": 8080, "totals-file": "/data/totals.json" }
}
```

The accepted engine options (such as `kv` values) depend on the model.

**3. Restart:** `docker compose restart basalt`, then check the log. With several
models, one is loaded at a time: the `model` field of a request (the `alias`)
picks it.

**Other formats** (GGUF, safetensors) must be converted first. The converter is
in the image; the inputs it needs differ per model, so follow the upstream page
of yours. For a GGUF placed in `models/`:

```bash
docker compose run --rm --entrypoint /opt/basalt/.venv/bin/python download \
  /opt/basalt/tools/convert/convert.py \
  --gguf /models/MyModel.gguf --out /models/MyModel.basalt
```

Conversion inside the container has not been tested with this image.

### Settings

- **`.env`**: image tag, listen address, port, GPU.
- **`config/basalt_config.json`**: models and engine options
  ([upstream reference](https://github.com/jesdga95/basalt/blob/main/docs/configuration/index.md)).
  Restart after a change: `docker compose restart basalt`. To use another model,
  download it and change `model` and `alias`.
- **Network access**: set `BASALT_BIND=0.0.0.0` and keep the API key. The server
  accepts IP addresses and `localhost`; to reach it by a host name (LAN name or
  reverse proxy), add it to the `server` block:
  `"allowed-host": ["basalt.example.lan"]`.
- **Saving changes from the web console** (editor or Salty): remove `:ro` from
  the `config` volume and run `sudo chown -R 1000:1000 config`.
- **Several GPUs**: list them in `device_ids`; `gpu` in the config counts the
  GPUs visible inside the container, from 0.

### Updating

```bash
docker compose pull && docker compose up -d
```

With `BASALT_TAG=latest` this takes the newest upstream release. Set a `vX.Y.Z`
tag to choose when you upgrade, and read the
[upstream changelog](https://github.com/jesdga95/basalt/tree/main/docs/changelog)
first.

## Docker run

```bash
docker run -d \
  --name basalt \
  --gpus all \
  -v "$PWD/config:/config:ro" \
  -v "$PWD/data:/data" \
  -v "$PWD/models:/models" \
  -p 127.0.0.1:8080:8080 \
  ghcr.io/containers4llmengines/basalt:latest \
  serve --host 0.0.0.0 --config /config/basalt_config.json
```

- To serve your network, publish `-p 8080:8080` and add `--api-key KEY`.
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
