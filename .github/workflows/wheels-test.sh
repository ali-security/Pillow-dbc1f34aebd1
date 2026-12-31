#!/bin/bash
set -e

if [[ "$OSTYPE" == "darwin"* ]]; then
    brew install fribidi
    export PKG_CONFIG_PATH="/usr/local/opt/openblas/lib/pkgconfig"
    if [ -f /opt/homebrew/lib/libfribidi.dylib ]; then
        sudo cp /opt/homebrew/lib/libfribidi.dylib /usr/local/lib
    fi
elif [ "${AUDITWHEEL_POLICY::9}" == "musllinux" ]; then
    apk add curl fribidi
else
    yum install -y fribidi
fi
if [ "${AUDITWHEEL_POLICY::9}" != "musllinux" ]; then
    python3 -m pip install numpy
fi

if [ ! -d "test-images-main" ]; then
    curl -fsSL -o pillow-test-images.zip https://github.com/python-pillow/test-images/archive/main.zip
    unzip pillow-test-images.zip
    mv test-images-main/* Tests/images
fi

# Seal: on macOS the full suite below runs against the built wheel, with the
# optional tools it uses when present, installed for this test step only.
# cibuildwheel builds the next wheel after this test, so nothing here may reach
# a path setup.py searches (Homebrew's prefix, /usr/local, /opt/local).
if [[ "$OSTYPE" == "darwin"* ]]; then
    # Ghostscript (EPS tests) and Netpbm (GIF _save_netpbm tests): Homebrew has no
    # Intel bottles, and bottles would land in Homebrew's prefix, so take the
    # conda-forge binaries into an isolated micromamba env under $HOME. Only gs,
    # ppmquant and ppmtogif are exposed, through wrapper scripts; the env's bin is
    # put on PATH inside the wrappers alone (for perl and the Netpbm programs
    # ppmquant/ppmtogif call), and its lib/include never reach any search path.
    SEAL_TOOLS=$HOME/seal-tools
    if [ ! -x "$SEAL_TOOLS/wrappers/ppmtogif" ]; then
        case "$(uname -m)" in
            arm64) MAMBA_PLATFORM=osx-arm64 ;;
            *) MAMBA_PLATFORM=osx-64 ;;
        esac
        mkdir -p "$SEAL_TOOLS/bin" "$SEAL_TOOLS/wrappers"
        curl -fsSL --retry 5 -o "$SEAL_TOOLS/bin/micromamba" \
            "https://github.com/mamba-org/micromamba-releases/releases/download/2.0.5-0/micromamba-$MAMBA_PLATFORM"
        chmod +x "$SEAL_TOOLS/bin/micromamba"
        MAMBA_ROOT_PREFIX="$SEAL_TOOLS/root" "$SEAL_TOOLS/bin/micromamba" create -y \
            -p "$SEAL_TOOLS/env" --override-channels -c conda-forge \
            ghostscript=10.08.0 netpbm=10.86.51
        for tool in gs ppmquant ppmtogif; do
            printf '#!/bin/sh\nPATH="%s/env/bin:$PATH" exec "%s/env/bin/%s" "$@"\n' \
                "$SEAL_TOOLS" "$SEAL_TOOLS" "$tool" > "$SEAL_TOOLS/wrappers/$tool"
            chmod +x "$SEAL_TOOLS/wrappers/$tool"
        done
    fi
    export PATH="$SEAL_TOOLS/wrappers:$PATH"
    echo "Ghostscript $(gs --version)"
    ppmquant --version 2>&1 | head -1
    ppmtogif --version 2>&1 | head -1

    # Polish locale for Tests/test_locale.py: macOS has pl_PL.ISO8859-2 but no
    # "polish" alias, and /usr/share/locale is read-only. libc reads locales from
    # $PATH_LOCALE, so mirror /usr/share/locale and add the alias there.
    if [ ! -e "$HOME/seal-locale/polish" ]; then
        mkdir -p "$HOME/seal-locale"
        for d in /usr/share/locale/*; do ln -sf "$d" "$HOME/seal-locale/"; done
        ln -sfn /usr/share/locale/pl_PL.ISO8859-2 "$HOME/seal-locale/polish"
    fi
    export PATH_LOCALE="$HOME/seal-locale"

    # X server for the xcb screen grab tests (the wheels bundle libxcb):
    # XQuartz's Xvfb. /opt/X11 is not on any path setup.py searches.
    if [ ! -x /opt/X11/bin/Xvfb ]; then
        curl -fsSL --retry 5 -o /tmp/XQuartz.pkg \
            https://github.com/XQuartz/XQuartz/releases/download/XQuartz-2.8.5/XQuartz-2.8.5.pkg
        sudo installer -pkg /tmp/XQuartz.pkg -target /
    fi
    if ! pgrep -x Xvfb > /dev/null; then
        nohup /opt/X11/bin/Xvfb :99 -screen 0 1024x768x24 > /tmp/xvfb.log 2>&1 &
        sleep 5
    fi
    export DISPLAY=:99

    # Optional Python test dependencies, binary wheels only, resolved through the
    # workflow's PyPI time machine: CFFI and PyQt6 on CPython; IPython everywhere
    # (pure Python). cffi is built into PyPy, and PyQt6 has no PyPy wheels.
    # ipython 8.13.0 is mis-tagged as 3.8-compatible but needs >=3.9; cap it on 3.8.
    python3 -m pip install --only-binary=:all: \
        "ipython<8.13; python_version < '3.9'" "ipython; python_version >= '3.9'"
    if [ "$(python3 -c 'import platform; print(platform.python_implementation())')" = "CPython" ]; then
        python3 -m pip install --only-binary=:all: cffi PyQt6
    fi
fi

# Runs tests
python3 selftest.py
python3 -m pytest Tests/check_wheel.py
# Seal: the manylinux/musllinux container legs and the Windows wheel legs run the
# wheel checks above only. The full suite runs on macOS here (x86_64 and arm64,
# against the built wheel), on Linux in test.yml (ubuntu-22.04 x86_64 and
# ubuntu-22.04-arm aarch64) and on Windows in test-windows.yml, each with the
# optional test dependencies installed.
if [[ "$OSTYPE" == "darwin"* ]]; then
    python3 -m pytest
fi
