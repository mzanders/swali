# TODO

Open items from the firmware review (December 2026). The small fixes from that
review are done on the `claude/cleanup` branch. Everything below changes
behaviour in a way that should be tested on real hardware.

Keep in mind that VSCP level 1 has no authentication: any device on the CAN bus,
or anything that can reach the gateway, can send any event. Several items below
are about limiting the damage a buggy or hostile sender can do.

## Reliability

### Enable the watchdog
`WDT = OFF` in both apps (`src/beijing/main.c`, `src/paris/main.c`) and in the
bootloader (`src/bootloader_pic18f2580/canio.asm`). Nothing clears it. A hang
freezes the outputs until the node is power-cycled. Known ways to hang:

- the `while(1)` traps in `systick_register`, `swali_init` and `config_init`
- a stuck ECAN controller

Fix: enable the WDT in the app images and clear it once per main-loop pass. The
timeout must be longer than the longest blocking path: a send can block for 1 s
per frame (see below), and `config_wait_written()` takes up to about 1 s on
first boot. Check whether the bootloader can stay with the WDT off, or clear it
too.

### Sends block the main loop
`vscp_send_event()` in `src/common/vscp/vscp.c` retries for up to 1 s per frame.
With no other node to acknowledge, or with the bus in an error state, every
event stalls switch handling, flashing and the timers. EXTENDED_PAGE_READ with
a count of 0 reads 256 registers, which is 64 frames, so it can block for up to
about 64 s.

Options:
- a small transmit queue, emptied from the main loop
- a much shorter timeout per frame
- skip sending while the controller is bus-off
- a lower limit on the number of registers per page read

### Limit EEPROM writes
`config_update()` in `src/common/pic/configuration.c` writes any changed byte
of `config_data` to EEPROM in the background. Every register write that
touches config (zone, subzone, name, timers, enable, invert, nickname, user ID)
ends up in EEPROM. A script that keeps toggling a register can wear out a byte
(about 100k write cycles) in tens of minutes.

Options: rate-limit writes per byte, save only on an explicit commit, or allow
config writes only in a config mode.

### Enable EEPROM writes only while writing
`config_init()` sets `EECON1bits.WREN = 1` and leaves it set. Set it in
`eeprom_write_local()` just before the unlock sequence and clear it once the
write has started. Brown-out reset (`BOREN = BOACTIVE`) already lowers the risk
of corruption when power is lost.

## Bootloader

### Entering the bootloader from the app
`VSCP_MSG_BOOT_ALG` isn't handled in `vscp_message_handler()`
(`src/common/pic/pic_swali.c`), so ENTER_BOOT_LOADER always answers NACK. At the
moment the only ways in are holding the button at reset, or EEPROM byte 0 being
0xFF (which a blank or corrupted EEPROM also triggers).

If this gets enabled: the ENTER_BOOT_LOADER check compares GUID bytes 0, 3, 5
and 7. Those all come from `vscp_guid_base`, which is all zeros, and the GUID
can be read over the bus, so the check gives no protection.

### Stop the bootloader overwriting itself
`WRTB` and `WRTC` are OFF, and the bootloader (`canio.asm`, `_SetPointers` and
`_Decode`) seems to have no lower address limit. That still needs checking.
While a node is in the bootloader, any frame on the bus can erase or overwrite
the boot block or the config words. The node would then need reprogramming
through the programming header.

Fix: refuse writes below 0x800 and to config space (0x300000) in the
bootloader. The comment in `canio.asm` says the device never leaves the
bootloader with `WRTB = ON`, so an address check is the safer route. Also
consider a stronger check of the image than the current additive checksum.

## Compiler warnings

From the XC8 v1.34 build of beijing and paris (`container/run.sh make -C
prj/<board>`). Warnings in `ecan.c` are left alone, because it's Microchip's
library and unchanged.

### Bug: received VSCP class loses bit 8
`vscp_receive_event()` in `src/common/vscp/vscp.c` (warnings 751 and 752):

    event->vscp_class = (uint8_t)((id >> 16) & 0x1ff);

`vscp_class` is a `uint16_t` and the class in the CAN ID is 9 bits, but the
cast keeps only 8. An incoming event with a class of 256–511 is handled as
class 0–255; class 276, for example, is read as 20 (CLASS1_INFORMATION). Fix:
cast to `uint16_t`, or drop the cast.

### Check: systick reload value
`systick.c`, both `WriteTimer0(TIMER0_RELOAD_VALUE)` calls (warnings 751 and
752). `TIMER0_RELOAD_VALUE` is `0xFFFF - (_XTAL_FREQ/4000)`, a `long` constant
passed to a 16-bit timer. The value (55535) fits, so this is most likely only
the type. Two related points:
- for exactly 10000 counts per tick it should be `0x10000 - 10000`; now it's
  10001 counts
- the reload happens inside the ISR, so the counts since the overflow are lost
  and every tick runs a little long

Define the constant as a `uint16_t`, and consider adding the reload value to
TMR0 instead of overwriting it.

### Set the missing config words
Warning 1311 for config words 0x300005 (CONFIG3H: `MCLRE`, `LPT1OSC`,
`PBADEN`), 0x300008 (CONFIG5L: `CP0`..`CP3`) and 0x30000A (CONFIG6L:
`WRT0`..`WRT3`). The compiler uses the erased defaults: MCLR enabled, PORTB
analog at reset (`init_platform` sets `ADCON1` later), no code or write
protection. Set them explicitly in both `main.c` files so the fuses are
deliberate. `WRT0`..`WRT3` relate to the bootloader item above.

### Unused function
`can_add_rx_filter()` in `can.c` is never called (warning 520). Either use it
to filter in hardware, or remove it.

### Noise
The remaining warnings are 752, "conversion to shorter data type". Almost all
come from C integer promotion: `uint8_t` arithmetic, `~flag`, `VSCP_GET | x`,
and `uint16_t` page or index values passed as `uint8_t` after a range check
(`swali_read_reg`/`swali_write_reg` check `page < NUM_CHANNELS` first). None of
them changes behaviour. Add explicit casts only if you want a clean build, so
that new warnings stand out.

## Housekeeping

### GUID depends on patching the serial number
The GUID is all zeros except the last 4 bytes, which come from `_serial0`.
Every board has to be patched with hexmate, otherwise all nodes share the same
GUID:

    ./hexmate ~/paris.hex +-serial=FF000003@7fc > ~/FF000003.hex

(from the comment in `src/common/pic/pic_swali.c`)

Document this in the readme, or set a non-zero `vscp_guid_base`.

### Optional: limit the received CAN length to 8
`ECANReceiveMessage()` in `src/common/pic/ecan.c` (Microchip's library,
unchanged) copies `DLC & 0x0F` bytes into an 8-byte buffer. The PIC18F2580
datasheet limits the data length to 0–8, so this shouldn't happen. As a cheap
safeguard, `can_receive_extended()` in `src/common/pic/can.c` could receive into
a 16-byte buffer and limit the length to 8, which leaves the Microchip file
unchanged.
