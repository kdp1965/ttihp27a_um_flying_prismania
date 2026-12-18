#!/usr/bin/env python3
"""Is the board drawing what the simulation draws?

Chooses a program over the serial port, then listens to the port (one line per frame from
frame_uart.v) and compares every frame with build/expected_p<PROGRAM>.txt (make expected
PROGRAM=n), which the same checker wrote in the simulation with a model of the flash.

    check_board.py PORT [SECONDS [PROGRAM [cycle] [galaxy=N]]]

With 'galaxy=N' the board is told which of program 7's four galaxies to play (the byte C0h + N,
the pins {ui_in[6], ui_in[1]}), and the frames are compared with the simulation that held those
pins: build/expected_p<PROGRAM>_g<N>.txt for N of 1 to 3.

With 'cycle' the board is told to cycle through its programs (the byte B1h, ui_in[5]): PROGRAM
plays for 2,048 frames and then the next one, and so on.  The chip resets itself at each
change, so frame n of the run is frame n mod 2,048 of program PROGRAM + n div 2,048, and that is
what it is compared with (both programs' expected files must be there).  The frame checker
does not restart with the chip, and it times every line: a change that moved the sync pulses
would show as a frame with the wrong timing.  45 seconds reaches 650 frames into the second.

Opening the port resets the Arty (its JP2 jumper ties the port's DTR line to RESET).  The
script then sends the byte A0h + PROGRAM, which makes the board take that program in place of
its switches and reset the chip, so the frames start again from 0.  After that it holds the
port's transmit line low (a break) while it listens, which makes the board hold freeze and
starburst at 0: a frozen or steered animation is not the one the simulation ran.
"""
import sys
import time
import serial

port     = sys.argv[1]
seconds  = float(sys.argv[2]) if len(sys.argv) > 2 else 12.0
program  = int(sys.argv[3]) if len(sys.argv) > 3 else 0
cycle    = 'cycle' in sys.argv[4:]
galaxy   = max([int(a[7:]) for a in sys.argv[4:] if a.startswith('galaxy=')] + [0])
TURN     = 2048                                                           # frames a program plays when cycling

def simulated(which):
    """A program's frames from the simulation: frame number -> the fields of its line."""
    frames = {}
    for line in open(f"build/expected_p{which}{f'_g{galaxy}' if galaxy else ''}.txt"):
        fields = line.split()
        frames[int(fields[0], 16)] = fields
    return frames

turns = 1 + int(seconds * 60) // TURN if cycle else 1                    # programs the run reaches
shows = [simulated((program + n) % 8) for n in range(turns)]
expected = {}                                                             # frame of the run -> what it should be
for n, show in enumerate(shows):
    for number, fields in show.items():
        # The checker's frame 0 after the reset pin is a short one (reset parks the scan on the
        # frame's last line, and the checker begins there).  After a change of program the
        # checker has not been reset: the program's first frame is a whole one to it, and has
        # no like in the simulation.  So a later program is compared from its frame 1.
        if (number < TURN or not cycle) and not (n > 0 and number == 0):
            expected[n * TURN + number] = fields

link = serial.Serial(port, 115200, timeout=0.5)
time.sleep(0.5)                                                           # the board comes out of the port's reset
link.write(bytes([0xB1 if cycle else 0xB0]))                              # cycling on or off (a board without it takes no notice)
link.flush()
time.sleep(0.05)
link.write(bytes([0xC0 | galaxy]))                                        # which galaxy (the same)
link.flush()
time.sleep(0.05)
link.write(bytes([0xA0 | program]))                                       # the program; the chip restarts
link.flush()
time.sleep(0.05)
link.break_condition = True                                               # hands off the buttons
stop = time.time() + seconds
text = b''
while time.time() < stop:
    text += link.read(4096)
link.break_condition = False
link.close()

frames, bad_format, bad_timing, bad_buttons, beyond, wrong = [], 0, [], [], 0, []
lines = text.decode('ascii', 'replace').splitlines()[1:-1]                 # the first and last may be cut short
# Only what follows the last reset counts: there the frame numbers start again.
numbers = [int(l.split()[0], 16) if len(l) == 24 and l[:4].strip('0123456789abcdef') == '' else None for l in lines]
# (A reset can cut the line before it short, so each number is compared with the last one that was read whole.)
restarts, last = [], None
for i, number in enumerate(numbers):
    if number is not None:
        if last is not None and number <= last:
            restarts.append(i)
        last = number
if restarts:
    lines = lines[restarts[-1]:]
for line in lines:
    fields = line.split()
    if len(fields) != 6 or [len(f) for f in fields] != [4, 4, 3, 3, 3, 2]:
        bad_format += 1
        continue
    number = int(fields[0], 16)
    frames.append(number)
    if number > 0 and fields[2:5] != ['20d', '640', '640']:                # 525 lines of 1,600 fast clocks
        bad_timing.append(line)
    # What the chip itself was given: no freeze, and on the starburst button's pin only the
    # galaxy's low bit, which the chip takes at reset for a setting.
    if int(fields[5], 16) & 3 != (galaxy & 1) << 1:
        bad_buttons.append(line)
    board_inputs = int(fields[5], 16)
    if number not in expected:
        beyond += 1
    elif fields[1:5] != expected[number][1:5]:                             # signature, lines, shortest and longest line
        wrong.append((line, ' '.join(expected[number])))

if not frames:
    sys.exit(f"FAIL: nothing readable from {port} in {seconds:.0f} s ({len(text)} bytes, {bad_format} malformed lines)")
compared = len(frames) - beyond
print(f"{len(frames)} frames heard, numbers {frames[0]} to {frames[-1]}, {bad_format} malformed lines")
print(f"  about {len(frames) / seconds:.1f} frames a second")
missing = sum(1 for a, b in zip(frames, frames[1:]) if b != a + 1)
print(f"  gaps in the frame numbers: {missing}")
print(f"  frames with the wrong sync timing: {len(bad_timing)}" + (f"   first: {bad_timing[0]}" if bad_timing else ''))
print(f"  frames in which the chip was given a button: {len(bad_buttons)}")
print(f"  the board in the last frame: program {board_inputs >> 5}{' (chosen over the serial port)' if board_inputs & 16 else ' (from the switches)'}, galaxy {(board_inputs >> 2) & 3}")
if (board_inputs >> 2) & 3 != galaxy:
    print(f"DISTURBED: the board is on galaxy {(board_inputs >> 2) & 3}, not {galaxy}: BTN3 was pressed during the check, or the board did not take the galaxy's byte; run it again")
    sys.exit(2)
if not board_inputs & 16:
    # Moving SW1, SW3 or SW2 resets the chip and takes the choice of program back from the serial port.
    print("DISTURBED: a program switch (SW1, SW3, SW2) was moved during the check, or the board did not take the program byte; run it again")
    sys.exit(2)
print(f"  frames compared with the simulation: {compared} ({beyond} were past the {len(expected)} simulated)")
if cycle:
    for n in range(turns):
        here = [f for f in frames if n * TURN <= f < (n + 1) * TURN and f in expected]
        print(f"      program {(program + n) % 8}: {len(here)} frames compared" + (f", frames {here[0]} to {here[-1]} of the run" if here else ""))
print(f"  frames that differ from the simulation: {len(wrong)}")
for got, want in wrong[:5]:
    print(f"      board {got}    simulation {want}")
good = compared >= 100 and not wrong and not bad_timing and not missing and not bad_format and not bad_buttons
if cycle:
    good = good and turns > 1 and all(any(n * TURN <= f < (n + 1) * TURN and f in expected for f in frames) for n in range(turns))
print("PASS: the board's frames are the simulation's" if good else "FAIL")
sys.exit(0 if good else 1)
