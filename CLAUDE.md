# SWALI: notes for Claude

VSCP level 1 firmware for PIC18F2580 CAN modules (beijing: 10 switch inputs,
paris: 7 light outputs), a CAN bootloader, and Python host tools. See
`readme.md` for the project overview and the full container instructions.

## Building

XC8 is not installed on the host. Always build in the container:

    container/run.sh make -C prj/beijing
    container/run.sh make -C prj/paris
    container/run.sh make -C prj/bootloader_PIC18F2580

- The image `swali-xc8` (XC8 v1.34, MPLAB X v5.25) is normally already built.
  `run.sh` builds it on first use, which takes a long time.
- Pipe through `tail` and `make`'s exit status is lost: write the log to a file
  and check the status, or grep for `error:`.
- The build has many warnings already (mostly XC8 752, "conversion to shorter
  data type", plus all of `ecan.c`). To judge a change, compare warnings with a
  baseline build: count by file and message, ignore line numbers, and use the
  same `prj/` Makefiles.
- A `gcc -fsyntax-only` check works only for files that don't include `<xc.h>`
  (vscp/ and swali/ code). It's a quick sanity check, not a substitute for
  the XC8 build.
- Flashing (`swali-flash`, ICD3) and testing need hardware: don't claim
  something works on the device unless the user tested it.

## Layout

- `src/common/vscp/` VSCP protocol (`vscp.c`: protocol events, register map,
  send/receive)
- `src/common/swali/` channel logic: `swali_input.c` (switches),
  `swali_output.c` (lights, flashing, auto-off timer), `swali.c` (channel and
  page mapping, local loopback of sent events)
- `src/common/pic/` hardware: `ecan.c`/`can.c` CAN, `configuration.c` EEPROM
  mirror, `pic_swali.c` app callbacks (GUID, MDF, nickname, registers),
  `systick.c` 1 ms tick
- `src/beijing/`, `src/paris/` `main.c` (config fuses, pins, ISR) and
  `swali_config.h` (channel counts)
- `src/bootloader_pic18f2580/canio.asm` bootloader (MPASM)
- `host/swali_config/` configuration tool (talks to uvscpd/vscpd over TCP),
  `host/canload/` firmware loader (python-can)
- `doc/todo.md` open items from the December 2026 review: check it before
  starting on fixes

## Things to know

- **Line endings are mixed.** Most of `src/` is CRLF, some files are LF
  (`can.c`, `pic_swali.c`, ...). Keep each file's existing endings. The Edit
  tool preserves them; Python `open().write()` and similar rewrite them to LF.
  Run `file <path>` to check.
- **`ecan.c` is Microchip's ECAN library (AN878 v1.0)**, the same as the copy
  in the upstream vscp_firmware repo except for `#include <xc.h>`. Don't change
  it; put workarounds in `can.c`.
- **XC8 on PIC18:** `int` is 16 bits, the core is 8 bits, so 16-bit variables
  are not read or written atomically. Locals are statically allocated, and the
  return stack is in hardware.
- **`systick_service()` runs in the timer ISR**, so every callback registered
  with `systick_register()` (including `config_update()`) runs in interrupt
  context. Anything shared with the main loop must be `volatile`, and multi-byte
  values need `di()`/`ei()` around access.
- **Config persistence:** `config_data[256]` in RAM is mirrored to EEPROM in the
  background by `config_update()`: every changed byte is written, a few bytes
  per tick. Layout is in `pic_swali.h` (`CONFIG_BOOT` 0x00: 0xAA valid, 0xFF
  enter bootloader; `CONFIG_NICKNAME`; `CONFIG_UID`; swali channel config from
  `CONFIG_SWALI` 0x10). Changing `swali_*_config_t` changes the EEPROM layout;
  runtime state belongs in `swali_*_data_t`.
- **Events sent by a node are looped back to its own channels**
  (`swali_send_event()`), because the CAN controller doesn't receive its own
  frames. An output's auto-off TURN_OFF switches itself off that way.
- **Register pages are channels:** page N is channel N (inputs first, then
  outputs). Channel register maps are the `REG_*` defines at the top of
  `swali_input.c` and `swali_output.c`; keep `host/swali_config/channel.py` in
  sync when changing them.
- **Host tool constraints:** `host/swali_config` always sends 5-byte
  EXTENDED_PAGE_READ and at least 5-byte EXTENDED_PAGE_WRITE frames. Check it
  before tightening protocol checks.

## Git

- Work on a branch, not `master`. Small, focused commits, each with a message
  that explains the bug and the fix.
- `prj/*/build` and `prj/*/dist` are gitignored build output.
