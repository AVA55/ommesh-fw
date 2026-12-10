"""Run real companion protocol/core, PWM register writes, mock flash on ARM QEMU.
No physical GPIO, transducer, RF or current measurement is implied."""
from pathlib import Path
import toolchain

root = Path(__file__).resolve().parents[1]
for board in ("t096",):
    def modules(sub):
        return toolchain.list_arch_sources("arm", sub)
    src = [*modules("crypto"), *modules("core"), *modules("proto"),
           *modules("ota"), *modules("runtime"),
           toolchain.resolve_module_source("arm", "radio", "sx1262"),
           "src/hal/alert_pwm.c", "tests/mock_hal.c", "tests/mock_softdevice_alert_notify.S",
           "tests/crt0_arm.S",
           "tests/test_runtime.c", "tests/test_comp_alerts.c"]
    elf = root / "build" / "comp-alerts" / board / "suite.elf"
    toolchain.build_qemu_elf("arm", src, elf, defines=["ROLE_COMPANION=1",
                             f"TARGET_BOARD_{board.upper()}=1", "MC_ALERT_TEST_REGS=1"])
    result = toolchain.run_qemu_capture("arm", elf)
    print(f"{board}:\n{result.stdout}{result.stderr}", end="", flush=True)
    if result.returncode:
        raise SystemExit(result.returncode)
