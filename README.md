## WebKit Container SDK

Welcome to the WebKit Container SDK, the all-in-one SDK for WebKit GTK/WPE port development.

It provides a fully-equipped container image ready for WebKit development
as well as scripts to run the image using `podman`.

Once you entered the container, you can navigate to a WebKit checkout
and compile using `./Tools/Scripts/build-webkit [--gtk|--wpe]`, as usual.

There is extra documentation in the [**docs**](https://github.com/Igalia/webkit-container-sdk/tree/main/docs)
subdirectory for further information the SDK provides but the guide below will cover common usage.

### Prerequisites

The host-side dependencies are [`podman`](https://podman.io) and its rootless user namespace utilities (`uidmap` / `shadow-utils`). Install them through your distribution's
package manager before continuing with the Quickstart guide:

| Distribution                | Install command                              |
|-----------------------------|----------------------------------------------|
| Fedora                      | `sudo dnf install podman shadow-utils`       |
| Debian (sid) / Ubuntu 23.04+| `sudo apt install podman uidmap`             |
| Arch Linux                  | `sudo pacman -S podman shadow`               |
| openSUSE Tumbleweed         | `sudo zypper install podman shadow`          |

Verify the installation by running:

```sh
podman --version
podman run --rm hello-world
```

If both commands succeed, `podman` is ready to use and you can move on to the Quickstart guide.
Refer to [docs/00-Introduction.md](docs/00-Introduction.md) for further background and notes on
running the SDK rootless.

### Quickstart guide

1. Integrate the SDK with your shell environment.

Add the following to your shell configuration file (e.g. `~/.bashrc`, `~/.zprofile`, ...)
to ensure that the `${WKDEV_SDK}` environment variable points to the correct location
of your `webkit-container-sdk` Git checkout. It also extends the `${PATH}` to make the `wkdev-*` scripts
provided by this repository accessible without having to specify full paths in the shell.

```sh
source /absolute/path/to/your/Git/checkout/of/webkit-container-sdk/register-sdk-on-host.sh
```

Launch a new shell, or `source` your shell configuration files, to verify `${WKDEV_SDK}`
now works as intended -- pointing to your `webkit-container-sdk` checkout.

2. Create a new **wkdev** container for WebKit development

Execute the following command on your host system:

```sh
wkdev-create --create-home
```

This will create a container named **wkdev** by default or a custom one with `--name`
and it will create a new home directory for the SDK in `${HOME}/wkdev-home` by default
or a custom one with `--home`.

Within the container, the `${HOME}` directory is not equal to the host `${HOME}` directory:
`${HOME}/wkdev-home` (from host) is bind-mounted into the container as `/home/${USER}`.
This avoids pollution of files in your host `${HOME}` directory and for convenience
it's still exposed in the container, as `${HOST_HOME}`.

If you don't want to expose your host `${HOME}` directory, pass `--no-host-home` and share
only what you need, e.g. your WebKit checkout, which appears under the same path in the container:

```sh
wkdev-create --create-home --no-host-home --shared-dir "${HOME}/path/to/WebKit"
```

NOTE: `--create-home` is unrelated to your host `${HOME}` directory: it creates the separate home
directory for the container (`${HOME}/wkdev-home` by default), which is always needed, e.g. for shell
settings. You can omit it if that directory already exists.

To share several directories, pass `--shared-dir` multiple times. Do not pass `${HOME}` itself.

NOTE: Symbolic links in `--shared-dir` paths are resolved. If `${HOME}/WebKit` is a link to `/data/WebKit`,
the directory appears as `/data/WebKit` in the container, not as `${HOME}/WebKit`.

Things to be aware of when using `--no-host-home`:

- `${HOST_HOME}` is not set in the container.
- If `echo $SSH_AUTH_SOCK` on the host prints a path inside your home directory, the container cannot use
  the SSH keys loaded in your ssh-agent (e.g. for `git push`). Paths below `/run/user` keep working.
- Some directories are still shared, even if they are inside your home directory: the `webkit-container-sdk`
  checkout (as `/wkdev-sdk`), and `~/.config/dconf` and `~/.config/systemd/user`, if they exist, since the
  desktop and systemd integration depend on them.
- This is not a security sandbox: the container still has access to host services, such as the session
  bus and (if enabled) the Podman socket.

NOTE: `wkdev-create` will auto-detect the whole environment: X11, Wayland, PulseAudio, etc.
and eventually needs **root** permissions on the *host system* to perform first-time-run-only
initializations (such as allowing GPU profiling, by modifying `root`-owned config files, etc.)

3. Enter the new **wkdev** container

Execute the following command on your host system:

```
wkdev-enter --name wkdev
```

After a few seconds you enter the container shell.

4. Verify host system integration is working properly

You may optionally run the test script in the container, which tests various workloads:

```sh
wkdev-test-host-integration
```

5. Compile WPE WebKit

```sh
cd "${HOST_HOME}/path/to/your/WebKit/checkout"
./Tools/Scripts/build-webkit --wpe --release
```

If you created the container with `--no-host-home`, use the same path as on the host instead. The checkout
must be one of the directories you passed to `--shared-dir`, or be inside one of them.

To run tests / execute MiniBrowser, try;

```sh
./Tools/Scripts/run-webkit-tests --wpe --release fast/css # Full tests take a long time
./Tools/Scripts/run-minibrowser --wpe https://browserbench.org/MotionMark1.2/
```

You should expect at least 2 GB of RAM usage per core during the build.
If you have less RAM available, consider limiting the number of cores by setting the `NUMBER_OF_PROCESSORS` environment variable when executing `build-webkit`.

6. READY!


### Update guide

You should check, once in a while, if there is a new upstream version of the `wkdev-sdk` image available.

1. Use the `wkdev-update` tool.

Run `wkdev-update` and following the instructions to selectively update the base images of your local
containers. under the hood it deleted the old containers and re-creates them using the new base image
and your previous settings. **NOTE: Any changes to the container filesystem will VANISH.**. Modifications
to e.g. `/etc` config files in the container, manually installed packages, etc. will disappear. Only the
container home directory will stay untouched.

2. READY!


### Firstrun script

Since you will be regularly re-creating containers there is support for automatically running a script
after each container is created. You can do this by making a `.wkdev-firstrun` script in the directory
you specify as your SDK home (`${HOME}/wkdev-home` by default). This script runs as your user but has
permissions to use `sudo` for tasks such as installing packages. An example script:

```bash
#!/usr/bin/env bash
# This example is a bash script but it can be any executable file.

# Install extra applications like your favorite editor.
sudo apt-get install --yes micro

# The hostname is set to the name of the container so you could
# for example have a specific one where you always work on a library.
if [[ "$(hostname -s)" == "wkdev-foo" ]]; then
    jhbuild --no-interact build glib
fi
```
