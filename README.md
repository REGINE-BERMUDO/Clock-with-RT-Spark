# RT-Spark clock with STM32F407

An embedded C clock for the RT-Spark board. The STM32F407ZG reads its real-time clock (RTC), draws the time on a 240 × 240 LCD and drives a repeating LED fade using hardware PWM.

The design challenge is to update a parallel display without keeping the processor inside a timer interrupt while pixels are written. The interrupt handlers request work. A bare-metal foreground loop updates the PWM compare register and renders the latest display frame.

**Verification** · Compiled and linked with Arm GNU GCC 13.3.1. The linked interrupt vectors passed automated checks. Physical display output, PWM and clock accuracy still require board measurements.

## How the clock works

```mermaid
flowchart LR
    LSI[LSI oscillator] --> RTC[RTC calendar]
    HSI[16 MHz HSI] --> T3[TIM3 phase counter]
    HSI --> T2[TIM2 PWM]
    T3 -->|Refresh every 100 ticks| Loop[Foreground loop]
    T2 -->|Update request| Loop
    RTC -->|Hours, minutes, seconds| Loop
    Loop -->|Compare value| T2
    T2 -->|PA0| LED[LED]
    Loop -->|8-bit FSMC| LCD[240 x 240 LCD]
```

The [CubeMX configuration](Bermudo_Assignment4.ioc) uses a 16 MHz system clock with APB1 undivided. Each timer's update frequency is the input frequency divided by both the prescaler plus one and the period plus one.

| Peripheral | Calculation | Role |
| --- | --- | --- |
| TIM2 CH1 | 16 MHz / 100 / 160 = 1 kHz | PWM carrier and fade update requests |
| TIM3 | 16 MHz / 16 / 1000 = 1 kHz | Increment a 0–999 phase counter and request 10 frames per cycle |
| RTC | Nominal 32,000 Hz / 128 / 256 ≈ 0.977 Hz | Advance the 24-hour calendar |

### Reading the display

Example frame, illustrated from the format string

```text
00:01:23:400
```

The first three fields come from the RTC. The last field is the TIM3 phase in nominal milliseconds. **The two clocks run independently.** The phase can wrap before or after the seconds field changes. At the configured nominal LSI frequency, one RTC second takes 1.024 real seconds. Actual drift depends on the oscillator.

### Firmware workflow

1. [main.c](Core/Src/main.c) initializes GPIO, timers, FSMC and the RTC. Startup sets midnight on 5 June 2026 on every boot. It starts both timer interrupts and PWM, then initializes and clears the LCD.
2. [stm32f4xx_it.c](Core/Src/stm32f4xx_it.c) forwards timer interrupts to the HAL. The application callback sets a fade flag for TIM2 and requests an LCD update every 100 TIM3 ticks, including rollover.
3. The loop briefly masks interrupts to copy the phase and clear both flags together. It restores the previous interrupt mask before doing display work. Multiple pending requests of the same kind collapse into one, so a slow frame can skip intermediate steps.
4. `ledFade` decreases the compare value from 159 to 0 over 600 ticks and holds it at 0 until rollover. Expected values at phases 0, 300, 600 and 999 are 159, 80, 0 and 0. Visible brightness depends on LED polarity.
5. `lcdUpdate` reads time followed by date to release the RTC shadow registers. It formats the line with `snprintf` and draws black text on green at (8, 100) using size 32. A failed read leaves the prior frame in place. Startup failures reported by the checked calls enter `Error_Handler`.

## Hardware and pin assignments

Use an RT-Spark board with the STM32F407ZG, its parallel LCD and LED circuit, a compatible SWD debug probe and the appropriate power and data cables. Confirm the board revision and PA0 routing before connecting external hardware.

| Function | STM32 pins in signal order |
| --- | --- |
| TIM2 channel 1 | PA0 |
| LCD data D0–D3 | PD14, PD15, PD0, PD1 |
| LCD data D4–D7 | PE7, PE8, PE9, PE10 |
| FSMC bank 3 chip select, read, write | PG10 (NE3), PD4 (NOE), PD5 (NWE) |
| LCD command/data select | PD13 (A18) |
| LCD reset, backlight | PD3, PF9 |

The [MSP setup](Core/Src/stm32f4xx_hal_msp.c) configures the peripheral clocks and alternate functions. The [LCD driver](Core/Src/drv_lcd.c) uses memory-mapped commands and data on the 8-bit FSMC bus. The project includes RT-Thread headers and driver code. The application runs directly from `main` without starting an RTOS scheduler.

## Build and run

```sh
git clone https://github.com/REGINE-BERMUDO/Clock-with-RT-Spark.git
cd Clock-with-RT-Spark
```

### STM32CubeIDE

1. Select **File → Import → General → Existing Projects into Workspace** and choose the cloned directory. Keep the project name `Bermudo_Assignment4`.
2. Select **Debug** and run **Project → Clean**, then **Build Project**. The HAL and CMSIS files are included. Code generation is unnecessary. The IOC specifies STM32CubeF4 V1.28.3 if you need to regenerate. Back up custom driver files first and review the diff afterward.
3. Connect the powered target through SWD. Create an STM32 Cortex-M C/C++ debug configuration for the project, select the connected probe and the Debug ELF, then start debugging. Resume execution if the debugger halts at `main`.
4. Check the display and PA0 against the bench procedure below. If startup stalls, break at `Error_Handler` and inspect the calling initialization function.

### Standalone PowerShell build

Install the [Arm GNU Toolchain](https://developer.arm.com/Tools%20and%20Software/GNU%20Toolchain) for `arm-none-eabi` and add its `bin` directory to PATH. Run the scripts from the repository root in a PowerShell session that permits local scripts.

```powershell
.\build.ps1
.\verify.ps1
```

[build.ps1](build.ps1) compiles the application, startup assembly and bundled drivers for Cortex-M4F with hard-float ABI. It links with the flash script and writes `build/clock.elf` and `build/clock.map`. Rebuild after edits because [verify.ps1](verify.ps1) inspects the existing ELF.

## Validation and results

| Check | Result |
| --- | --- |
| Standalone GCC 13.3.1 build | Passed. GNU size reported 26,552 bytes text, 96 data and 2,184 BSS |
| Linked image | Passed. Reset and TIM2/TIM3 vectors match their Thumb entry addresses. Both timer handlers and the period callback resolve to strong definitions |
| CubeIDE build, flashing and physical behavior | Pending |

### Bench procedure

| Test | Expected behavior or measurement |
| --- | --- |
| Power up and reset | Screen clears green and time starts near midnight. Reset repeats initialization |
| Watch several seconds | Check legibility, phase rollover and independent RTC second transitions. If blank, check PF9, PD3 and FSMC write activity on PD5 |
| Probe PA0 with an oscilloscope | Expect a nominal 1 kHz carrier during the fade. Check the duty envelope over a full second and the zero-compare interval |
| Compare with a reference clock | Record elapsed time on both clocks over at least ten minutes. Report the difference with board revision and test conditions |

## Repository guide

| Path | Contents |
| --- | --- |
| [Core/Src](Core/Src) | Application, LCD implementation, interrupt handlers and system support |
| [Core/Inc](Core/Inc) | Board definitions, LCD fonts, HAL configuration and support headers |
| [Core/Startup](Core/Startup) | Cortex-M startup and vector table |
| [Drivers](Drivers) | STM32F4 HAL, CMSIS and device headers |
| [Flash linker script](STM32F407ZGTX_FLASH.ld) and [RAM linker script](STM32F407ZGTX_RAM.ld) | Target memory layouts |
| `.project`, `.cproject`, `.settings/`, `*.ioc` | Eclipse project, CubeIDE build settings and CubeMX configuration |

## Engineering scope and next steps

This project demonstrates interrupt-driven C, timer frequency calculations, hardware PWM, RTC calendar access, parallel LCD integration and inspection of linked firmware. A practical next step is to derive fractional time from the same RTC sample as the seconds field. Calibration against a reference and conditional calendar initialization would address drift and reset behavior.

## Author and acknowledgments

[Regine Bermudo](https://github.com/REGINE-BERMUDO) · [Original Hackster project and demonstration reference](https://www.hackster.io/mareginebermudo/time-project-clock-using-rt-spark-ebf397)

The configuration and results above are based on the checked-in firmware and standalone build. The LCD driver credits the RT-Thread Development Team under Apache-2.0. See the bundled [HAL](Drivers/STM32F4xx_HAL_Driver/LICENSE.txt), [CMSIS](Drivers/CMSIS/LICENSE.txt) and [device](Drivers/CMSIS/Device/ST/STM32F4xx/LICENSE.txt) licenses and individual file headers. No separate repository-wide license has been added.
