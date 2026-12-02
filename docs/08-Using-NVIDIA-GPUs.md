## Using NVIDIA GPUs

The SDK has host-side support for the proprietary NVIDIA driver through the
NVIDIA Container Toolkit and CDI (Container Device Interface). The steps below
describe the existing SDK scripts. The WPE workarounds and limitations are reports
from [issue #4](https://github.com/Igalia/webkit-container-sdk/issues/4), rather than
a guarantee that every driver and WebKit version works together.

### Host prerequisites

First complete the [host prerequisites](../README.md#prerequisites), install the
proprietary NVIDIA driver on the host, and check that the host's `nvidia-smi` works.
Use NVIDIA Container Toolkit 1.15 or later on the host, providing `nvidia-ctk`.
The SDK rejects known broken older toolkit versions (see
[issue #72](https://github.com/Igalia/webkit-container-sdk/issues/72)).

After registering the SDK with your host shell as described in the
[Quickstart guide](../README.md#quickstart-guide), you can run its setup helper:

```sh
wkdev-setup-nvidia-gpu-for-container
```

On Ubuntu and Fedora, this helper configures NVIDIA's package repository and
installs `nvidia-container-toolkit-base`, the package used by the SDK to generate
CDI specifications. On other distributions, install `nvidia-container-toolkit`
or its `nvidia-container-toolkit-base` package through your host's package setup
before running the helper. The helper does not install the proprietary GPU driver.

Verify the host tools before creating the container:

```sh
nvidia-smi
nvidia-ctk --version
```

The helper generates `/etc/cdi/nvidia.yaml` using
`sudo nvidia-ctk cdi generate --output /etc/cdi/nvidia.yaml` and makes it readable
with mode `644`. If that file already exists, the helper skips setup. The SDK
specifically checks this path; a CDI specification in another directory alone
does not satisfy its check.

If the host GPU configuration changes, regenerate this specification
to reflect the new configuration:

```sh
sudo nvidia-ctk cdi generate --output /etc/cdi/nvidia.yaml
sudo chmod 644 /etc/cdi/nvidia.yaml
```

### How the SDK enables NVIDIA support

`wkdev-create` detects NVIDIA support by checking for loaded kernel modules whose
names start with `nvidia`, an available `nvidia-smi`, and a successful invocation
of that command. When detected, it:

* Runs `wkdev-setup-nvidia-gpu-for-container` if `/etc/cdi/nvidia.yaml` is missing.
  Setup failures are logged, but do not stop container creation. Check the output
  for `Script failed, please investigate.` if NVIDIA integration is unavailable.
* Enables GPU profiling by creating `/etc/modprobe.d/nvidia-gpu-profiling.conf`
  with `NVreg_RestrictProfilingToAdminUsers=0` if the file is missing. It then
  attempts to rebuild the host initramfs and asks for a reboot. This changes a
  host driver setting and may require administrator access.
* Adds `--device nvidia.com/gpu=all` to `podman create` when the NVIDIA detection
  checks succeed and `/etc/cdi/nvidia.yaml` exists. Device and driver integration
  is delegated to the toolkit's CDI specification.

Independently of NVIDIA detection, container creation shares `/dev` and adds
`--device /dev/dri` when that directory exists. The image includes
`libnvidia-egl-wayland1` for NVIDIA/EGL/Wayland integration.

Create and enter the container using the Quickstart guide. If you installed the
toolkit after creating a container, recreate it so that the CDI device argument
can be added. For the default container and home directory:

```sh
wkdev-create --rm --name wkdev --home "${HOME}/wkdev-home"
wkdev-enter --name wkdev
```

As with an [SDK update](../README.md#update-guide), recreating a container removes
changes outside its mounted home directory. Use your original `--name`, `--home`
and other creation options if they differ from the defaults.

Inside the container, run `nvidia-smi` to check driver/device visibility. This
does not by itself verify that WPE can allocate GBM buffers or render a page.

### Running MiniBrowser with WPE

In issue #4, users of the proprietary driver reported errors such as:

```text
KMS: DRM_IOCTL_MODE_CREATE_DUMB failed: Permission denied
Failed to create GBM buffer of size 1024x768: Permission denied
```

`fujii` reported that setting `GBM_BACKENDS_PATH=/usr/lib64/gbm` inside the
container worked around these errors. `ajdelcimmuto` reported installing the host
toolkit, recreating the container, and setting `GBM_BACKENDS_PATH=/usr/lib/gbm`.
These are reported paths, not universal defaults. Locate the backend inside your
container before choosing a directory:

```sh
find /usr -name nvidia-drm_gbm.so -print 2>/dev/null
```

From your WebKit checkout inside the container, use the directory containing
that backend, for example:

```sh
GBM_BACKENDS_PATH=/usr/lib/gbm ./Tools/Scripts/run-minibrowser --wpe https://browserbench.org/MotionMark1.2/
```

For a persistent setting with zsh, add the corresponding export to the container's
`~/.zprofile` (the host's `~/wkdev-home/.zprofile` with the default home mapping):

```sh
export GBM_BACKENDS_PATH=/usr/lib64/gbm
```

Use your container shell's login configuration if you use another shell, and
start a new container shell after changing it. The SDK does not set this variable,
and `wkdev-enter` does not automatically forward it from the host.

### Known limitations reported in issue #4

* In the original report, `nikolaszimmermann` noted that `nvidia-smi`, NVIDIA
  Nsight Systems, and cog/MiniBrowser with the old WPE API worked, while the new
  WPE API was blocked by an upstream GBM-in-container problem involving a missing
  `nvidia-drm_gbm.so`. This describes that report, not a verified status for current
  drivers. Setting a search path cannot provide a missing backend. A similar
  Debian failure reported by `bertogg` was not resolved by setting the path.
* `fujii` reported layout-test timeouts when running multiple WebKitTestRunner
  processes with the proprietary driver. Limiting the number of child processes
  to four worked around that problem:

  ```sh
  ./Tools/Scripts/run-webkit-tests --wpe --release --child-processes=4
  ```

  The same user reported that switching the host to the nouveau driver avoided
  the parallel-test problem. This is an alternative reported configuration, not
  a requirement for using the SDK.

When reporting a failure, include the host driver and toolkit versions, the SDK
version, the WebKit revision, the backend path used, and the command and error
output. This helps distinguish device visibility from GBM or test-runner failures.
