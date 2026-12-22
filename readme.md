# SWALI - VSCP firmware for switches and lights

https://www.vscp.org
https://www.home-assistant.io

## Scope
The firmwares presented in this project are alternatives to the default
firmware by the vendor of the Paris and Beijing modules.

This firmware follows VSCP4HASS, https://www.github.com/mzanders/vscp4hass.

## Projects
SWALI consists of these projects:
   - prj/bootloader_PIC18F2580: CAN bootloader
   - prj/beijing: 10 switch input module
   - prj/paris: 7 light output module
   - host/canload: Python firmware loader, using python-CAN
   - host/swali_config: Python script to configure the modules, using a remote
     connection to uvscpd/vscpd.

## Building and flashing in a container
`container/` holds a Podman image with the toolchain the projects use
(XC8 v1.34, MPLAB X v5.25 with MPASM and IPE), installed at the paths the
MPLAB-generated Makefiles expect. `container/run.sh` builds the image on first
use, then runs a command in it with the repository mounted:

    container/run.sh make -C prj/bootloader_PIC18F2580
    container/run.sh make -C prj/beijing
    container/run.sh make -C prj/paris
    container/run.sh ./write_outputs.sh

To flash with an MPLAB ICD 3 (`-W5.0` powers the target from the ICD3):

    container/run.sh swali-flash prj/beijing/dist/default/production/beijing.production.hex [-W5.0]

The container runs rootless, so the host must give your user access to the
ICD3. Install the udev rule once (your user must be in the `plugdev` group):

    sudo cp container/99-microchip-icd3.rules /etc/udev/rules.d/
    sudo udevadm control --reload && sudo udevadm trigger

The MPLAB X IDE runs from the container too, on your X11/XWayland display;
open the projects under `/work/prj`. Its settings are kept in
`~/.local/share/swali-container/home`.

    container/run.sh mplab_ide

After changing a project's settings outside the IDE, regenerate its
Makefiles with `container/run.sh prjMakefilesGenerator.sh prj/<project>`.
