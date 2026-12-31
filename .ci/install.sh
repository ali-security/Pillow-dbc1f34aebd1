#!/bin/bash

aptget_update()
{
    if [ ! -z $1 ]; then
        echo ""
        echo "Retrying apt-get update..."
        echo ""
    fi
    output=`sudo apt-get update 2>&1`
    echo "$output"
    if [[ $output == *[WE]:\ * ]]; then
        return 1
    fi
}
if [[ $(uname) != CYGWIN* ]]; then
    aptget_update || aptget_update retry || aptget_update retry
fi

set -e

if [[ $(uname) != CYGWIN* ]]; then
    sudo apt-get -qq install libfreetype6-dev liblcms2-dev python3-tk\
                             ghostscript libffi-dev libjpeg-turbo-progs libopenjp2-7-dev\
                             cmake meson imagemagick libharfbuzz-dev libfribidi-dev\
                             sway wl-clipboard libopenblas-dev
fi

python3 -m pip install --upgrade pip
python3 -m pip install --upgrade wheel
# TODO Update condition when cffi supports 3.13
if ! [[ "$GHA_PYTHON_VERSION" == "3.13" ]]; then PYTHONOPTIMIZE=0 python3 -m pip install cffi ; fi
python3 -m pip install coverage
python3 -m pip install defusedxml
python3 -m pip install olefile
python3 -m pip install -U pytest
python3 -m pip install -U pytest-cov
python3 -m pip install -U pytest-timeout
python3 -m pip install pyroma

if [[ $(uname) != CYGWIN* ]]; then
    # TODO Update condition when NumPy supports 3.13
    if ! [[ "$GHA_PYTHON_VERSION" == "3.13" ]]; then python3 -m pip install numpy ; fi

    # PyQt6 doesn't support PyPy3
    if [[ $GHA_PYTHON_VERSION == 3.* ]]; then
        sudo apt-get -qq install libegl1 libxcb-cursor0 libxcb-icccm4 libxcb-image0 libxcb-keysyms1 libxcb-randr0 libxcb-render-util0 libxcb-shape0 libxkbcommon-x11-0
        # Seal: PyQt6 publishes no Linux aarch64 wheels (6.6.1 at the 10.3.0
        # date); PySide6 does, and ImageQt supports both.
        if [[ $(uname -m) == aarch64 ]]; then
            # System libraries the PySide6 aarch64 wheel's Qt links (its ELF
            # NEEDED entries) that the ubuntu-22.04-arm image does not ship
            sudo apt-get -qq install libgl1 libegl1 libglib2.0-0 libfontconfig1 libfreetype6 \
                libxkbcommon0 libdbus-1-3 libdouble-conversion3 libbrotli1 libdrm2 \
                libx11-6 libx11-xcb1 libsm6 libice6 libwayland-client0 libwayland-cursor0 \
                libwayland-egl1 libwayland-server0 libxcb-render0 libxcb-shm0 libxcb-sync1 \
                libxcb-xfixes0 libxcb-xkb1
            python3 -m pip install pyside6-essentials
            python3 -c "from PySide6.QtGui import QImage, QPixmap; print('PySide6 QtGui import ok')"
        else
            python3 -m pip install pyqt6
        fi
    fi

    # Pyroma uses non-isolated build and fails with old setuptools
    if [[
        $GHA_PYTHON_VERSION == pypy3.9
        || $GHA_PYTHON_VERSION == 3.8
        || $GHA_PYTHON_VERSION == 3.9
    ]]; then
        # To match pyproject.toml
        python3 -m pip install "setuptools>=67.8"
    fi

    # webp
    pushd depends && ./install_webp.sh && popd

    # libimagequant
    pushd depends && ./install_imagequant.sh && popd

    # raqm
    pushd depends && ./install_raqm.sh && popd

    # extra test images
    pushd depends && ./install_extra_test_images.sh && popd
else
    cd depends && ./install_extra_test_images.sh && cd ..
fi
