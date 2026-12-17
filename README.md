# FPGA Password Lock

A six-digit lock controller for the Terasic DE10-Standard. The design runs in a single 50 MHz clock domain and drives six seven-segment displays and an unlock LED. A self-checking VHDL testbench exercises the same top-level ports as the board.

**[Try the interactive front panel](https://vegabond1115.github.io/fpga-password-lock/)** · [Controller RTL](rtl/electronic_password_lock.vhd) · [Testbench](sim/tb_electronic_password_lock.vhd) · [Quartus pin map](quartus/password_lock.qsf)

![GHDL trace showing six debounced presses, the masked digit count and a 32-cycle unlock pulse](docs/unlock.svg)

The trace above comes from the first RTL test. The sixth entry raises `unlock` at 2,230 ns. It falls at 2,870 ns, exactly 32 clock cycles later. The board uses 50,000,000 cycles for the same interval.

## Try three paths

The web panel models the user-visible behavior in JavaScript. Open [the HTML file](docs/index.html) locally for an offline demo. Keyboard digits select and submit a switch in one step.

| Action | What to observe |
| --- | --- |
| Type `123456` after reset | Each digit adds a dash. The last digit triggers **PASS** and lights LEDR0 for one second. |
| Press Mode, enter `123456`, then `009878` | HEX5 changes from **o** to **n**. **UP** confirms the update with the LED off. Try the new code after the display clears. |
| Enter a wrong code three times, waiting for each result to clear | The first two attempts show **FAIL**. The third shows **LOC** and blocks input for ten seconds. |

Reset restores the demo code and clears attempts. Codes live in FPGA registers and are lost on reset or power loss. The project demonstrates digital control logic and verification. A physical access-control product would need a separate trust and persistence design.

## From switch contacts to a decision

- **Input conditioning.** [Each button](rtl/button_press.vhd) passes through two synchronizer stages and must remain stable for 10 ms on both press and release. A key held through reset must be released before it can register a press.
- **One-hot capture.** The controller synchronizes all ten switches and checks that the entire vector has settled. Only one raised switch is valid. The original left-to-right mapping assigns SW9 to zero and SW0 to nine.
- **State machine.** Normal entry and code changes share a 24-bit BCD buffer. On the sixth event, the controller includes the new digit in the comparison on that edge. Old-code verification can authorize an update but cannot light the unlock LED.
- **Timing.** Failed normal and old-code checks share one retry budget. Successful authentication clears it. A countdown controls the result displays and lockout. Reset asserts asynchronously and releases through two clocked stages.

## Reproduce the RTL checks

With GHDL and GNU Make installed, run these commands from the repository root.

```sh
make test
make synth
```

The simulation writes `build/lock.vcd` for GTKWave. The synthesis smoke test emits `build/netlist.vhd` with the board defaults. Both checks passed locally with GHDL 6.1.0.

| Test group | Assertions |
| --- | --- |
| Entry and retry | Mask placement, exact unlock duration, wrong last digit, successful retry |
| Physical controls | Press and release bounce, held keys, unstable switches, Mode during partial entry |
| Code update | Old-code rejection, leading zeroes, repeated digits, rejection of the previous code |
| Recovery | Mixed-mode lockout, ignored presses, exact expiry, reset during grant and partial update |
| Decoder | All 1,014 invalid binary combinations of the ten switches leave the panel idle |

The bench keeps the 20 ns clock and shortens the debounce, result and lockout intervals to 3, 32 and 96 cycles respectively. Eight scenarios run in 414.6 µs of simulated time.

## Board bring-up

Open [password_lock.qpf](quartus/password_lock.qpf) in Quartus Prime with Cyclone V support. The project targets `5CSXFC6D6F31C6`. Check the switch bank voltage before programming. The assignments assume the factory JP3 position, pins 5–6 at 2.5 V. Match the switch I/O standard to the actual jumper setting. [Terasic DE10-Standard user manual, tables 3-5 through 3-9 and 3-13](https://www.mouser.com/datasheet/3/996/1/DE10-Standard_User_manual.pdf#page=23)

1. Compile the project and confirm all 57 pin assignments in the Fitter report. Check the 20 ns clock in TimeQuest and review setup, hold and unconstrained paths.
2. Program the newly generated SOF. Press KEY0 to reset. Set only SW8 high, wait for it to settle and press KEY1. HEX0 should show one dash even if you hold the key.
3. Move the single selection through SW7, SW6, SW5, SW4 and SW3, pressing KEY1 each time. Verify **PASS** and LEDR0. Use KEY2 to enter the update path.

## Design history

The [original course RTL](https://github.com/Vegabond1115/fpga-password-lock/blob/72f1b4e03406d883109c730528c7624811b1c208/rtl/electronic_password_lock.vhd) used edge detection and a counter that saturated after three failures. The revised design filters both key edges and gives that counter a timed lockout. The archived benches still targeted an earlier four-digit interface, so the current tests instantiate the six-digit top level directly.

The original timing report showed a fallback 1 ns clock because the SDC was missing. The [new constraint file](quartus/password_lock.sdc) specifies the board clock and isolates asynchronous human I/O. The revised design has RTL simulation and GHDL synthesis evidence. Quartus fitting, timing closure and physical board validation remain open.
