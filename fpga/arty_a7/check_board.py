#!/usr/bin/env python3
"""Is the board drawing what the simulation draws?

Listens to the board's serial port (one line per frame from frame_uart.v) and compares every
frame with build/expected_frames.txt (make expected), which the same checker wrote in the
simulation.

    check_board.py PORT [SECONDS]

Opening the port resets the Arty (its JP2 jumper ties the port's DTR line to RESET), so the
frames start again from 0.  The script holds the port's transmit line low (a break) while it
listens, which makes the board hold the chip's inputs at 0: a frozen or steered animation is
not the one the simulation ran.  The last field of each line still shows the switches, the
buttons and JA as they are.
"""
import sys
import time
import serial

port     = sys.argv[1]
seconds  = float(sys.argv[2]) if len(sys.argv) > 2 else 12.0
expected = {}
for line in open('build/expected_frames.txt'):
    fields = line.split()
    expected[int(fields[0], 16)] = fields

link = serial.Serial(port, 115200, timeout=0.5)
link.break_condition = True                                               # hands off the chip's inputs
time.sleep(0.2)
link.dtr = False                                                          # reset again, now that the inputs are held
time.sleep(0.2)
link.dtr = True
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
restarts = [i for i in range(1, len(lines)) if numbers[i] is not None and numbers[i - 1] is not None and numbers[i] < numbers[i - 1]]
if restarts:
    lines = lines[restarts[-1]:]
for line in lines:
    fields = line.split()
    if len(fields) != 6 or [len(f) for f in fields] != [4, 4, 3, 3, 3, 2]:
        bad_format += 1
        continue
    number = int(fields[0], 16)
    frames.append(number)
    if number > 0 and fields[2:5] != ['20d', '320', '320']:                # 525 lines of 800 clocks
        bad_timing.append(line)
    if int(fields[5], 16) & 3:                                             # what the chip itself was given
        bad_buttons.append(line)
    board_inputs = int(fields[5], 16) >> 2
    if number not in expected:
        beyond += 1
    elif fields[:5] != expected[number][:5]:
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
print(f"  the board's inputs in the last frame: JA[1:0] = {board_inputs >> 4:02b}, SW[1:0] = {board_inputs >> 2 & 3:02b}, BTN[1:0] = {board_inputs & 3:02b}")
print(f"  frames compared with the simulation: {compared} ({beyond} were past the {len(expected)} simulated)")
print(f"  frames that differ from the simulation: {len(wrong)}")
for got, want in wrong[:5]:
    print(f"      board {got}    simulation {want}")
good = compared >= 100 and not wrong and not bad_timing and not missing and not bad_format and not bad_buttons
print("PASS: the board's frames are the simulation's" if good else "FAIL")
sys.exit(0 if good else 1)
