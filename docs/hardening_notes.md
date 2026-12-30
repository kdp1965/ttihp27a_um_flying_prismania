# Hardening notes

Why each setting in `src/config.json` has the value it has, and the record of every hardening run and
of the trials behind the settings, as they were written at the time.  Each section holds the notes
for the settings in its heading, oldest first.

The settings themselves are in `src/config.json` and nowhere else: a value quoted here is the value
at the time the note was written.  A new run's record goes at the end of the section whose setting it
is about, or, if it is about none of them, at the end of the long section of `GRT_ADJUSTMENT`, where
the runs from w6 on are.

## `PL_TARGET_DENSITY_PCT`

```text
h3, on a 3x4 block (core 443.8k um2): the placer sees about 83% with its padding, and the target has to be above that.
h3 (3x4, density 88, hold margins 0.05 / 0.05): cells 347.4k um2 after repair (78.3% of the core), 19.1k of repair
buffers,
1.09 m of wire; routed in 8 iterations; DRC, LVS, antenna clean; worst setup slack +5.54 ns, hold +0.070 ns; the same 8
slew
(one net at the slow corner: a nor4_1 driving 7 loads, 3.1 ns against a 2.5 ns limit, on paths with 28 ns of slack).
p1 (player trial, 4x4 with the SRAM): the macro and the routing obstruction over it take 79k of the 597k core.
p2: synthesis 330.6k um2 with the stub, cells 355.9k after repair (73.0% of what the macro leaves), 1.20 m of wire;
routed in 8 iterations; KLayout DRC 0, LVS clean (the macro is powered through the stripes), antenna 0; worst setup
slack +5.50 ns, hold +0.068 ns; worst edge 2.43 ns.  (p1 stopped on a cell-padding pattern naming PRISM's own macros.)
The 6,348 power-grid violations in the metrics are pdngen's check, which runs before the stripes reach the macro.
```

## `PL_ROUTABILITY_DRIVEN`, `PL_ROUTABILITY_MAX_DENSITY_PCT`

```text
The placer's routability mode, held to a density (from w5).  Left to itself it packs most of the block to 99% to
make room where routing is crowded, and cells put in later are thrown far away (the w2 note below).  Switched
off (w3, w4: even spreading at 86%) nothing is thrown, but the crowded places stay crowded: w4's router was at
6,107 violations after four iterations and 2,546 after eight, where the runs that routed had 120 to 570; stopped.
OpenROAD's placer has a cap for the mode, which the flow does not pass on: Project.CappedGlobalPlacement
(librelane_plugin_prism_pdn.py, gpl_capped.tcl) does.  Trials on this netlist, as far as the router's first
iteration (the swelling the mode did; tracks and overflow after the repairs; cells moved over 20 / over 50 um):
    cap 80, 84    none      63.9%, 771      406 / 6        (the same as the mode off)
    cap 88        5%        65.0%, 443      528 / 5
    cap 92        10%       66.4%, 34       666 / 19       <- w5
    cap 96        15%       68.6%, 18     1,083 / 35
    cap 99 (w1)   20%       71.0%, 21     1,402 / 54
w5 (cap 92): CLEAN.  Router at 0 by iteration 9 (w1 took 44, w2 30); KLayout DRC 0, LVS and antenna clean; 396.9k
um2 of cells, 1.35 m of wire (w1: 1.45 m); slow corner setup +0.67 ns with no margin asked for (w1 -2.63, w2 -3.34),
hold +0.129 ns at the fast corner; the memory's inputs back to 1.29 ns at worst (p18: 3.75 ns).
Slow edges are NOT gone: 103 pins over 2.5 ns at the slow corner (worst 4.20 ns), 5 at the typical one.  They are
20 nets, none with a moved cell: every one is a drive-1 gate whose pins are 80 to 250 um apart and whose route is
900 to 1,500 um, up Metal4 for 400 um and back to get across.  87 nets of 2 to 10 pins are routed over four times
their span.  That is the global router going round Metal3, the one horizontal layer, which it plans with 30% held
back (GRT_ADJUSTMENT).  Two causes of long wires, then: thrown cells (the cap mends that) and detours (it does not).
```

## `GRT_ADJUSTMENT`, and the record of the runs from w6 on

```text
From w6: the global router holds back a quarter of every layer, not the flow's 30%.  With 30% it takes Metal3
for full while nearly a third of it is free, and goes round (w5's slow edges, above).  Trials on w5's placement,
as far as the router's first iteration (overflow; the plan's length; nets of 2 to 10 pins planned over three
times their pins' span, and over five times):
    0.30 (w5)     34     3,410 mm     1,607     155
    0.25           0     3,134 mm     1,127       5      <- w6
    0.20           0     3,127 mm     1,029       4
    0.15           0     3,087 mm       938       3
    (0.30 with 20 passes at the overflow in place of 50: 133, 3,352 mm, 1,574, 105.)
The detailed router then has less room left over than it has had: whether it still closes is what w6 is to show.
w6 (0.25): CLEAN, and the slow edges are gone.  Router at 0 by iteration 15 (w5: 9); KLayout DRC 0, LVS and
antenna clean; 397.0k um2 of cells, 1.26 m of wire (w5: 1.35 m, p18: 1.47 m).  No pin over the library's 2.5 ns at
any corner (worst 1.66 ns at the slow one, where w5 had 103 pins over and 4.20 ns; 0.75 ns typical); 233 over the
1.2 ns target (w5: 746).  Slow corner setup +2.18 ns (w5: +0.67), hold +0.136 ns at the fast corner.
Not inside its limit yet: nine of the memory's inputs, over the macro's 0.595 ns (worst 1.15 ns; 0.75 typical).
w7 (2026-12-15; the same recipe, the design with programs 6 and 7 and cycling on ui[5]: +237 um2 synthesized,
364,730): ROUTED CLEAN, MISSED SETUP.  Router at 0 by iteration 15, again at 20 and 26 after the repairs; KLayout
DRC 0, LVS and antenna clean; 397.6k um2 of cells; hold +0.134 ns fast.  But a poorer draw of nearly the same
netlist: 1.38 m of wire (w6: 1.26), 679 pins over 1.2 ns (233), 16 over the library's 2.5 ns (0; worst 3.89 ns), and
slow corner setup -0.075 and -0.018 ns on two paths, both the design's longest, the one w6 had at +2.18 ns:
sequencer.age_now[8] through the tables, the light engine and the dither to uo_out[0] and uo_out[4] (typical:
+10.77 ns).  Nothing of the new logic is on them.  So it fits and routes, and the 2.2 ns between w6 and w7 on one
path is the draw.
PL_TARGET_DENSITY_PCT DOES NOTHING HERE, and never has on this block: the placer answers 'target density 0.72 is too
low for the available free area, adjusting to uniform density 0.82' and the routability mode then raises it to
0.89 (it stops at +10% of area, short of the 92% cap).  A first w8 with 73 placed exactly as w7 had (the same HPWL to
the last digit) and was stopped (runs/w8-stopped-same-as-w7).  Asking for 82 to 88 does change the placement, but
not for the better: HPWL 776.6k to 784.2k um (w7: 776.6k; the clean runs w5 730.9k and w6 727.7k).
What moves it is the netlist.  Global placement is 5 s and the flow reaches it in two minutes, so the last
mapping's -R was tried seven ways as far as placement (HPWL in um, and the routability mode's congestion figure):
    -R 30: 767.4k 1.31   40: 770.0k 1.31   45: 754.1k 1.47   50 (w7): 776.6k 1.30   55: 725.8k 1.39
    60, 75 and 100: 768.6k 1.31 (one and the same netlist)          w6, for comparison: 727.7k 1.37
Synthesized area 364.7k um2 for all but -R 30 (365.6k).  HPWL here is not timing, but the two clean runs are the
two with the shortest.  w8: -R 55, nothing else changed.
w8 (2026-12-16; -R 55: 364,748 um2 synthesized): CLEAN.  Global routing without overflow at 56.8% (w6 54.3%, w7
59.3%).  The router took longer: 0 at iteration 29, after two plateaus (74 and 21), then 0 again at 38 and 40
after the repairs.  KLayout DRC 0, LVS and antenna clean; 397.7k um2 of cells, 1.31 m of wire.  Slow corner setup
+0.23 ns (the same path as ever), typical +10.30; hold +0.129 ns at the fast corner.  The slow edges are back in
part: 597 pins over 1.2 ns and 43 over the library's 2.5 ns at the slow corner (worst 3.40 ns); eight of the
memory's inputs over the macro's limit (worst 1.40 ns slow, 0.90 typical).  So the design with programs 6 and 7
and cycling hardens clean, with less to spare than w6 had: a draw between w5 and w6.
w9 (2026-12-16): THE MACRO AT THE BOTTOM RIGHT, to see whether it makes a real difference.  It does not; it
is a little worse, and the macro is back on the left.  Tried: left edge at x = 434.40 (flush right as it had been
flush left), the three routing obstructions moved with it (434.40 3.78 851.04 192.5), PDN_VOFFSET left alone: the
stripe step moves the stripes over the macro onto its columns by itself (17 pairs there; the left place has 19).
    placement, six netlists (-R 30 40 45 50 55 60), HPWL in k um:
        left   767.4 770.0 754.1 776.6 725.8 768.6   mean 760.4
        right  769.6 747.5 746.9 750.0 749.5 758.7   mean 753.7   (steadier, 1% shorter; the left has the best draw)
    the full run on w8's netlist (-R 55): global routing 58.9% of the tracks and an overflow of 38 (w8: 56.8%, 0);
    the router behind w8 at every iteration (3,518 at the 4th where w8 had 2,492; 490 at the 8th, 157) and then
    stuck: 16 for nine iterations, 14 for three, at iteration 33 when it was stopped (runs/w9-stopped-sram-right).
So no timing or edges from it.  The idea in the notes below (fewer Metal4 tracks lost beside the pins) did not show.
w10 (2026-12-16; black for the bodies' color 5, body squares first, the bird select as a one-hot select; w8's
recipe unchanged): CLEAN, and the best run of this design.  The one-hot select is what did it: the boxes of a
plane never overlap, so a bird's constants can be OR-ed in where it has the position, and a chain of choices
(which cannot know that) was costing about 5,600 um2 over the three planes.  Synthesized 362,470 um2 (w8
364,748) with the body squares in; as a chain the squares alone were +3,350.  Global routing without overflow at
58.2%.  The router: 29,408 19,550 18,775 2,200 609 .. 28 28 .. 0 at iteration 10 (w8: 29), and 0 again at 15
after the repairs.  KLayout DRC 0, LVS and antenna clean; 396.0k um2 of cells, 1.34 m of wire.  Slow corner
setup +3.44 ns (w8 +0.23), typical +10.61; hold +0.144 ns at the fast corner.  Slow edges: 531 pins over 1.2 ns,
6 over the library's 2.5 ns (w8: 43), worst 3.14 ns; one of the memory's inputs over the macro's limit, at 0.61
against 0.595 ns (w8: eight, worst 1.40).  One draw: how much of the setup gain is the netlist and how much the
placement is not known.
w11 (2026-12-16; a picture from the flash behind program 6's birds, in the bodies' fixed colors; the recipe
unchanged): CLEAN, a weaker draw than w10.  Synthesized 363,780 um2 (+1,310).  Global routing without overflow
but at 62.6% of the tracks (w10 58.2%).  The router: 33,982 22,787 20,936 4,171 1,332 761 420 281 .. 94 at the
12th, 12 at the 16th, 0 at iteration 22, and 0 again at 28 and 34 after the repairs.  KLayout DRC 0, LVS and
antenna clean; 397.0k um2 of cells, 1.44 m of wire (w10 1.34).  Slow corner setup +1.66 ns, typical +9.81; hold
+0.140 ns at the fast corner.  The slow edges are where it shows: 1,034 pins over 1.2 ns and 88 over the
library's 2.5 ns at the slow corner (worst 4.41 ns; w10: 531, 6, 3.14); none of the memory's inputs over the
macro's limit.  So the design with the picture hardens clean; if the edges matter, another draw of the netlist
is the thing to try (the placement draws above: a few points of -R either way).
w12 (2026-12-16): W10'S REGISTER PLACEMENT REPLAYED ON W11'S NETLIST, to get w10's draw back.  It does not
come back; the placement is worse than letting the placer place everything, and the run was stopped after
global routing (runs/w12-stopped-anchored-registers, with the table).  How: seq_placement.py made a table of
w10's final register positions by RTL name; Project.AnchorSequential pinned 1,072 of w11's 1,093 named
registers there before global placement (+Odb.AddRoutingObstructions) and Project.ReleaseAnchors let them go
after it (+Project.CappedGlobalPlacement).  (54 of them are named after a function call, with the call's
line number in the name, and were matched by hand; the 21 new ones were free.)
                     w10        w11        w12 (anchored)
    HPWL, k um       759.7      779.0      834.7
    routed (GRT), m  1.88       2.02       2.15
    track use        58.2%      62.6%      65.9%
    overflow         0          0          447
Why: the netlists have almost nothing in common below the registers.  odb_anchor_cells.py, which matches
combinational cells by their logic cones, finds 1,433 of w11's 30,500 in w10 (5%): ABC maps the whole flat
design afresh when a little of it changes.  So w10's register places suit w10's logic and not w11's.  A
replay would need a synthesis that leaves unchanged logic alone (hierarchy kept, at its cost in area).
w13 (2026-12-16): ANOTHER MAPPING OF W11'S RTL, -R 60, chosen by placement draws.  Stopped: the router stalled.
    placement draws of this RTL, HPWL in k um (congestion figure):
        -R 30 759.4 (1.46)   40 759.5 (1.44)   45 756.5 (1.36)   50 757.0 (1.37)   55 779.0 = w11   60 749.4 (1.33)
        (65 gives the netlist of 60)
    -R 60 in full: global routing 58.1% and no overflow, as good as w10's.  But the router: 31,294 21,925 20,592
    4,435 1,855 1,118 681 539 405 376 334 317 .. 183 at the 16th, 95 at the 20th, 53, 29, 28, and 26 from the
    36th pass to the 42nd, where it was stopped (runs/w13-stopped-R60).  w11 was at 94 by the 12th.
So the placement's wire length and the global router's track use foretell each other and not the detailed
router's last few dozen conflicts.  What has gone with a clean finish so far is the count after the fifth
iteration: w10 609 (clean at 10), w11 1,332 (clean at 22), w9 1,457 and w13 1,855 (both stalled).  -R is back
at 55, w11's.
w14 (2026-12-16; w11's RTL, -R 45): CLEAN, and the run to keep for this RTL.  Chosen by letting the candidates
run as far as the router's sixth iteration in scratch copies (the flow repeats itself exactly, so a screened
trail is the full run's):
        -R 45   global routing 56.4%   router 28,918 20,927 19,685 2,511 573 170
        -R 50                  56.7%          29,979 19,605 19,076 2,851 785 394
        -R 55 (w11)            62.6%          33,982 22,787 20,936 4,171 1,332 761
        -R 60 (w13, stalled)   58.1%          31,294 21,925 20,592 4,435 1,855 1,118
-R 45 in full: synthesized 363,855 um2; the router at 4 by the 10th iteration, then one last violation for
sixteen passes, 0 at the 34th, and 0 again at 40 and 42 after the repairs.  KLayout DRC 0, LVS and antenna
clean; 396.8k um2 of cells, 1.31 m of wire (w11 1.44).  Slow corner setup +2.72 ns, typical +9.91; hold +0.137
ns at the fast corner.  Slow edges: 471 pins over 1.2 ns, 8 over the library's 2.5 ns (worst 3.43 ns; w11:
1,034, 88, 4.41); six of the memory's inputs over the macro's limit (worst 1.03 ns slow).  -R is 45 now.
w15 (2026-12-16; the project renamed: tt_um_flying_prismania; two source lines moved for Icarus): CLEAN, and
w14 over again under the new name.  The netlist, the placement (HPWL 756,496.60 um) and the router's trail are
w14's to the last digit, and so are the results: KLayout DRC 0, LVS and antenna clean, 396.8k um2 of cells,
1.31 m of wire, slow corner setup +2.72 ns, hold +0.137 ns fast, 8 pins over the library's 2.5 ns.  By corner,
the memory's inputs over the macro's own limit: six at the slow corner (0.595 ns; worst 1.03), five at the
typical one (0.476; worst 0.65), one at the fast one (0.38; 0.43).
The galaxy (2026-12-17 and 18; program 7 becomes the tunnel's lookup as a galaxy, on the branch 'galaxy').
w16 (the galaxy as first written): synthesis 365.6k um2, 62.3% of the tracks, and the router at 34,643, 22,551,
21,435, 4,233, 1,900: stopped.  Four other mappings (-R 40, 50, 55, 60) all the same story: 365.5 to 365.6k um2,
59.8 to 62.5%, 476 to 717 after six iterations (w15: 170).  So the galaxy's 1.7k um2 was real, and at this fill
enough to take routing from comfortable to marginal.  The global router's wire went up 11% for 0.5% more cells.
The offset: Yosys had 67 flops too many.  A table of constants addressed straight from a register becomes a ROM
(proc_rom, memory_bmux2rom) and memory_dff moves the register to the ROM's outputs: 17 or 16 flops for 4 or 3,
at the three body_color() lookups and the sparks' spectrum().  Each index is now ANDed with the condition its
color is used under (fp_frame.v, fp_impact.v).  Synthesis 361.0k um2 and 1,043 flops, from 365.4k and 1,110.
Screened to six iterations: -R 45: 59.8%, 28,790 20,832 19,033 1,832 254 47; -R 50: 61.5%, ... 637 268; -R 55:
58.4%, ... 1,176 732.
w17 (-R 45 of that): routed (0 at iteration 12), KLayout DRC 0, LVS and antenna clean, 392.8k um2 of cells, 1.37 m
of wire, hold +0.037 ns fast.  NOT clean on setup: six paths at the slow corner, worst -2.04 ns, one family: the
sequencer's age_now[8] through the per-frame tables and the light engine to the six color registers (w15's worst
path too, at +2.72 ns).  The estimate before detailed routing had it at +4.4 ns; the routes took 6.5 ns off.
The sequencer's state changes on one clock a frame, at pixel 798 of line 524, and the color registers first take
a pixel that is not blanked four clocks later.  src/prismania.sdc now gives those paths two clocks, and only
those (93 register bits to 6 registers; see the file).  w17's final timing step replayed with it (python -m
librelane.steps run, on the step's own config.json and state_in.json): setup +2.35 ns slow, hold unchanged.
w18 (2026-12-18; with that constraint, and bit 11 of the galaxy's script choosing its wall's format): CLEAN.
Synthesis 361.3k um2; 59.4% of the tracks; router 30,509 21,293 20,560 2,588 538 229 69 69 ... 0 at iteration
12, and 29 ... 0 after the antenna repair; KLayout DRC 0, LVS and antenna clean; 394.3k um2 of cells, 1,043
flops, 1.39 m of wire; setup +2.96 ns slow (the polar converter's angle to the color registers), +10.33 typical;
hold +0.116 ns fast, +0.174 typical.  Slow edges: 800 pins over 1.2 ns at the slow corner and 24 over the
library's 2.5 ns (worst 3.07; w15: 471, 8, 3.43), 137 over 1.2 ns typical and none over 2.5; none of the
memory's inputs over the macro's limit at any corner (w15: six, five, one).  Screened beside it: -R 50: 61.5%,
... 1,187 649; -R 55: 59.6%, 30,183 20,217 19,194 2,475 452 198.  w18's netlist in simulation: make check_gates
(5 frames of the chip's own show, both buttons), make check_player_gates (28 frames over the flash's
programs, the galaxy on both formats of its wall) and the cocotb gate-level test: every pixel as the model's.
The galaxy's number (2026-12-18, branch 'galaxy-versions'): program 7's megabyte holds four galaxies, and the pins
{ui_in[6], ui_in[1]}, held at reset, are the two address bits that name the quarter: two flops and a few gates.
Synthesis alone: 360.6k um2 (w18: 361.3k), 1,045 flops.  ABC maps the whole flat design afresh for that:
odb_anchor_cells.py finds 2,414 of the new netlist's 31,651 logic cells in w18's layout (1,036 of the 1,046
registers by name, 1,378 combinational cells by structure: 4%).  So the layout is a new draw, not w18's.
w19 (the recipe unchanged, -R 45): CLEAN.  58.8% of the tracks; router 31,167 20,239 19,199 2,667 978 371 236 150
99 96 91 91 16 16 8 5 5 5 5, then 2 (two shorts on Metal2) for 28 counts and 0 in the stubborn-tiles passes; 713 ..
0 and 16 .. 0 after the two antenna repairs.  KLayout DRC 0, LVS and antenna clean; 392.6k um2 of cells, 1.34 m of
wire; setup +1.37 ns slow, +10.18 typical; hold +0.115 ns fast.  Slow edges: 484 pins over 1.2 ns at the slow
corner, none over the library's 2.5 ns (worst 2.14); the memory's inputs over the macro's limit: six at the slow
corner (worst 1.44 ns, A_ADDR[5]), four typical (0.93), two fast (0.61).  Two pins over the capacitance limit.
w20 (-R 55, the mapping that screened best; run in a scratch copy and kept as runs/w20): CLEAN.  57.4% of the
tracks; router 29,536 19,856 18,381 2,805 430 162 99 60 45 43 27 25 25 6 5 5 3, then 2 and 1 for 29 counts and 0;
502 .. 0 after the antenna repair.  KLayout DRC 0, LVS and antenna clean; 393.9k um2, 1.31 m of wire; setup +1.16
ns slow, +9.84 typical; hold +0.134 ns fast.  Slow edges: 534 over 1.2 ns, none over 2.5 ns (worst 2.16); the
memory's inputs: seven slow (worst 1.09 ns, A_ADDR[1]), four typical (0.71), two fast (0.46): about w15's (1.03,
0.65, 0.43).  Eleven pins over the capacitance limit.  Both netlists in simulation: the cocotb gate-level
test, make check_gates (5 frames of the chip's own show, both buttons) and make check_player_gates (11 runs,
34 frames over the flash's programs: program 7's four galaxies, and program 0 with ui_in[1] held high from
reset): every pixel as the model's, no sync errors, on w19 and on w20.  w19 went into local_build/ (w22's now).
Screened to the sixth count: -R 50: 60.2%, overflow 61, 32,888 21,372 19,854 3,570 1,078 481.  -R 55 in another
copy: 28,686 19,978 18,547 2,832 686 128, NOT w20's trail.  A RUN'S ROUTING DEPENDS ON THE DIRECTORY IT IS IN:
four nets are named after a function with its source file's whole path (flash.magic$func$<path>/src/fp_flash.v:
170), and those names are all that differs between the two copies' synthesized netlists.  Their global
placement is the same (HPWL 740,474.98 um in both), and their routing is not (presumably something orders
nets by name).  A draw screened in a scratch copy is a guide to the project's own run and not a preview of
it; a run that closed is the run to keep (w20 is the scratch copy's own final/).
(True until 2026-12-19, when the function was taken out: THE BUILD DIRECTORY'S PATH, below.)
Anchored on w18 (the table of w18's final layout; +Odb.AddRoutingObstructions: Project.AnchorSequential and
+Project.CappedGlobalPlacement: Project.ReleaseAnchors, ANCHOR_CELLS_TABLE): the 2,414 matched cells pinned,
65.3% of the tracks, router 39,838 28,089 26,081 6,559 3,450 2,179: stopped.  w12's lesson again: registers
pinned where another mapping's logic wanted them make the placement worse, also when the logic's function is
almost the same.
THE SLOW CORNER'S SETUP, looked into on w18, w19 and w20 (2026-12-18).  OpenSTA on each run's final netlist,
routed parasitics and resolved constraints, asked for the worst slack through each register's Q pin: the
flow's report gives one path per END register, so a start that changes once a frame hides the starts that
change with every pixel.  What it shows:
  1. It is the wires.  The same few families of paths, 120 to 147 cells in a row, are in every run: the raster
     or the light's center through the first half of the polar converter (to polar.step[5]); the polar angle
     through the tunnel's and galaxy's logic to the six color registers; the frame number or the raster through
     a bird plane's first stage (to turned_u).  WITHOUT wires each has +12 to +15 ns in all three runs (the
     reset's tree on the fast clock is the worst then, +9.4 to +9.8).  Routed they lose 8 to 12.5 ns, and which
     family loses most is the draw's choice.  Worst slack from each kind of start register:
                                             w18      w19      w20     the register changes
       frame_number                         +5.92    +1.37    +6.06    once a frame, with pixel (0, 0)
       the sequencer (fan angle, seed,      +3.82    +2.81    +2.84    once a frame, in the blanking
         the light's center)
       the program, the player's state      +4.23    +3.54    +1.16    at reset and when a program starts
       raster y                             +4.56    +5.68    +1.89    with the first pixel of each line
       raster x                             +4.72    +5.31    +2.23    every pixel
       the polar angle and radius           +2.96    +3.49    +4.63    every pixel
       the reset (fast clock)               +4.83    +4.53    +4.01    at reset
     So the worst path that every pixel takes has +2.96 (w18), +3.49 (w19) and +2.23 ns (w20).  w19's +1.37 is
     the frame counter, which counts on the clock that makes (0, 0) the raster's place (fp_video.v): the one
     pixel a frame that has that path is the top left one, where a middle bird's wing or body would be drawn.
  2. A worst path's cells stand 2.4 to 3.0 mm apart in all, cell to cell: most hops are under 20 um, and a few
     long ones cost 0.5 to 1.7 ns each on drive-1 gates.  w18's worst: its last gate, a nor3_1, to the color
     register 442 um away (114 fF, 1.74 ns).  w19's: seven hops over 100 um.  w20's: none over 62 um, 147 cells.
  3. The flow sees most of it and has nothing to repair: its worst slack is +8.3 to +9.0 ns after the clock
     tree and +5.7 to +6.6 after the repair that follows global routing (which is content with 0.025).  The
     detailed routes take 3.6 to 4.7 ns more.  That last loss is not a wrong RC figure: net by net the routed
     capacitance is 1.03 to 1.09 times the estimate at the median.  It is a dozen nets of a path at 1.5 to 2.1
     times theirs, 0.1 to 0.5 ns each (flap_now[7] in w19: 43 fF planned, 81 fF routed).
  4. What the figure holds back: the 5% derating is 1.8 to 1.9 ns of it (without it w18 +4.73, w19 +3.24, w20
     +3.03).  The pixel clock carries no uncertainty of its own (the 0.25 ns is on clk).  w19's worst path
     arrives at 40.2 ns slow, 25.4 typical, 16.7 fast: +15.5 ns at the typical corner, where the chip's worst
     is the reset's tree (+10.2).
  Not looked into: whether any end register of the once-a-frame paths keeps what it takes (a state, not a
  pipeline stage); the paths named here end in pipeline registers by the RTL's reading, not by a test.
THE BUILD DIRECTORY'S PATH, taken out of the netlist (2026-12-19).  fp_flash.v's 16 nibbles of MAGIC were a
function, called once.  Yosys makes a small memory of such a table (proc_rom), merges the registers of
'matched' into its address and puts four registers of its own on what it reads (memory_dff, memory_map), and
their nets take the name of what the table drives.  A function's result is named after the function, the
source file's whole path and the line of the call: so four nets of every netlist and layout (nl, pnl, DEF,
SPEF, ODB) carried the path of the directory the chip was hardened in, and a run's routing depended on that
directory (above).  The table is a case statement now and the nets are flash.magic_nibble[3:0].  The change
moved Yosys's numbering, and ABC maps the reordered design differently: 32,829 cells synthesized against w19's
32,820 (1,045 flops in both), so the layout is a new draw and the mapping was screened again.
w21 (-R 45, the recipe unchanged): 361.4k um2 synthesized; the routing plan 64.5% of the tracks (Metal2 73.5%,
Metal3 77.2%, Metal4 37.4%; w19's 58.8%); router 35,804 23,047 21,670 3,175: stopped there for the draw below
(runs/w21-stopped-R45-plan-64pct).
Screened in scratch copies as far as global routing (the plan's share of the tracks, then the same after the
repair that follows it): -R 45 64.5%, 66.0% with an overflow of 6; -R 50 61.7%, 63.1%, overflow 125; -R 55
55.9%, 56.6%, none; -R 60 60.0%, 60.9%, none.
w22 (-R 55, now the value in area_sweep.abc): CLEAN.  361.4k um2 synthesized; the plan 55.9% of the tracks
(Metal2 67.8%, Metal3 71.0%, Metal4 22.5%); router 27,777 18,223 17,873 2,425 301 44 5 5, then 3 for seven
counts and 2 for twelve, 0 at the 28th; 655 133 110 0 after the antenna repair.  KLayout DRC 0, LVS and antenna
clean; 393.4k um2 of cells (36,001), 1.29 m of wire; setup +2.52 ns slow, +9.47 typical, +11.18 fast; hold
+0.134 ns fast, +0.211 typical, +0.338 slow.  Slow edges: 413 pins over 1.2 ns at the slow corner, none over
the library's 2.5 ns (worst 2.48); ten pins over the capacitance limit.  The memory's inputs over the macro's
limit: seven at the slow corner (worst 2.03 ns, A_ADDR[5]), six typical (1.32), five fast (0.86).  That is
the slowest edge on the memory of the runs kept (w19 1.44, w20 1.09, w15 1.03 ns at the slow corner), on a
pin with +7.12 ns of setup slack there (the library's setup time read at 1.06 ns for that edge, beyond the
end of its table at 0.595 ns) and +2.03 ns of hold; the memory's worst hold slack is +0.41 ns (fast corner),
as w19's.
w22 by start register, as in the table above (slow corner): frame_number +2.73; the sequencer +3.78; the
program's number and the player's state +2.52; raster y +3.96; raster x +4.79; polar angle and radius +3.40;
the reset +3.45.  The worst path that every pixel takes has +3.40 ns (w19 +3.49).  Without the wires +9.39
(the reset's tree); without the derating +4.25.
A RUN NO LONGER DEPENDS ON ITS DIRECTORY: the -R 45 draw in a scratch copy gave w21's figures to the digit
(synthesized area, HPWL 779,830.86 um, every layer of the plan), and w22's recipe in a scratch copy gave
w22's router counts, 27,777 18,223 17,873 2,425 301 44 5 5.  A draw screened in a scratch copy is a preview
of the run in the project again.
What still holds the path: final/json_h/ (Yosys's source locations for every signal, 12,224 lines), which is
the flow's own file and not a view of the layout; nl, pnl, DEF, SPEF, ODB, GDS, LEF, lib, SDF and mag do not.
The same sources on the Arty (fpga/README.md, 2026-12-19): every program and the four galaxies, no frame
differing from the simulation, whose frames are the ones from before the change.  At RTL: make check_flash,
check_tt, check_player, check_cycle and the cocotb test pass.  w22's netlist passes the cocotb gate-level test.
w22's netlist in the two long gate-level checks: make check_gates (5 frames of the chip's own show, both
buttons) and make check_player_gates (11 runs, 34 frames over the flash's programs: program 7's four
galaxies, and program 0 with ui_in[1] held high from reset): every pixel as the model's, no sync errors.
w22 went into local_build/ (w24's now).
w23 (2026-12-20; the clock's rate from the program's pins and the galaxy's number on ui_in[7:6]; w22's recipe):
NOT clean on setup.  362.2k um2 synthesized; the plan 55.9% of the tracks (Metal2 69.6%, Metal3 67.9%, Metal4
24.7%); router 24,338 19,571 18,181 1,846 277 117 90 53 19 19 19 4, 0 at the 33rd count; 486 .. 0 and 50 .. 0
after the two antenna repairs.  KLayout DRC 0, LVS and antenna clean; 394.7k um2 of cells (36,104), 1.30 m of
wire; setup -0.81 ns slow on four endpoints (polar.step[5].x_out[13:10]), +10.45 typical, +13.53 fast; hold
+0.133 ns fast, +0.200 typical, +0.319 slow.  The logic is as deep as w22's (before placement -1.89 ns against
-1.83; without the wires +9.29 against +9.39, the reset's tree): the loss is in the wires of the polar
converter's first half, the path that has been the tightest since w1.  Slack at the slow corner after the
clock tree's repair, after the repair that follows global routing, and at signoff: w22 +6.52, +5.99, +2.52;
w23 +7.80, +5.08, -0.81.  w23's netlist passes the cocotb gate-level test (four-state: the register that
holds the clock's rate comes out of the pin reset known).
Draws of the same sources in scratch copies (the slow corner's setup slack after the repair that follows
global routing, which is an estimate, then at signoff):
    -R 40              +3.98 ns    not run further
    -R 45              +4.56       -1.57 ns on seven endpoints (router at 0 by the 50th count)
    -R 50              +5.17       +0.41 ns, CLEAN (48th count); no edge over 2.5 ns (worst 2.29)
    -R 55 (w23)        +5.08       -0.81 ns
    -R 60              +5.86       stopped as detailed routing began: [DRT-0218], the fault of w3's note below
    -R 60, hold 0.14   +5.50       +0.72 ns, CLEAN (10th count)      <- w24
    -R 65, -R 70       the netlist of -R 60 to the digit (362,224.17 um2, HPWL 744,066.38 um): the knob has
                       no mapping beyond 60 for this logic
The estimate ranks the runs as signoff does (w22's +5.99 included), so a draw as far as global routing, 20
minutes, screens for setup as well as for the routing plan.
w24 (-R 60 and GRT_RESIZER_HOLD_SLACK_MARGIN 0.14, the project's values now; run in a scratch copy and kept
as runs/w24): CLEAN.  362.2k um2 synthesized; the plan 55.8% of the tracks (Metal2 70.0%, Metal3 67.9%,
Metal4 24.0%), 56.6% after the repair, no overflow; router 27,854 19,375 17,991 1,712 331 120 25 10 10 0;
560 147 105 15 10 10 0 after the antenna repair.  KLayout DRC 0, LVS and antenna clean; 394.2k um2 of cells
(36,095), 1.29 m of wire; setup +0.72 ns slow, +10.95 typical, +13.92 fast; hold +0.131 ns fast, +0.203
typical, +0.327 slow.
w24 by start register (slow corner): raster x +0.72; raster y +0.89; the program's number +1.01; the player's
state +1.57; the impact's center +1.93; the script's block +2.04; polar angle and radius +3.91; the reset
+6.27; frame_number +6.97.  Everything under +2.27 ns ends at polar.step[5].x_out.  The worst path that
every pixel takes has +0.72 ns (w22 +3.40).  Without the wires +9.94 (the reset's tree); without the
derating +2.63.
Slow edges: 442 pins over 1.2 ns at the slow corner (w22 413), and two nets over the library's 2.5 ns, where
w22 had none: a nor3_1's (_12943_, six loads) at 3.12 ns and an o21ai_1's (_05676_) at 2.51 ns, on paths
with +15.96 and +22.49 ns of setup slack and +5.16 and +3.52 ns of hold.  80 pins over 1.2 ns at the typical
corner (worst 2.01 ns), 16 at the fast one.  Fifteen pins over the capacitance limit.  The memory's inputs
over the macro's limit: ten at the slow corner (worst 1.61 ns, A_ADDR[0]), ten typical (1.05), nine fast
(0.68); the memory's worst setup slack +5.99 ns (A_ADDR[7], slow), its worst hold +0.41 ns (fast).
The four draws of this logic that routed have +0.72, +0.41, -0.81 and -1.57 ns; the runs kept of the logic
before it +1.37 (w19), +1.16 (w20) and +2.52 (w22).  Seven runs do not tell a poorer family of placements
from chance; the logic's depth is the same.
Both netlists in simulation (w23's and w24's): the cocotb gate-level test, make check_gates (16 frames: 5 of
the chip's own show, both buttons, and frames 0 and 31 from the fast clock with the cycle pin high) and make
check_player_gates (12 runs, 36 frames over the flash's programs: programs 1 to 6, program 7's four galaxies
on ui_in[7:6], program 7 with the starburst button held down from reset, and program 0 from the slow clock
with ui_in[7:6] high and the button held down from reset): every pixel as the model's, no sync errors.
w24 went into local_build/ (2026-12-21; w25's now); w22's, the layout of the logic before this, is in the
repository's history at the merge of no-local-path.

2026-12-26, A COMMENT THAT MOVES EVERY LINE OF project.v: the web model's address, two lines in the comment
at its top, so everything in the file below is two lines further down.  Hardened again in a scratch copy to
see whether the layout follows the line numbers.  It does not.  The synthesized netlist is w24's byte for
byte and the router's counts are w24's (27,854 ... 0, then 560 ... 0).  Of the 24 final files, twelve are
w24's byte for byte: the routed database, the DEF, the LEF, both netlists, the three timing libraries, the
SPICE netlist, the constraints, the header and the picture.  The other twelve differ only in what a run
stamps on them: the dates in the GDS (every other record the same, 3.6 million of them) and in the SDF,
SPEF and Magic files; ten step run times in the metrics (the other 248 numbers the same); in Magic's own GDS
the two letters it puts before the names of the memory's cells, new in every run; and the scratch copy's own
commit and directory.  So local_build/ stays w24's.

2026-12-27, ONE CLOCK (branch 'always-fast-clock'): clk is 50.35 MHz, twice the pixel rate, whatever is
played.  The register that took the clock's rate from the program's pins is gone and the clock gate passes
every other clock, always; the flash's reader is out of reset whenever the chip is, and the chip selects
and the flash's clock on the bidirectional pins are outputs from reset on.  (Program 0 alone at one clock a
pixel was there for the VGA Playground.  The browser model, kdp1965.github.io/prismania_websim, has taken
its place, and info.yaml names the sync pins vga_v and vga_h so that the shuttle's page offers no
Playground link.)  At RTL: make check_tt, check_player, check_cycle, check_flash, check_top and the cocotb
test pass; the Arty's board simulation gives the frames it gave before (programs 0 and 5, 700 frames each).
The netlist is a new one: 361.3k um2 synthesized (w24 362.2k), 32,813 cells (w24 32,935), 1,045 registers
(w24 1,046).  1,029 registers keep their names, but only 7% of the logic cells compute the cone they did:
ABC maps the whole flat design again.  So the placement is a new draw, and a poorer one for the router:
HPWL 769.1k um (w24 744.1k); the plan after the repair 61.0% of the tracks (w24 56.6%), Metal3 76.7% (w24
68.7%), no overflow.
Runs in scratch copies (the slow corner's setup slack after the repair that follows global routing, then at
signoff):
    -R 60, hold 0.14   +6.40 ns    +1.49 ns, but ONE KLAYOUT DRC ERROR; router at 0 by the 58th count
    -R 55              +5.54       plan 62.2%; not run further
    -R 50              +5.37       plan 61.0%; not run further
    -R 45              +4.90       plan 56.2% (HPWL 732.9k); -0.43 ns on three endpoints (52nd count)
    -R 40              +5.47       plan 60.4%; not run further
    -R 60, hold 0.13   +6.07       stopped in the router's 60th iteration: 4 shorts on Metal2 for 12 counts
    -R 60, hold 0.15   +5.83       +0.58 ns, CLEAN (22nd count)      <- w25
The DRC error of the first run: rule M2.b (Metal2 space or notch under 0.21 um), inside one net, at (674.9,
216.1) um.  A via's 0.21 um pad on a 0.20 um wire leaves a step of 5 nm, a crossing wire joins 45 nm lower
on the other side, and the two corners are 0.2099 um apart.  The router does not check for it; the flow's
KLayout step and the shuttle's precheck run the same deck (ihp-sg13cmos5l.drc), so the count has to be 0.
The hold margin is a draw of the routing alone here: the three runs at -R 60 have one netlist up to the
clock tree's repair, byte for byte; the repair after global routing leaves 36,012, 36,016 and 36,007 cells
(hold 0.14, 0.15, 0.13), and the router starts from there.  The estimate does not rank draws this close:
the best of the three at signoff had the best estimate, but the second best did not route.
w25 (-R 60 and GRT_RESIZER_HOLD_SLACK_MARGIN 0.15, the project's values now; run in a scratch copy and kept
as runs/w25): CLEAN.  361.3k um2 synthesized; the plan 59.8% of the tracks, 61.0% after the repair (Metal2
69.9%, Metal3 76.6%, Metal4 30.0%), no overflow; router 32,118 22,308 20,947 4,127 1,917 1,070 605 484 353
321 170 91 73 73 11 11 1 1 1 1 1 0; 970 262 206 15 9 0 after the antenna repair.  KLayout DRC 0, LVS and
antenna clean; 394.2k um2 of cells (36,029), 1.39 m of wire (w24 1.29); setup +0.58 ns slow, +10.90
typical, +13.94 fast; hold +0.148 ns fast, +0.240 typical, +0.396 slow.  The tightest paths end where they
always have, at polar.step[5].x_out (+0.58 ns into bit 12, +0.67 into bit 13).
Slow edges: 655 pins over 1.2 ns at the slow corner (w24 442), the worst 2.34 ns, none over the library's
2.5 ns (w24 two nets); 77 at the typical corner (worst 1.55 ns), none at the fast one.  No pin over the
capacitance limit (w24 fifteen).  The memory's inputs over the macro's limit: three at the slow corner
(worst 1.12 ns, A_REN), one typical (0.73), one fast (0.47).
w25's netlist in simulation: the cocotb gate-level test (the unpowered netlist, as the gds workflow runs
it), make check_gates (16 frames: 5 of the chip's own show, both buttons, and frames 0 and 31 with the
cycle pin high) and make check_player_gates (12 runs, 36 frames over the flash's programs: programs 1 to 6,
program 7's four galaxies on ui_in[7:6], program 7 with the starburst button held down from reset, and
program 0 alone with ui_in[7:6] high and the button held down from reset): every pixel as the model's, no
sync errors.  Every run at two clocks a pixel: there is no other rate now.
w25 went into local_build/ (2026-12-27; w26's now); w24's, the layout of the logic that took the clock's
rate from the program's pins, is in the repository's history at the merge of clock-by-program.

2026-12-27, A TURN OF 1,024 FRAMES (branch 'cycle-17s'): CYCLE_BITS is 10, so a program plays for 17
seconds when the chip cycles, not 34: one bit less in the comparison that ends a turn.  (The directed
show's round on the flash is one turn long now, model/flash_image.py; the chip takes no part in that.)
At RTL: make check_tt, check_player, check_cycle, check_flash, check_top and the cocotb test pass, and the
new make check_turn: cycling as the chip is built, through the first change of program after 1,024 frames,
from program 2 and from program 5.
A new netlist and a new placement again.  Draws in scratch copies, with the hold margin at 0.15 (the plan
after the repair that follows global routing and its overflow; the slow corner's setup slack after that
repair, then at signoff):
    -R 60     60.6%   23     +5.27 ns    stopped at the router's 24th count with 209 violations left
    -R 55     59.9%   19     +6.79       +3.50 ns, but ONE KLAYOUT DRC ERROR (router at 0 by the 22nd count)
    -R 50     59.3%   18     +6.29       not run further
    -R 45     59.7%   92     +6.63       not run further
    -R 40     59.9%    0     +6.41       +2.45 ns, CLEAN (41st count)      <- w26
    -R 55 with hold 0.14 and with 0.16, as draws of its routing: stopped when -R 40 came out clean
This logic's plans overflow a little at every mapping but -R 40 (a track or two over, here and there, nearly
all on Metal3); the one-clock logic's did not.
-R 55's error is the one the one-clock logic's first run had: rule M2.b, two corners of one net's Metal2
0.2099 um apart (0.205 across, 0.045 up), here at (648.0, 177.0) um.  A pin's stack of vias stands 5 nm
off the wire that leaves it (Via1_YY and Via2_YX at x = 648.000, the wire at 647.995); Via2_YX's Metal2
pad is 0.21 um wide where the wire is 0.20; and a jog leaves the wire's other side 45 nm above the pad.
The two corners are on opposite sides of the wire, so the distance the deck measures runs through the
net's own metal.  The router does not see it and the shuttle's precheck does.  Two of the five runs that
have routed since the chip has had one clock have had it, once each: it comes with the draw of the routing.
w26 (-R 40 and GRT_RESIZER_HOLD_SLACK_MARGIN 0.15, the project's values now; run in a scratch copy and kept
as runs/w26): CLEAN.  361.9k um2 synthesized; HPWL 771.9k um; the plan 58.9% of the tracks, 59.9% after the
repair (Metal2 70.7%, Metal3 74.6%, Metal4 28.4%), no overflow; router 32,037 22,201 21,095 3,427 955 445
336 214 174 172 151 111 82 49 49 49 10 10 4 4 4, then 2 (two shorts on Metal2) for 19 counts and 0 at the
41st; 468 172 82 25 8 8 0 after the antenna repair.  KLayout DRC 0, LVS and antenna clean; 395.1k um2 of
cells (36,150), 1.36 m of wire; setup +2.45 ns slow, +10.69 typical, +13.71 fast; hold +0.161 ns fast,
+0.248 typical, +0.406 slow.  The tightest paths are not the polar converter's this time: frame_number[2]
into the middle plane's turned_u[11] and [10], +2.45 and +2.48 ns.
Slow edges: 598 pins over 1.2 ns at the slow corner (w25 655), the worst 2.25 ns, none over the library's
2.5 ns; 65 at the typical corner (worst 1.48 ns), none at the fast one.  One pin over the capacitance
limit.  The memory's inputs over the macro's limit: four at the slow corner (worst 0.90 ns, A_ADDR[6]),
three typical (0.58), none fast.
w26's netlist in simulation: the cocotb gate-level test (the unpowered netlist, as the gds workflow runs
it), make check_gates (16 frames: 5 of the chip's own show, both buttons, and frames 0 and 31 with the
cycle pin high), make check_player_gates (12 runs, 36 frames over the flash's programs, as w25's, the
directed show's from its new round) and the new make check_turn_gates, a netlist's first run through a
change of program: cycling from program 2, frames 2, 1022 and 1023 of the directed show (Paris going
out), then frames 2 and 6 of program 3, the tunnel.  Every pixel as the model's, no sync errors.
w26 went into local_build/ (2026-12-28; w27's now); w25's, the layout of the logic with a turn of 2,048
frames, is in the repository's history at the merge of always-fast-clock.

2026-12-28, PORT CONNECTIONS ALIGNED: blanks alone in nine sources (every instance's port connections
padded so that their parentheses line up, some declarations of fp_player.v lined up), no line added or
taken away; rtl/gen_core.py writes fp_core.v that way.  Not hardened again.  With comments and blanks out
every file has the tokens it had, each on the line it was on, and the flow's synthesis step alone, with
w26's settings, gives w26's synthesized netlist byte for byte.  The layout follows from the netlist and
the settings (on 2026-12-26 a whole run from an unchanged netlist gave w24's routing count for count), so
local_build/ stays w26's.

2026-12-28, THE SCROLL DOWN OVER 8,192 FRAMES (a trial on branch scroll-loop-8192, taken up the day after:
w27, below): the planes move down 75/256 of a line a frame times the plane's number in place of 15/64, and
that term alone reads 13 bits of the frame number, so the flock's picture comes back after 8,192 frames (2
minutes 17 seconds) and not after 2,048 (34 seconds).  They fall a quarter faster, so the picture is
another from frame 2 on: a plane's old and new scroll agree in 14 to 17 frames of the 8,192.  The four
runs below were made with the RTL alone changed; against the model as it was, the picture bench had
frames 0, 8,191 and 8,192 pixel for pixel (the loop closes) and frame 2,048 different, as meant.
The model has the scroll since (model/prismania.py: LOOP = 8192 for the scroll down, PERIOD = 2048 for the
rest), and with it the flash image, whose scripts are worked out from the model: 15,165 bytes of the 8 MB
differ from main's, all in the programs' scripts, so the page and the boards need the new image with this
RTL.  For each of the 8,192 frames the model's scroll down is what the RTL's remainder steps give and
every other term is its value at the frame modulo 2,048; planes 1 and 3 come back after 8,192 frames,
plane 2 after 4,096.  The RTL against the model: make check on 40 frames (among them 2,047 to 2,049, 4,095
to 4,097, 8,191 to 8,193, 16,383, 16,384 and 32,767), 0 mismatching pixels; check_seq (4,200 frames and
17,000), check_core, check_top, check_buttons, check_tt, check_flash, check_player, check_cycle and
check_turn pass.  No document states the flock's period or the scroll's rate, so none changes.
Synthesized 364.3k um2 at -R 40, 0.64% over w26's 361.9k (241 cells more).  Four whole runs in scratch
copies, GRT_RESIZER_HOLD_SLACK_MARGIN 0.15 in all, the mapping the one thing changed between them.  They
ran side by side, so their hours do not compare with a single run's.
w28 (-R 40, the project's value then; kept as runs/w28): CLEAN.  HPWL 774.2k um; the plan 59.65% of the tracks,
60.45% after the repair (Metal2 71.4%, Metal3 75.8%, Metal4 27.8%), overflow 21 and then 19 (w26's plan
had none); router 32,808 20,894 19,001 2,735 800 331 147 92 68 65 50 46 46 8 8, then 7 for 6 counts, 4 for
27, 2 2 1 1 1 1 1 and 0 at the 56th; 837 300 230 58 34 34 2 2 1 1 1 0 and 38 13 9 9 0 after it; four hours
in all.  KLayout DRC 0, LVS and antenna clean; 396.9k um2 of cells (36,369), 1.36 m of wire; setup +0.56
ns slow, +11.29 typical, +14.16 fast; hold +0.154 ns fast, +0.237 typical, +0.392 slow; 598 pins over the
slew limit at the slow corner (as w26), 29 typical, 1 fast.  The tightest paths are the scroll's own
family: frame_number[2] into the middle plane's first registers (sprite_u), +0.56 ns, where w26 had +2.45;
the player's registers into the polar converter have +2.59.
-R 45: routed, setup not met.  HPWL 742.5k um; the plan 58.10% after the repair, no overflow; router
28,811 19,711 18,486 2,521 503 174 95 67 67 4 3 3 3 and 0 at the 14th count, then 135 15 23 17 2 1 1 0.
KLayout DRC 0, LVS and antenna clean; 396.1k um2 (36,287), 1.33 m; setup -0.32 ns slow at two endpoints
(player.program_base into the polar converter's x_held), +11.40 typical, +14.20 fast; hold +0.152 ns
fast, +0.230 typical, +0.368 slow.  The frame number into the planes: +3.94 ns.
-R 50: routed, setup not met.  HPWL 748.6k um; the plan 59.47% after the repair, no overflow; router 0 at
the 17th count (25 25 4 4 4 before it), then 899 265 253 82 25 24 24 0.  KLayout DRC 0, LVS and antenna
clean; 396.8k um2 (36,328), 1.36 m; setup -1.76 ns slow at eight endpoints (player.state into the polar
converter's x_held), +11.66 typical, +14.33 fast; hold +0.135 ns fast, +0.232 typical, +0.405 slow.
The frame number into the planes: +4.11 ns.
-R 55, to the routing plan alone: HPWL 748.6k um; the plan 59.42% after the repair, no overflow.
w27 (-R 60 and GRT_RESIZER_HOLD_SLACK_MARGIN 0.15, the project's values now; kept as runs/w27): CLEAN.
HPWL 744.1k um; the plan 57.60% after the repair, no overflow;
router 29,318 20,284 18,955 2,974 694 210 108 76 75 75 48 38 36 29 29 29 12 35 15 15 15, then 4 for 31
counts and 0 at the 53rd; 59 30 29 0 after it.  KLayout DRC 0, LVS and antenna clean; 396.7k um2 of cells
(36,303), 1.31 m of wire; setup +1.48 ns slow, +11.00 typical, +13.96 fast; hold +0.143 ns fast, +0.214
typical, +0.338 slow; 499 pins over the slew limit at the slow corner.  The tightest: player.program_base
into the polar converter's x_held, +1.48 ns; the frame number into the planes has +4.38.
What the four say.  The frame number into the planes' first registers has +0.56, +3.94, +4.11 and +4.38 ns
(w25 +4.27, w26 +2.45); the player's registers into the polar converter have +2.59, -0.32, -1.76 and +1.48
(w25 +0.58, w26 +3.76).  Either family can be the worst, and each one's slack ranges over about 4 ns (the
planes') and 5.5 ns (the converter's) with the placement, so four draws do not measure what the change
itself costs; in the synthesized netlist it is 6 cells more on a path of 124, by a measure that scatters
by 9.  The estimate after the routing plan (+5.11, +5.22, +4.83, +4.71 at -R 55, +5.70) does not say which
run will hold.
w27's netlist against the model, once the model had the scroll: the cocotb test on the unpowered netlist
passes (48 picture lines, no sync error, frame 0's checksum); check_gates (frames 0, 31, 68, 350, 390,
both buttons, cycling frames 0 and 31; 16 frames), check_player_gates (every program from the flash, 36
frames) and check_turn_gates (the turn from program 2 to 3 at 1,024 frames, 5 frames) pass with 0
mismatching pixels and no sync error.  No gate-level frame is past 1,030, where the near plane has moved
905 lines down: bits 11 and 12 of the frame number and the three upper remainder steps (3,840, 1,920 and
960 lines) are checked in the RTL alone.  w28's netlist against the model: the same cocotb test and the
same three checks pass, frame for frame as w27's (57 frames, 0 mismatching pixels, no sync error).
w27 is the one in local_build/ now (2026-12-29), and src/area_sweep.abc has its -R 60: w27 and not w28 for
the setup slack at the slow corner, +1.48 ns against +0.56.  w26's, the layout of the logic whose scroll
down closed in 2,048 frames, is in the repository's history at the merge of cycle-17s.
```

## `SYNTH_STRATEGY`, `SYNTH_ABC_STRATEGY_SCRIPT`, `SYNTH_ARITH_TREE`

```text
h1: the flow's default strategy (DELAY 4) synthesizes to 848k um2, 152% of the 4x4 block's 597k core: placement refuses.
Area-driven mapping instead (it gave the smallest result on the 1x1 Flying Prisms too).
h2 (4x4, density 65, hold margins 0.1 / 0.05): synthesis 325.6k um2, cells 348.7k after repair (58.4% of the core),
20.3k of
repair buffers, 1.14 m of wire; routed in 6 iterations; DRC, LVS, antenna clean; worst setup slack +3.80 ns, hold +0.085
ns; 8 slew.
p7: with the tunnel in, ABC dies on an assertion (Abc_NtkUpdateReverseLevel) in the AREA 1 script, and in AREA 0 and
with
the older rewrite and refactor commands as well.  It is a fault in the tool that depends on the exact netlist: removing
any one of three unrelated pieces of the tunnel's logic avoided it.  The command that dies is mfs: area_no_mfs.abc is
the flow's own AREA 1 script without that one line (its retime target is the clock period, 19.84 ns).
```

## `MAX_TRANSITION_CONSTRAINT`, `PNR_CORNERS`

```text
h4: a 1.5 ns limit on signal edges.  The repair steps work at the typical corner, where the one slow net of h2 and h3
was inside the library's 2.5 ns limit; it broke the limit only at the slow corner.
h4 (h3 plus this): no edge over the library's limit at any corner (worst 2.31 ns at the slow corner, 1.51 ns typical;
the
reports count 43 and 8 against 1.5 ns).  It cost 20 um2 of cells.  Cells 347.5k um2 (78.3%), 1.09 m of wire, routed in 6
iterations; DRC, LVS, antenna clean; worst setup slack +5.83 ns, hold +0.069 ns.
h5 (the same recipe on the sources split into one file per module): synthesis 326.0k um2, cells 347.9k (78.4%), 1.10 m
of
wire, routed in 8 iterations; DRC, LVS, antenna clean; worst setup slack +4.39 ns, hold +0.053 ns; worst edge 2.08 ns.
h6 (with the 15-bit frame counter for the stars): synthesis 324.4k um2, cells 346.6k (78.1%), 1.11 m of wire, routed in
6
iterations; DRC, LVS, antenna clean; worst setup slack +3.20 ns, hold +0.072 ns; worst edge 2.28 ns.
h7 (with the reset pin through two flops): synthesis 325.9k um2, cells 348.0k (78.4%), 1.09 m of wire, routed in 6
iterations; DRC, LVS, antenna clean; worst setup slack +3.42 ns, hold +0.060 ns; worst edge 1.83 ns.
p4: 1.2 ns, after p3 left four nets over the library's limit at the slow corner with 1.5.
p4 (1.2 ns): no better.  DRC, LVS, antenna clean, setup +2.95 ns, hold +0.074 ns, but 14 pins on a handful of nets are
still
over the library's limit at the slow corner (worst 2.81 ns).  The repair step works on placement estimates of the wires;
these nets are slower once routed.  p5: a second repair after global routing, on its better estimates.
p5 (a second repair after global routing): no better either, 12 pins over (worst 2.77 ns); taken out again.  The slow
nets
are ordinary drive-1 gates whose wires come out longer once routed; even at the typical corner they reach 1.85 ns.
p6: let the repair steps look at the slow corner too, as the PRISM project does.
p6 (the whole player so far: flash reader, programs 1 and 2, the scripted sequencer; repair at both corners): synthesis
351.5k um2, cells 378.2k (76.8%), 1.25 m of wire, routed in 8 iterations; KLayout DRC 0, LVS clean, antenna 0; worst
setup
slack +2.70 ns in the picture and +10.5 ns on the fast clock; hold +0.085 ns.  The slow nets are NOT cleared: 23 pins
over
the library's limit at the slow corner (worst 3.03 ns).  Four settings tried now; still open.
Why none of that worked: the repair does clear them (5,664 after placement, 0 after the repair), on its estimate of the
wires.  They come back with the real routes (78 after global routing, 677 pins after detailed routing).  p7: a limit on
wire length, so long wires are buffered whatever their estimated edge.  (The limit was off: 0.)
p7 (tunnel with rotation, limit 300 um) did not route: 2,221 buffers on 948 nets, placement 79.5%, and the detailed
router sat at 620 to 780 violations from iteration 13 to 26, when it was stopped (p6 was at 0 by iteration 8).  It
changed two things, the tunnel's logic and the limit.  p8: the limit off again, the logic as it is now (with the bolts).
p8 routed (0 violations at iteration 20; DRC, LVS and antenna clean; 393.0k um2 of cells, 79.2%; hold +0.041 ns), so
it was the limit's 2,221 buffers that p7 could not route.  p8 failed on setup all the same: -2.00 ns from the pin
ui_in[3], the choice of program, straight through the tunnel's logic to the six output flops, a path that has only
half a pixel.  p9: the program is held in a register from reset (project.v); nothing else changed.
p9: clean.  Router at 0 by iteration 26; KLayout DRC 0, LVS and antenna clean; 394.4k um2 of cells, 79.5%.  Slow
corner: setup +1.34 ns in the picture (it was +2.70 before the tunnel and the bolts) and +6.65 ns on the fast clock;
hold +0.069 ns.  418 pins over the 1.2 ns target for edges, 4 of them over the library's 2.5 ns (worst 2.68 ns).
p10 (program 4, the tunnel with the finer wall): clean, and no bigger.  363.8k um2 synthesized, 393.8k of cells, 79.4%;
router at 0 by iteration 23; KLayout DRC 0, LVS and antenna clean; setup +1.57 ns in the picture, hold +0.085 ns; 576
pins over the 1.2 ns target, 7 over the library's 2.5 ns (worst 2.62 ns).
p11 (program 5, sprites in place of the prisms: +6.0k um2, 369.9k synthesized) did not route: placement 82.1%, global
routing 69.8% of the tracks with an overflow of 1,384 (p10: 65.3% and 11), 1,151 of it on Metal3, the one horizontal
layer signals have; the detailed router sat at 800 to 1,000 violations from iteration 10 to 50, when it was stopped.
The limit on this block is near 80%: p6 at 76.8% routed in 8 iterations, p9 and p10 at 79.5% in 23 to 26.
p12: two things that give area back and change nothing the chip does.  (1) The repair steps at the typical corner
alone again: looking at the slow corner too (p6) did not clear the slow edges, and the repair buffers went from 15.0k
um2 (p3, p4) to 20 to 23k.  (2) area_sweep.abc: the script with 'sweep; sop' first, 1.7k um2 less on this netlist
(368.2k).  With sweep first mfs no longer dies, but it gains nothing, and fx still finds duplicated fanins and steps
aside.
p12 nearly routed: global overflow 37, the detailed router down to 9 violations by iteration 25, and there it sat (14 at
iteration 47, each iteration by then taking tens of minutes); stopped at iteration 49.  The typical corner alone gave
no area back after all: repair +16.1k and hold fixing +7.5k um2, as in p11 (cells 399.6k against p11's 401.7k and p10's
393.8k).  So the slow corner is back in PNR_CORNERS, and the area comes from synthesis instead, tried on the synthesis
step alone (42 s a go; area, and ABC's own estimate of the longest path):
    p11's script                                   369.9k um2
    sweep; sop first (p12)                         368.2k   14.90 ns
    ... and SYNTH_ARITH_TREE off                   366.0k   15.54 ns
    ... and the last mapping &nf -R 25             364.6k   15.58 ns
    ... and the last mapping &nf -R 50  (p13)      363.1k   15.87 ns     (-R 200 and -R 1000: the same)
    (SYNTH_MUL_BOOTH off: 373.8k.  AREA 0: 369.6k, AREA 2: 368.8k, AREA 3: 1,204k.  Sharing off, &nf -a: no change.)
p13: the last line, which is less than p10's 363.8k with the sprites in.  -R lets the mapper give up to that many
percent of delay for area, so the picture's slow-corner margin (+1.57 ns in p10) is the thing to watch.
p13 (363.1k synthesized, 394.5k of cells: p10's size) was worse in global routing than p11: an overflow of 1,854 at
68.6% of the tracks; stopped as its detailed routing began.  So the size is not what decides it.  What the three runs
with the sprites show:        repair looks at       cells      tracks used    overflow
    p11                       typical and slow      401.7k     69.8%          1,384
    p12                       typical               399.6k     72.3%             37
    p13                       typical and slow      394.5k     68.6%          1,854
With the slow corner in, the wires are shorter in all and piled up in one place: the fullest routing cells of p11 and
p13 (Metal3 demand 33 and 38, where p10's fullest was 27 and p12's 30) stand in a column at x = 120 to 200 um, from
y = 360 to 680 um.  A placement that pulls slow-corner paths together would do that; p12's does not see them.
p14: p13's synthesis with p12's corner.
p14: an overflow of 1,909, as p13.  The corner was not it (placement here is not timing-driven: PL_TIMING_DRIVEN is
off); p12 was a lucky placement of its own netlist.  So: draws.  Five copies of the project hardened side by side as
far as global routing (about 25 minutes), p13's recipe with one thing changed in each:
    PL_TARGET_DENSITY_PCT 68, and 76             1,854 and 1,854  (no effect: the block is fuller than the target)
    GRT_OVERFLOW_ITERS 150                         939
    p12's netlist (sweep alone), both corners      273
    a register stage on the near plane's lookup      5  (364.1k um2 synthesized)
The last is an RTL change (fp_player.v): the near plane's word went to the memory straight from the plane, half a
pixel clock after the plane had it, across the block; now it is held a clock first, as the middle plane's is.
p15: that, with p13's synthesis and p10's corners.
p15 (the sprites with the register stage, no script): CLEAN.  Global overflow 5 at 68.3% of the tracks, router at 0
by iteration 41 (it sat at 4, then 2, for 25 iterations first); KLayout DRC 0, LVS and antenna clean; 364.1k um2
synthesized, 395.9k of cells, 79.7%; slow corner setup +2.71 ns, hold +0.066 ns; 615 pins over the 1.2 ns target
for edges, 10 over the library's 2.5 ns (worst 3.15 ns).  So the sprites fit this block.
Then the script for program 5 (one term in fp_player.v) made a new netlist, and its placement was poor: overflow 718.
Twenty-odd draws of the scripted design, by small changes to synthesis or to which registers have a reset value:
    the area-leaning mapping (&nf -R 25 to 50), twelve draws      487 to 1,535, none good
    no lean (&nf), three draws                                    3, 6, 11, but 72.5 to 73.5% of the tracks (as p12)
    a slight lean: -R 5, 10, 15, 20                               326, 906, 581, and 11 at 67.0% of the tracks
The placer's own figure (GPL-1005, final weighted congestion) was above 1.45 in every draw that ended badly, but a
low figure did not promise a good one.  Which corners the repair looks at made no consistent difference.
p16 (the scripted sprites, &nf -R 20: 366.7k um2 synthesized, 398.2k of cells): routed, 0 violations at iteration 9;
KLayout DRC 0, LVS and antenna clean; setup +3.52 ns at the slow corner.  NOT clean on hold: seven paths, -0.073 ns
typical and -0.107 ns fast (see RUN_POST_GRT_RESIZER_TIMING below); and 83 pins over the library's 2.5 ns for edges
(worst 4.95 ns).  p17: p16 with the timing repair after global routing.
```

## `meta` to `KLAYOUT_DRC_RUNSET` (21 settings)

```text
The player's 512 x 32 SRAM (fp_player_ram.v).  Everything in this block is the recipe of the PRISM
project (ihp-um-janestreet-prism), which signed off with two of these macros on this process; the
steps are its plugin's (librelane_plugin_prism_pdn.py and the odb_*.py beside it):
  SramClassic            the Classic flow with the macro's LEF trimmed at its power-column break
  ExtendPowerStripes     the block's Metal4 power stripes run across the macro, on its supply columns
  DiodesOnSramPins       an antenna diode on each of the macro's input pins
TRIED 2026-12-16 as w9 (see there): no gain.  As it was written: the macro at the bottom RIGHT.  The tile's 43 pins are
all on its top edge
between x = 30 and 191 um of 854, on Metal4, so the left side already gives up vertical tracks to them; with the
macro flush left as well (x 3 to 420, y 4 to 195) everything that goes between the pins and the logic above the
macro shares that side.  Flush right would be x about 434 (854.4 - 416.64 - 3.36, on the site grid and with
PDN_VOFFSET moved so the stripes still land on the macro's power pins); the obstructions and the stripe extension
(librelane_plugin_prism_pdn.py) take their place from the instance, but check both.  Worth a draw if routing or
the edges at the macro's pins become the limit again.
The macro sits flush left at the bottom, as PRISM's first one does, pins on its top edge (y 195).  The
stripe pitch and offset put the stripes on its supply columns.  Magic knows nothing of the bit cells,
so its DRC is off and KLayout's deck is on.
Project.STAMidPNR: the flow's timing reports between its steps, with report_power told which corner it is
for.  With two PNR_CORNERS, LibreLane 3.1.0rc1 as released stops at the first of those reports ([STA-0103]
-scene keyword required with multi-scene analysis): Tiny Tapeout's GDS action did, five minutes in, on the
first push of this branch (2026-12-17).  Every run here had passed because this machine's LibreLane carries
a one-line patch for it.  sta_mid_scene.tcl does the same from the repository.
The GDS action's own harden (2026-12-17, with that fix): not this machine's layout, and not finished.  The
same Yosys 0.71 mapped 364.6k um2 there against 363.9k here (ABC's result depends on the platform), so
everything after it was another draw: GRT 59.9% (56.4% here), 33,241 violations after the router's first
pass (28,918), and a pass took six times as long on the runner's 4 threads (22 minutes against 3:36).  It
was at 5 violations, about 60 passes in, when GitHub's six hours ran out.  So the layout is committed:
local_build/ is the submitted run's final/ directory (w15's first; on 2026-12-18 w18's, with the galaxy, and
then w19's, with the four galaxies; on 2026-12-19 w22's, with no net named after the build directory),
and .github/workflows/gds.yaml publishes it (custom_gds) for the precheck, the gate-level test and the
viewer.  A new run is submitted by copying its final/ there, without two of the flow's own files:
commit_id.json (the commit the run was started from) and, from w22 on, json_h/ (Yosys's source locations
for every signal, the one file that holds the path of the directory the run was made in).  The workflow
reads the GDS, the LEF and the netlist in nl/.
```

## `CLOCK_PERIOD`, `FALLBACK_SDC_FILE`, `VERILOG_DEFINES`

```text
The chip's clock is 50.35 MHz, twice the pixel clock, so the flash can deliver a nibble per pixel.  The picture runs
from a clock gate that passes every other pulse (project.v); prismania.sdc declares the gate's output as a divided
clock,
and FP_IHP_CELLS makes fp_clock_gate.v use the library's clock-gating cell.
p3 (the gate, with the SRAM): one clock-gating cell; the clock tree reaches 3 flops on clk and 698 plus the SRAM on the
gated clock.  Cells 349.7k um2 (72.0%), routed in 8 iterations, KLayout DRC 0, LVS clean, antenna 0.  Worst setup slack
+2.70 ns (picture to picture, against 39.68 ns), +10.9 ns from the fast clock into the picture; worst hold +0.086 ns.
Not clean on edges: four nets are over the library's 2.51 ns limit at the slow corner (worst 3.00 ns), where p2 had
none.
```

## `PL_RESIZER_HOLD_SLACK_MARGIN`

```text
Placement margin 0.05 instead of the template's 0.1 from h3 on: fewer delay cells on the tighter block.
```

## `GRT_RESIZER_HOLD_SLACK_MARGIN`, `CTS_DISTANCE_BETWEEN_BUFFERS`

```text
w3 (even spreading, 0.12 ns here) stopped as detailed routing began: [DRT-0218] Guide is not connected to design
for net _16994_.  The routing plan it was handed had a net whose guide does not reach its pins; the plan is
patched after each step that puts cells in once global routing is done (this repair, and the antenna repair).
A fault in the tools that comes and goes with the exact cells put in: of five trials on w3's placement, run until
the router's first iteration, 0.10 ns here hit it, 0.13 did not (hold +0.200 ns into routing); with this repair
off and the margin at the earlier one instead, 0.05 and 0.12 there did not (+0.158, +0.145) and 0.16 did.  w4: 0.13.
w24 (2026-12-20): 0.14.  With the clock's rate taken from the program's pins and the mapping -R 60, 0.13 hit
the same fault as detailed routing began (the run notes above GRT_ADJUSTMENT); 0.14 did not.
w25 (2026-12-27): 0.15.  With one clock for every program, 0.14 routed with one KLayout DRC error that
the router does not check for and 0.13 was left with four shorts on Metal2; 0.15 is clean (the same notes).
```

## `GRT_RESIZER_SETUP_SLACK_MARGIN`

```text
w1 (the recipe above): routed (0 at iteration 44), KLayout DRC 0, LVS and antenna clean, 397.0k um2 of cells;
hold +0.121 ns at the fast corner with only 36 delay cells put in after routing.  NOT clean on setup: seven paths
at the slow corner, worst -2.63 ns, all of them the first half of the light engine's polar converter (the raster's
line counter through six add-and-shift steps to its pipeline register); +9.1 ns at the typical corner.
The repair after global routing had seen nothing wrong: on its estimate of the wires that path had about +5 ns.
The real routes took 7.6 ns off it (p10: +7.1 ns before detailed routing, +1.6 ns after).  So that repair needs a
setup margin about as large as its estimate's error.  Trials on w1's placement, as far as detailed routing:
    margin 3, 4 ns    nothing to do            5 ns   1 endpoint, 1 cell made bigger
    7 ns   14 endpoints, 18 buffers, 18 cells bigger     plan after: 72.3% of the tracks, overflow 48
    8 ns   21, 41, 54                                    69.7%, 109
    9 ns   27, 86, 94                                    70.3%, 137     <- w2
   10 ns   32, 149, 174                                  72.4%, 79
w2 (9 ns): routed (0 at iteration 30), DRC, LVS and antenna clean, hold +0.121 ns fast; five of the seven setup
paths mended, two not: -3.34 and -0.78 ns at the slow corner.  The worst has 149 cells in a row and nearly all of
its excess is two wires: one gate's single load 390 um away by a route of 1,071 um, another's three loads by one
of 1,417 um, with 2.3 to 2.6 ns edges.  Those cells were together after global placement (four of them within
10 um); the repair after the clock tree moved one 130 um off, and the repair after global routing another 310 um.
Each repair puts cells in and legalizes, and where the block is packed to 100% the legalizer throws cells as far
as 500 um (it fails outright if held to 100).  Cells moved over 20 um / over 50 um after detailed placement:
p3 24 / 1, p6 346 / 5, p10 892 / 43, p18 1,723 / 63, w2 1,521 / 67.  This is where the slow edges have come from.
The packing is the routability mode's: it spreads the crowded places out and fills the rest to the brim.  Trials
on this netlist, as far as detailed routing (tracks used and overflow after the repairs; cells moved over 20 / 50 um):
    routability on (w1)                 71.0%, 21        1,402 / 54
    ... its trigger at 0.5, and at 0.2   69.9%, 31; 72.7%, 47      1,196 / 35; 1,667 / 57
    off, density 80 or 82               64.1%, 923         298 / 3
    off, density 86                     64.1%, 729         528 / 7      <- w3
    off, density 88, and 92             64.5%, 766; 64.7%, 1,370     514 / 10; 545 / 8
(GPL_CELL_PADDING 1 does nothing: the flow halves it as a whole number.  2 would not fit.)
So: far less wire and next to no thrown cells, against crowding where the pins are thick.  Whether the detailed
router can take an overflow of 700 at 64% of the tracks is what w3 is to find out.  (No setup margin in w3.)
```

## `RUN_POST_GRT_RESIZER_TIMING`

```text
From p17: the timing repair after global routing is on, for hold.  The repair after the clock tree works on
estimated wires; in p16 one branch of the pixel clock's root net came out long (0.17 ns and a slow edge, where its
neighbor took 0.02 ns), and hold went from +0.14 ns after that repair to -0.03 ns after global routing, with
nothing left in the flow to mend it.  0.12 ns of margin there, because routing in detail took another 0.04 off.
p17 (0.12 ns): 103 endpoints mended with 107 delay cells; routed (0 at iteration 39), KLayout DRC 0, LVS and
antenna clean; setup +3.02 ns slow; hold +0.10 ns typical but only +0.004 ns at the fast corner, on four paths
(the rest have 0.106 ns or more): the same clock branch, 0.20 ns late.  p18: 0.22 ns, which at that stage is
19 endpoints more (by a count that turned out to be short: see p18).
On the sprite-wings branch (the birds' bodies, four bits a texel): 0.22 ns puts about 400 delay cells into any
placement, wanted or not, and the one good draw of this design (&nf -R 50: 364.5k um2, overflow 14 at 69.1% of the
tracks) went to 1,024 at 73.8% with them.  Trials on that placement, as far as detailed routing:
    repair after routing    clock tree              plan after the repairs    hold into detailed routing
    off                     as it was               69.1%, overflow 14        +0.144 ns  (as p10 and p15 went in)
    0.12 ns                 as it was               72.0%, 100                +0.156
    0.16 ns                 as it was               70.1%, 251                +0.225
    off                     a buffer every 200 um   69.0%, 15                 +0.110
    0.12 ns                 a buffer every 200 um   71.0%, 21                 +0.182    <- w1
(Every 300 um, a 250 um limit on clock wires, and 0.1 ns at the repair after the clock tree: 0.14 to 0.155, repair off.)
Routing in detail and the fast corner have taken 0.08 to 0.10 ns off that figure in the runs so far.
p18 (0.22 ns): 436 endpoints, 484 delay cells; 71.9% of the tracks and an overflow of 87 after them, and it still
routed (0 at iteration 19).  CLEAN: KLayout DRC 0, LVS and antenna clean, 406.1k um2 of cells (81.4%), setup
+3.24 ns at the slow corner, hold +0.22 ns typical and +0.123 ns fast (nothing left under 0.12).
Open on p17 and p18, and worse than on any run before: slow edges.  p18 has 74 pins over the library's 2.5 ns at
the slow corner (worst 5.62 ns), 14 at the typical one, and among them the memory's own inputs: 11 of its pins
over the macro's 0.595 ns, four address pins at 3.1 to 3.7 ns (2.1 to 2.5 ns typical).  The macro's setup and hold
are not characterized there, and the block's tightest setup paths are the ones into those pins.  (p15: two pins,
0.85 ns; p10: four, 1.46 ns.)  This placement has the address's logic far from the memory.
```
