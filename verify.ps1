# Run after build.ps1. Check the linked image, including Thumb entry bits.
$ErrorActionPreference = 'Stop'
Push-Location $PSScriptRoot
try {
    $symbols = & arm-none-eabi-nm build/clock.elf
    if ($LASTEXITCODE) { throw 'Cannot inspect build/clock.elf' }
    & arm-none-eabi-objcopy -O binary -j .isr_vector build/clock.elf build/vectors.bin
    if ($LASTEXITCODE) { throw 'Cannot extract interrupt vectors' }
    $vectors = [IO.File]::ReadAllBytes((Resolve-Path build/vectors.bin))
    # Cortex-M has 16 core slots before external IRQs 28 and 29.
    $slots = @{ Reset_Handler = 1; TIM2_IRQHandler = 44; TIM3_IRQHandler = 45 }
    foreach ($name in $slots.Keys) {
        $entry = $symbols -match "^[0-9a-f]+ [TW] $name$"
        if ($entry.Count -ne 1) { throw "Missing or ambiguous $name" }
        $address = [Convert]::ToUInt32($entry[0].Split(' ')[0], 16)
        $vector = [BitConverter]::ToUInt32($vectors, 4 * $slots[$name])
        if ($vector -ne ($address -bor 1)) { throw "Incorrect vector for $name" }
    }
    foreach ($name in 'TIM2_IRQHandler','TIM3_IRQHandler','HAL_TIM_PeriodElapsedCallback') {
        if (!($symbols -match "^[0-9a-f]+ T $name$")) { throw "Missing strong definition of $name" }
    }
    Write-Output 'PASS - reset vector, timer vectors and application timer handlers'
} finally {
    Pop-Location
}
