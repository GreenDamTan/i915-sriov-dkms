# Optional GCC precompiled headers

Use `I915_SRIOV_PCH=1` for a clean build when the build filesystem has
room for temporary precompiled headers. The default is off. The setting
changes compilation only. Module selection, debug flags and DKMS stripping
policy stay unchanged.

```sh
KDIR=/lib/modules/$(uname -r)/build
make -C "$KDIR" M="$PWD" -j2 I915_SRIOV_PCH=1 modules
make -C "$KDIR" M="$PWD" clean
```

For a local DKMS build, export `I915_SRIOV_PCH=1` in the environment of
`dkms build` or `dkms install` before compilation. Check `make.log` for
`PCH [M]` lines. An already installed module may skip compilation entirely.
Unset the variable or set it to `0` for an ordinary build.

## How it works

`drivers/gpu/drm/pch.mk` wraps selected i915 and Xe object compilations on
GCC kernels. The wrapper uses Bash, awk, sha256sum and flock. Host tools,
compat, kvmgt and the Xe shared display rule retain their original commands.
The source must start with a supported include after comments and blank
lines. The current groups use `drm/drm_print.h`, `drm/drm_managed.h` and
`linux/debugfs.h`. A prior macro definition or conditional disqualifies the
file. This preserves the order in which the source sees declarations.

Each driver builds its own `ipch/<group>/pch.h` and `pch.h.gch` under its
object directory. The group key covers the compiler command, common flags,
forced includes and first header. The wrapper restores `KBUILD_BASENAME`
from a per-object header after loading the PCH. `-fpch-deps` keeps the
transitive header dependencies visible to Kbuild. One compiler creates each
group under a lock and publishes the result by atomic rename. A failed PCH
build or rejected PCH compilation uses the original compiler command.

The next make invocation discards previous `.gch` files before compiling
eligible objects. A small incremental build can therefore spend more time
creating a PCH than it saves. `make clean` removes both `ipch/` directories
even when the option is omitted. Do not distribute the generated files.

## Clean build measurements

The comparison used two fresh source trees at the same path, first with
PCH off and then on. The Linux container had a two-CPU quota, a 2 GiB memory
limit, GCC 12.2, fnOS `6.18.18.c1274-trim` amd64 headers and `make -j2`.
The runs included conftest and module linking. They excluded package
installation and DKMS installation. Both skipped BTF because `vmlinux` was
unavailable. The filesystem page cache was not flushed between runs.

| Metric | Ordinary | PCH enabled |
| --- | ---: | ---: |
| Wall time | 201.93 s | 192.75 s |
| User CPU time | 348.21 s | 335.49 s |
| System CPU time | 42.99 s | 43.54 s |
| Maximum process RSS (`/usr/bin/time -v`) | 1,734,032 KiB | 1,734,112 KiB |
| Build tree after linking (`du -sk`) | 1,179,900 KiB | 1,469,884 KiB |

Six PCH groups served 113 compilations, including 64 for `drm_print.h`,
31 for `debugfs.h` and 18 for `drm_managed.h`. This pair of runs saved
9.18 seconds (4.5%) and used about 283 MiB more disk space. Maximum process
RSS does not measure aggregate container memory. Time savings can vary with
compiler, kernel configuration, storage and CPU contention.

Both builds produced `intel_sriov_compat.ko`, `i915.ko`, `kvmgt.ko` and
`xe.ko`. `Module.symvers` matched, as did the undefined symbols of i915
and Xe. The `.text` sections of compat and kvmgt matched byte for byte.
i915 and Xe showed instruction ordering differences, and two i915 functions
were each one byte shorter. No modules were loaded on hardware during this
test. A separate single-object check verified dependency tracking, the
ordinary compile path after forced PCH generation failure, and cache cleanup.
