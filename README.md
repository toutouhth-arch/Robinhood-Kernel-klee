# Robinhood Kernel

Custom kernel for **POCO X8 Pro / Redmi Turbo 5 (`klee`)**.

By **@dv_Achraf** (Telegram).

| | |
|---|---|
| Version | **v1.9** |
| Linux | **6.6.118** (HyperOS) / **6.6.162** (AOSP) |
| Root | KernelSU-Next |
| ROMs | HyperOS and AOSP (one zip for each) |

## Features

- HyperOS zip: based on the stock HyperOS kernel (6.6.118)
- AOSP zip: for AOSP ROMs (6.6.162)
- The zip checks the ROM before flashing
- ColorOS ports support
- Power profile: less heat, better battery
- Baseband-guard: protects critical partitions from root apps
- KernelSU-Next built in, with SuSFS support
- Robinhood Control module: bypass charging, charge limit, night charging, heat guard, live charging info
- Robinhood Performance module: Smart or Manual profiles (Battery, Balanced, Performance) per app, GPU control, refresh rate by app, Smart Doze, battery stats
- Flash with Kernel Flasher, recovery or fastboot
- Kernel name: `6.6.x-Robinhood-v1.9`

## Download

See **Releases**.

## Flash

1. Bootloader unlocked. **Keep your stock `boot.img`** (same ROM version) on a PC.
2. Flash the zip for your ROM (`-hyperos` or `-aosp`) with **Kernel Flasher** or a custom recovery,
   or on HyperOS the boot image with `fastboot flash boot boot-Robinhood-v1.9-klee-hyperos.img`.
3. If it does not boot: `fastboot flash boot boot.img` (stock).

Only for klee.

## License

GPL-2.0, same as the Linux kernel.
