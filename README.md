# darwin-env

Docker image with the simulation environment for
[darwin](https://github.com/lucasnovoc/darwin), a tool for optimizing analog
circuits with evolutionary algorithms. darwin's GitLab CI uses it for the
tests that need a simulator.

```
ghcr.io/juliaazziz/darwin-env:main
```

## What's inside

| Component | Version |
|---|---|
| Ubuntu | 24.04 (linux/amd64) |
| ngspice | `ngspice-46`, built with OSDI support |
| OpenVAF-Reloaded | v24.0.2mob (build stage only, not in the image) |
| IHP SG13G2 open PDK | commit `f7aa209` (ngspice models and the standard-cell and I/O SPICE netlists) |
| Python | 3.12 venv in `/opt/venv` with numpy 2.3.1, matplotlib 3.10.3, pytest 9.2.0 |

The image sets `PDK_ROOT`, `PDK=ihp-sg13g2` and `SPICE_USERINIT_DIR`, and puts
ngspice and the venv on `PATH`. It runs as the `ubuntu` user.

## Older CPUs

The image has to run on CI machines without x86-64-v2 (no SSE4.2 or POPCNT), so:

- the PDK's Verilog-A models are compiled with `openvaf-r --target_cpu generic`
  instead of the default, which targets the build machine's CPU. This needs
  OpenVAF-Reloaded: the original OpenVAF 23.5.0 crashes on `--target_cpu`;
- numpy stays below 2.4, whose x86_64 wheels require x86-64-v2.

The workflow checks this by running the smoke test and numpy under QEMU
emulating a CPU without x86-64-v2 before it pushes the image.

## Tags

The workflow builds every push and pull request, and pushes the image on
pushes to `main` and on `v*` tags:

- `main`: the latest build of `main`
- `sha-<commit>`: a fixed build, for pinning
- `<version>`: from a `v*` tag, for example `v1.0.0` gives `1.0.0`

## License

Apache-2.0. The Dockerfile is adapted from darwin; see [NOTICE](NOTICE).
