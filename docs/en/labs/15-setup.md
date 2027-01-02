---
title: Setting Up the Environment
description: Three installation routes and every command: Yosys, nextpnr, OpenROAD, Verilator, KLayout, and the sky130 PDK, with a directory layout, a troubleshooting table, and a self-check script.
---

# Setting Up the Environment

The next two labs run real tools, so get the environment right first. The goal of this page is concrete: when you finish, you can type `yosys -V` and `openroad -version` in a terminal and see version strings, and `$PDK_ROOT` points at a real sky130 library tree. Setup is where most readers of a book like this give up, so the routes, the commands, and the troubleshooting are all spelled out.

<figure markdown>
  ![The open-source tool map](../assets/figures/fig-tools.svg)
  <figcaption markdown="1">This page installs exactly the tools in the diagram: five on the front end, six on the back end, three on the FPGA path.</figcaption>
</figure>

## 1. Three routes

| Route | Advantages | Cost | Who it suits |
| --- | --- | --- | --- |
| OSS CAD Suite prebuilt package (recommended) | One command installs yosys / nextpnr / openroad / verilator / klayout / gtkwave, with mutually compatible versions | Binary only, no source changes; `source` once per new terminal | 90% of readers, especially first-timers |
| OpenROAD-flow-scripts (ORFS) | Ships flow scripts and a PDK install path; one `make` runs a whole design | First build is slow and large on disk | Anyone who wants the ASIC flow working without hand-writing Tcl (the scripting language embedded in the tools) |
| Package manager / build from source | Full control, you can patch tools or use development branches | Many dependencies, version conflicts, builds can take an hour or more | People who plan to contribute upstream or must run on an old distro |

The commands in this handbook work on all three routes but are written for OSS CAD Suite. For the FPGA part alone, either of the first two is enough; Lab 1 (all the way down to a GDS layout) needs the second or third route, because it needs OpenROAD (the open-source ASIC placer and router) and a PDK.

## 2. System dependencies

Use Ubuntu 22.04 LTS or newer; Windows users get the same distribution through WSL2 (Windows Subsystem for Linux 2). Install build and runtime dependencies first:

```bash
sudo apt update
sudo apt install -y build-essential clang bison flex libreadline-dev gawk \
  tcl-dev libffi-dev git graphviz xdot pkg-config python3 zlib1g-dev \
  libboost-system-dev libboost-python-dev libboost-filesystem-dev
# the packages fall into four groups:
#   build-essential / clang / bison / flex  -> compilers and parser generators (needed to build Yosys)
#   libreadline-dev / tcl-dev / libffi-dev  -> command-line editing, Tcl scripting, external calls in Yosys
#   zlib1g-dev / libboost-*-dev             -> compression and base C++ libraries (OpenROAD, nextpnr)
#   graphviz / xdot / pkg-config / python3  -> netlist diagrams, library discovery, scripts
```

No error means success. If a line reports `Unable to locate package`, the distribution is probably too old: on releases after 22.04, `libboost-python-dev` may be named `libboost-python1.83-dev` or similar, so substitute what the package manager suggests.

## 3. OSS CAD Suite (recommended)

Download the archive for your platform from [YosysHQ/oss-cad-suite-build](https://github.com/YosysHQ/oss-cad-suite-build/releases); on Linux x86_64 the file is named like `oss-cad-suite-linux-x64-<date>.tgz`:

```bash
mkdir -p ~/eda/tools && cd ~/eda/tools
# put the downloaded archive in this directory, then extract it
# (you get an oss-cad-suite/ directory, a few GB in size)
tar -xzf oss-cad-suite-linux-x64-*.tgz

# activate: prepend the tool directory to PATH and set the Tcl/Python variables
source ~/eda/tools/oss-cad-suite/environment
# to make every new terminal do this automatically
echo 'source ~/eda/tools/oss-cad-suite/environment' >> ~/.bashrc
```

Now confirm versions one by one. If a command prints a version string, that tool is usable:

```bash
yosys -V              # expect: Yosys 0.4x or 0.5x (the number moves with releases)
nextpnr-ice40 --version   # expect: the nextpnr version plus the architectures it supports
openroad -version     # expect: OpenROAD v2.x or newer
verilator --version   # expect: Verilator 5.x
klayout -v            # expect: KLayout 0.2x
gtkwave --version     # expect: GTKWave 3.3.x (for waveforms)
```

## 4. The sky130 PDK

A PDK (process design kit) is the source of truth about the process for the back end: the LEF describes cell shapes and pin locations, Liberty describes timing and power, and the GDS describes geometry. The two mainstream open PDKs are sky130 (SkyWater's open 130 nm process) and gf180; this handbook uses sky130.

```bash
mkdir -p ~/eda/pdk && cd ~/eda/pdk

# option A: use the libraries packaged by open_pdks (several GB, be patient)
git clone --depth 1 https://github.com/google/skywater-pdk
# note: google/skywater-pdk is the source-library repository; turning it into the
# sky130A/ tree still requires an open_pdks build, and many distributions ship
# the built sky130A directory directly, which is equivalent for our purposes

# option B (recommended): let ORFS do it, it installs open_pdks and sky130 together
cd ~/eda/designs
git clone --depth 1 https://github.com/The-OpenROAD-Project/OpenROAD-flow-scripts
cd OpenROAD-flow-scripts
make pdk          # download and build the PDK; the first run takes a long time, rerun if interrupted
```

Set two environment variables and verify the directory layout:

```bash
export PDK_ROOT=$HOME/eda/pdk      # the directory that *contains* sky130A/
export PDK=sky130hd                # PDK flavour name; ORFS calls it the platform (sky130 high density)

# verify: all three directories below must exist
ls $PDK_ROOT/sky130A/libs.ref/sky130_fd_sc_hd/lib/   # expect: sky130_fd_sc_hd__tt_025C_1v80.lib and friends
ls $PDK_ROOT/sky130A/libs.ref/sky130_fd_sc_hd/lef/   # expect: sky130_fd_sc_hd.lef and __nom.tlef
ls $PDK_ROOT/sky130A/libs.ref/sky130_fd_sc_hd/gds/   # expect: one .gds per standard cell
```

!!! warning "Do not guess the PDK path convention"
    `PDK_ROOT` points one level **above** the files: the real paths look like `$PDK_ROOT/sky130A/libs.ref/...`. Most cannot-open-liberty errors come from pointing it inside `sky130A`, or at the root of the cloned repository. Also note that `PDK=sky130hd` is not the directory name `sky130A`: the first is ORFS's library variant, the second is open_pdks's output directory.

## 5. Directory layout

This handbook assumes everything lives under `~/eda/`, so the paths in every command can be copied verbatim:

```bash
tree -L 2 ~/eda
# expect something like the tree below (the level under tools and pdk depends on how you installed)
# ~/eda
# ├── tools
# │   └── oss-cad-suite
# ├── pdk
# │   ├── sky130A
# │   └── sky130B
# ├── designs
# │   └── OpenROAD-flow-scripts
# └── labs
#     └── and_or
```

Lab artifacts always go into `~/eda/labs/and_or/`, separate from tools and PDK, so that deleting and reinstalling a toolchain never takes your experiment record with it.

## 6. Troubleshooting

| Symptom | Cause | Fix |
| --- | --- | --- |
| `yosys: command not found` | `source environment` never ran, or a new terminal lost PATH | `source ~/eda/tools/oss-cad-suite/environment` again; make sure it is in `~/.bashrc` |
| `ImportError` or a python version clash | A conda or pyenv python shadows the one in oss-cad-suite | `source environment` first in a fresh terminal, avoid `conda activate` at the same time, and check where `which python3` points |
| `Error: cannot open liberty file` | `PDK_ROOT` unset or pointing at the wrong level | Confirm both ways: `echo $PDK_ROOT` and `ls $PDK_ROOT/sky130A` |
| OpenROAD gets killed (OOM, out of memory) | WSL2 defaults to about half the host memory ($M_{\max} \approx 0.5\,M_{\text{host}}$) and large designs use it all | Create `.wslconfig` in your Windows home with `[wsl2]` and `memory=16GB`, then `wsl --shutdown` and restart |
| `--gui` or KLayout (the open-source layout viewer and editor) opens no window | No graphics server | Windows 11 has WSLg out of the box; on Windows 10 install VcXsrv and `export DISPLAY=:0` |
| A source build complains about `libboost` | System library versions do not match what the tool wants | Prefer the prebuilt OSS CAD Suite; if you must build, follow the project README for the supported Ubuntu release |

!!! tip "Keep the environment in one file"
    Instead of remembering four `export` lines, create `~/eda/env.sh` containing `source ~/eda/tools/oss-cad-suite/environment`, `export PDK_ROOT=...`, and `export PDK=...`. Every new terminal then needs one line, `. ~/eda/env.sh`, and all commands in Labs 1 and 2 can be copied verbatim.

## 7. Self-check script

Paste the whole block into a terminal (or save it as `~/eda/check.sh` and run `bash ~/eda/check.sh`); it prints each tool version and finishes with OK:

```bash
#!/usr/bin/env bash
# EDA environment self-check: versions, PDK directory, then OK
set -u
echo "== tool versions =="
yosys -V                 || echo "  !! yosys missing"
nextpnr-ice40 --version  || echo "  !! nextpnr-ice40 missing"
openroad -version        || echo "  !! openroad missing"
verilator --version      || echo "  !! verilator missing"
iverilog -V 2>&1 | head -1 || echo "  !! iverilog missing"
klayout -v               || echo "  !! klayout missing"

echo "== PDK =="
echo "PDK_ROOT=${PDK_ROOT:-<unset>}"
if [ -d "${PDK_ROOT:-/nonexistent}/sky130A/libs.ref" ]; then
  echo "  sky130A library tree found"
else
  echo "  !! \$PDK_ROOT/sky130A/libs.ref not found"
fi

echo "== result =="
echo OK
```

If every line prints a version and the PDK section says it was found, you are cleared for the next lab. **Remember that `source environment` only affects the current terminal**: after opening a new window, the self-check reporting `command not found` is normal — source it again.

## Next

The environment is ready. Go to [5.2 Lab 1: four lines of RTL to GDS](16-lab-rtl2gds.md) and take that `and_or` all the way to a layout, and see exactly which files your machine produces.
