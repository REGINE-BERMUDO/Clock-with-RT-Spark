# Build the flash image from the checked-in sources without CubeIDE metadata.
$ErrorActionPreference = 'Stop'
Push-Location $PSScriptRoot
try {
    New-Item -ItemType Directory -Force build | Out-Null
    $flags = @(
        '-mcpu=cortex-m4', '-mthumb', '-mfpu=fpv4-sp-d16', '-mfloat-abi=hard',
        '-std=gnu11', '-Og', '-g3', '-Wall', '-ffunction-sections', '-fdata-sections',
        '-DUSE_HAL_DRIVER', '-DSTM32F407xx', '-DDEBUG', '-ICore/Inc',
        '-IDrivers/STM32F4xx_HAL_Driver/Inc', '-IDrivers/STM32F4xx_HAL_Driver/Inc/Legacy',
        '-IDrivers/CMSIS/Include', '-IDrivers/CMSIS/Device/ST/STM32F4xx/Include',
        '-TSTM32F407ZGTX_FLASH.ld', '--specs=nano.specs', '--specs=nosys.specs',
        '-Wl,--gc-sections,-Map=build/clock.map', '-o', 'build/clock.elf'
    )
    $sources = Get-ChildItem Core/Src/*.c, Core/Startup/*.s, Drivers/STM32F4xx_HAL_Driver/Src/*.c |
        ForEach-Object { Resolve-Path -Relative $_.FullName }
    & arm-none-eabi-gcc @flags @sources -lm
    if ($LASTEXITCODE) { throw 'Firmware build failed' }
    & arm-none-eabi-size build/clock.elf
    if ($LASTEXITCODE) { throw 'Cannot read firmware size' }
} finally {
    Pop-Location
}
